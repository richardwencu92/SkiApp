import SwiftUI

struct TripCalendarView: View {
    let trips: [SkiTrip]
    let onSelectTrip: (SkiTrip.ID) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var month = Date.now
    @State private var selectedDay: Date?
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)

    private var calendar: Calendar {
        var calendar = Calendar.current
        calendar.locale = locale
        return calendar
    }

    private var displayedTrips: [SkiTrip] {
        if let selectedDay {
            return trips.filter { includes(selectedDay, in: $0) }
        }
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return [] }
        return trips.filter { $0.startDate < interval.end && $0.endDate >= interval.start }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    monthHeader
                    monthGrid
                    tripAgenda
                }
                .padding()
            }
            .peakPageBackground()
            .navigationTitle("Trip Calendar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var monthHeader: some View {
        HStack {
            monthButton("Previous Month", icon: "chevron.backward", offset: -1)
            Spacer()
            Text(month, format: .dateTime.month(.wide).year().locale(locale))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            monthButton("Next Month", icon: "chevron.forward", offset: 1)
        }
    }

    private func monthButton(_ title: LocalizedStringKey, icon: String, offset: Int) -> some View {
        Button {
            guard let start = calendar.dateInterval(of: .month, for: month)?.start,
                  let next = calendar.date(byAdding: .month, value: offset, to: start) else { return }
            month = next
            selectedDay = nil
        } label: {
            Image(systemName: icon)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(title))
    }

    private var monthGrid: some View {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let firstWeekday = calendar.firstWeekday - 1
        let monthStart = calendar.dateInterval(of: .month, for: month)?.start ?? month
        let offset = (calendar.component(.weekday, from: monthStart) - calendar.firstWeekday + 7) % 7
        let days = calendar.range(of: .day, in: .month, for: month)?.count ?? 0

        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(0..<7) { index in
                Text(symbols[(index + firstWeekday) % 7])
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            ForEach(0..<offset + days, id: \.self) { index in
                if index >= offset,
                   let day = calendar.date(byAdding: .day, value: index - offset, to: monthStart) {
                    dayCell(day)
                } else {
                    Color.clear.frame(height: 44)
                }
            }
        }
    }

    private func dayCell(_ day: Date) -> some View {
        let isSelected = selectedDay.map { calendar.isDate($0, inSameDayAs: day) } ?? false
        let hasTrip = trips.contains { includes(day, in: $0) }

        return Button {
            selectedDay = isSelected ? nil : day
        } label: {
            VStack(spacing: 3) {
                Text(day, format: .dateTime.day().locale(locale))
                    .font(.callout)
                Circle()
                    .fill(hasTrip ? Color.accentColor : Color.clear)
                    .frame(width: 5, height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(isSelected ? Color.accentColor.opacity(0.18) : .clear, in: .rect(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(day, format: .dateTime.weekday().month().day().year().locale(locale)))
        .accessibilityValue(hasTrip ? Text("Trip planned") : Text(""))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var tripAgenda: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let selectedDay {
                Text(selectedDay, format: .dateTime.weekday(.wide).month(.wide).day().locale(locale))
                    .font(.headline)
            } else {
                Text("Trips This Month")
                    .font(.headline)
            }

            if displayedTrips.isEmpty {
                Text(selectedDay == nil ? "No trips this month." : "No trips on this date.")
                    .foregroundStyle(.secondary)
            }

            ForEach(displayedTrips) { trip in
                Button {
                    onSelectTrip(trip.id)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(trip.name).font(.headline)
                            Text(trip.resort).font(.subheadline)
                            Text(trip.dateLabel(locale: locale)).font(.footnote)
                        }
                        Spacer()
                        Image(systemName: "chevron.forward")
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(.primary)
                    .padding(12)
                    .background(PeakTheme.highlight, in: .rect(cornerRadius: 12))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func includes(_ day: Date, in trip: SkiTrip) -> Bool {
        calendar.startOfDay(for: trip.startDate) <= day && day <= calendar.startOfDay(for: trip.endDate)
    }
}
