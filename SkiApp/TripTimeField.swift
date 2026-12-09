import SwiftUI

struct TripTimeField: View {
    @Environment(\.locale) private var locale
    @Binding var time: String
    let title: LocalizedStringKey
    var allowsClear = false
    @State private var selectedTime = Date()
    @State private var showingPicker = false

    var body: some View {
        Button {
            selectedTime = TripClock.parse(time, locale: locale) ?? TripClock.defaultTime
            showingPicker = true
        } label: {
            LabeledContent(title) {
                Text(time.isEmpty ? String(localized: "Select Time", locale: locale) : TripClock.label(time, locale: locale))
            }
            .peakSelectionBox()
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showingPicker) {
            NavigationStack {
                VStack(spacing: 0) {
                    DatePicker(title, selection: $selectedTime, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .environment(\.timeZone, TripClock.timeZone)
                        .labelsHidden()
                    if allowsClear && !time.isEmpty {
                        Button("Clear Time", role: .destructive) {
                            time = ""
                            showingPicker = false
                        }
                        .frame(minHeight: 44)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .navigationTitle(title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showingPicker = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") {
                                time = TripClock.encode(selectedTime)
                                showingPicker = false
                            }
                        }
                    }
            }
            .presentationDetents([.medium])
        }
    }
}

enum TripClock {
    static let timeZone = TimeZone(secondsFromGMT: 0)!

    static var defaultTime: Date {
        let local = formatter(locale: Locale(identifier: "en_US_POSIX"))
        local.timeZone = .current
        local.dateFormat = "HH:mm"
        return parse(local.string(from: .now), locale: local.locale) ?? .now
    }

    // Store wall-clock time without tying it to the device or airport time zone.
    static func parse(_ value: String, locale: Locale) -> Date? {
        let canonical = formatter(locale: Locale(identifier: "en_US_POSIX"))
        canonical.dateFormat = "HH:mm"
        if let time = canonical.date(from: value), canonical.string(from: time) == value { return time }

        let local = formatter(locale: locale)
        local.timeStyle = .short
        if let time = local.date(from: value) { return time }

        canonical.dateFormat = "h:mm a"
        return canonical.date(from: value)
    }

    static func label(_ value: String, locale: Locale) -> String {
        guard let time = parse(value, locale: locale) else { return value }
        let display = formatter(locale: locale)
        display.timeStyle = .short
        return display.string(from: time)
    }

    static func encode(_ time: Date) -> String {
        let canonical = formatter(locale: Locale(identifier: "en_US_POSIX"))
        canonical.dateFormat = "HH:mm"
        return canonical.string(from: time)
    }

    private static func formatter(locale: Locale) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        return formatter
    }
}
