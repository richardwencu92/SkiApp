import SwiftUI

struct TripDateRangeField: View {
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Binding var start: Date
    @Binding var end: Date
    var title: LocalizedStringKey = "Dates"
    var calendarTitle: LocalizedStringKey = "Trip Dates"

    var body: some View {
        NavigationLink {
            TripDateRangePicker(start: $start, end: $end, title: calendarTitle)
        } label: {
            LabeledContent(title) {
                if start >= end || calendar.isDate(start, inSameDayAs: end) {
                    Text(start, format: .dateTime.month(.abbreviated).day().year().locale(locale))
                } else {
                    Text(start..<end, format: Date.IntervalFormatStyle(date: .abbreviated, time: .omitted, locale: locale))
                }
            }
            .peakSelectionBox()
        }
        .navigationLinkIndicatorVisibility(.hidden)
    }
}

private struct TripDateRangePicker: View {
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.layoutDirection) private var layoutDirection

    @Binding var start: Date
    @Binding var end: Date
    let title: LocalizedStringKey
    @State private var month: Date
    @State private var chosenStart: Date
    @State private var chosenEnd: Date
    @State private var pendingStart: Date?
    @GestureState private var dragRange: ClosedRange<Date>?
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 44

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    init(start: Binding<Date>, end: Binding<Date>, title: LocalizedStringKey) {
        self.title = title
        _start = start
        _end = end
        _month = State(initialValue: start.wrappedValue)
        _chosenStart = State(initialValue: start.wrappedValue)
        _chosenEnd = State(initialValue: end.wrappedValue)
    }

    private var displayCalendar: Calendar {
        var localized = calendar
        localized.locale = locale
        return localized
    }

    private var selection: ClosedRange<Date> {
        let lower = calendar.startOfDay(for: chosenStart)
        let upper = calendar.startOfDay(for: chosenEnd)
        return dragRange ?? min(lower, upper)...max(lower, upper)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack {
                    monthButton("Previous Month", icon: "chevron.backward", offset: -1)
                    Spacer()
                    Text(month, format: .dateTime.month(.wide).year().locale(locale))
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    monthButton("Next Month", icon: "chevron.forward", offset: 1)
                }

                weekdayHeader
                dayGrid

                Text("Drag across dates, or tap the start and end dates.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding()
            .frame(maxWidth: 500)
            .frame(maxWidth: .infinity)
        }
        .background(PeakTheme.highlight.opacity(0.2))
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    start = chosenStart
                    end = chosenEnd
                    dismiss()
                }
                .fontWeight(.semibold)
            }
        }
    }

    private var weekdayHeader: some View {
        let symbols = displayCalendar.shortStandaloneWeekdaySymbols
        return LazyVGrid(columns: columns) {
            ForEach(0..<7) { index in
                Text(symbols[(displayCalendar.firstWeekday - 1 + index) % 7])
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityHidden(true)
    }

    private var dayGrid: some View {
        let cal = displayCalendar
        let first = cal.dateInterval(of: .month, for: month)?.start ?? cal.startOfDay(for: month)
        let offset = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        let days = (0..<42).map { cal.date(byAdding: .day, value: $0 - offset, to: first) ?? first }

        return GeometryReader { geometry in
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(days, id: \.self) { day in
                    dayButton(day)
                }
            }
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 8)
                    .updating($dragRange) { drag, range, _ in
                        range = rangeForDrag(drag, days: days, size: geometry.size)
                    }
                    .onEnded { drag in
                        guard let range = rangeForDrag(drag, days: days, size: geometry.size) else { return }
                        choose(range.lowerBound, range.upperBound)
                        pendingStart = nil
                    }
            )
        }
        .frame(height: rowHeight * 6)
    }

    private func dayButton(_ day: Date) -> some View {
        let activeRange = selection
        let selected = activeRange.contains(day)
        let endpoint = day == activeRange.lowerBound || day == activeRange.upperBound
        let isCurrentMonth = calendar.isDate(day, equalTo: month, toGranularity: .month)
        return Button {
            if let anchor = pendingStart {
                choose(anchor, day)
                pendingStart = nil
            } else {
                choose(day, day)
                pendingStart = day
            }
        } label: {
            Text(day, format: .dateTime.day().locale(locale))
                .font(endpoint ? .callout.weight(.semibold) : .callout)
                .foregroundStyle(endpoint ? Color.white : isCurrentMonth || selected ? Color.primary : Color.secondary)
                .frame(maxWidth: .infinity)
                .frame(height: rowHeight)
                .background {
                    if selected {
                        Rectangle().fill(endpoint ? PeakTheme.accent : PeakTheme.accent.opacity(0.15))
                            .padding(.vertical, 4)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(day, format: .dateTime.weekday(.wide).month(.wide).day().year().locale(locale)))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func monthButton(_ title: LocalizedStringKey, icon: String, offset: Int) -> some View {
        Button {
            guard let first = displayCalendar.dateInterval(of: .month, for: month)?.start,
                  let next = displayCalendar.date(byAdding: .month, value: offset, to: first) else { return }
            month = next
        } label: {
            Image(systemName: icon)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
    }

    private func choose(_ a: Date, _ b: Date) {
        chosenStart = min(a, b)
        chosenEnd = max(a, b)
    }

    private func rangeForDrag(_ drag: DragGesture.Value, days: [Date], size: CGSize) -> ClosedRange<Date>? {
        guard size.width > 0, rowHeight > 0,
              CGRect(origin: .zero, size: size).contains(drag.startLocation) else { return nil }
        func day(at point: CGPoint) -> Date {
            let column = min(6, max(0, Int(point.x / (size.width / 7))))
            let row = min(5, max(0, Int(point.y / rowHeight)))
            return days[row * 7 + (layoutDirection == .rightToLeft ? 6 - column : column)]
        }
        let first = day(at: drag.startLocation)
        let last = day(at: drag.location)
        return min(first, last)...max(first, last)
    }
}
