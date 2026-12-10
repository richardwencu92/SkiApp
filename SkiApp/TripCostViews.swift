import SwiftUI

struct TripPayerPicker: View {
    @Environment(\.sharedPlanningAccess) private var access
    @Binding var payerID: String?
    let defaultPayer: LocalizedStringKey

    var body: some View {
        if let options = access?.payerOptions, !options.isEmpty {
            Picker("Paid by", selection: Binding(
                get: { payerID.flatMap { id in options.contains { $0.id == id } ? id : nil } },
                set: { payerID = $0 }
            )) {
                Text(defaultPayer).tag(nil as String?)
                ForEach(options) { member in
                    Text(verbatim: member.name).tag(Optional(member.id))
                }
            }
            .pickerStyle(.menu)
        }
    }
}

struct FinalizedTripCosts: Codable {
    let participantCount: Int
    let lodgingCents: Int64?
    let carCents: Int64?

    var costs: [Int64?] { [lodgingCents, carCents] }
    var hasCosts: Bool { lodgingCents != nil || carCents != nil }
}

enum TripCost {
    enum FinalizationError: Error {
        case unavailable
        case amountTooLarge
    }

    static func sumCents(_ costs: [Int64]) throws -> Int64? {
        guard !costs.isEmpty else { return nil }
        return try costs.reduce(0) { total, cost in
            let (sum, overflow) = total.addingReportingOverflow(cost)
            guard !overflow else { throw FinalizationError.amountTooLarge }
            return sum
        }
    }

    static func perPerson(total: Decimal, headcount: Int?) -> Decimal? {
        guard let headcount, headcount > 0 else { return nil }
        return total / Decimal(headcount)
    }

    static func amount(_ cents: Int64) -> Decimal {
        Decimal(cents) / 100
    }

    static func total(_ costs: [Int64]) -> Decimal? {
        guard !costs.isEmpty else { return nil }
        return costs.reduce(Decimal.zero) { $0 + amount($1) }
    }

    static func displayFormat(locale: Locale) -> Decimal.FormatStyle.Currency {
        Decimal.FormatStyle.Currency(code: "USD", locale: locale)
            .precision(.fractionLength(0))
            .rounded(rule: .toNearestOrAwayFromZero)
    }

    static func input(_ cents: Int64?, locale: Locale) -> String {
        cents.map { amount($0).formatted(.number.locale(locale).precision(.fractionLength(0...2))) } ?? ""
    }

    static func isValid(_ input: String, locale: Locale, required: Bool = false) -> Bool {
        if input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return !required }
        return cents(from: input, locale: locale) != nil
    }

    static func groupedInput(_ input: String, locale: Locale) -> String {
        guard let parts = inputParts(input, locale: locale) else { return input }
        guard !parts.whole.isEmpty || parts.fraction != nil,
              let whole = Int64(parts.whole.isEmpty ? "0" : parts.whole) else { return input }
        let grouped = whole.formatted(.number.locale(locale))
        guard let fraction = parts.fraction else { return grouped }
        return grouped + (locale.decimalSeparator ?? ".") + fraction
    }

    static func cents(from input: String, locale: Locale) -> Int64? {
        guard let parts = inputParts(input, locale: locale),
              !parts.whole.isEmpty || parts.fraction?.isEmpty == false else { return nil }
        let fraction = parts.fraction ?? ""
        guard fraction.count <= 2,
              let whole = Int64(parts.whole.isEmpty ? "0" : parts.whole),
              let fractionalCents = Int64(fraction.padding(toLength: 2, withPad: "0", startingAt: 0)),
              whole <= (Int64.max - fractionalCents) / 100 else { return nil }
        return whole * 100 + fractionalCents
    }

    private static func inputParts(_ input: String, locale: Locale) -> (whole: String, fraction: String?)? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        for symbol in ["US$", "$"] where text.hasPrefix(symbol) {
            text = String(text.dropFirst(symbol.count)).trimmingCharacters(in: .whitespaces)
            break
        }

        if let separator = locale.groupingSeparator, !separator.isEmpty {
            text = text.replacingOccurrences(of: separator, with: "")
        }
        let parts = text.components(separatedBy: locale.decimalSeparator ?? ".")
        guard parts.count <= 2 else { return nil }
        let digits = parts.map { part in part.compactMap { character -> String? in
            guard let digit = character.wholeNumberValue, (0...9).contains(digit) else { return nil }
            return String(digit)
        }.joined() }
        guard zip(parts, digits).allSatisfy({ $0.count == $1.count }) else { return nil }
        return (digits[0], digits.count == 2 ? digits[1] : nil)
    }
}

struct PersonalSkiCosts: DynamicProperty {
    @AppStorage var rentalGear: Int
    @AppStorage var liftPass: TripGearView.LiftPass
    @AppStorage private var storedDayTicketCents: Int
    @AppStorage var friendsAndFamilyDiscount: Bool

    init(checklistKey: String) {
        _rentalGear = AppStorage(wrappedValue: 0, "rentalGear.\(checklistKey)")
        _liftPass = AppStorage(wrappedValue: .unselected, "liftPass.\(checklistKey)")
        _storedDayTicketCents = AppStorage(wrappedValue: -1, "dayTicketCents.\(checklistKey)")
        _friendsAndFamilyDiscount = AppStorage(wrappedValue: false, "friendsAndFamilyDiscount.\(checklistKey)")
    }

    static func skiDays(from start: Date, to end: Date, calendar: Calendar = .current) -> Int {
        let nights = calendar.dateComponents([.day], from: calendar.startOfDay(for: start),
                                              to: calendar.startOfDay(for: end)).day ?? 0
        return max(0, nights - 1)
    }

    static let rentalCents = 6_000

    var dayTicketOverride: Int64? {
        get { storedDayTicketCents >= 0 ? Int64(storedDayTicketCents) : nil }
        nonmutating set { storedDayTicketCents = newValue.flatMap(Int.init(exactly:)) ?? -1 }
    }

    func dayTicketCents(for resort: String) -> Int64 {
        dayTicketOverride ?? Int64(ResortDayTicketRates.publishedCents(for: resort) ?? ResortDayTicketRates.fallbackCents)
    }

    func dayTicketRate(for resort: String) -> Decimal {
        let baseRate = TripCost.amount(dayTicketCents(for: resort))
        guard friendsAndFamilyDiscount else { return baseRate }
        var discounted = baseRate * 75 / 100
        var rounded = Decimal.zero
        NSDecimalRound(&rounded, &discounted, 2, .plain)
        return rounded
    }

    func estimate(days: Int, resort: String, excludingRentalGear borrowed: Int = 0) -> Decimal {
        let rentalRate = rentalGear & ~borrowed != 0 ? TripCost.amount(Int64(Self.rentalCents)) : 0
        let ticketRate = liftPass == .dayPasses ? dayTicketRate(for: resort) : 0
        return Decimal(days) * (rentalRate + ticketRate)
    }
}

struct TripCostField: View {
    @Binding var cost: String
    let locale: Locale
    var isRequired = false
    @FocusState private var isEditing: Bool

    var body: some View {
        Section(isRequired ? "Estimated Cost (Required)" : "Estimated Cost") {
            HStack(spacing: 8) {
                Text("$")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Estimated Total (USD)", text: Binding(
                    get: { cost },
                    set: { cost = TripCost.groupedInput($0, locale: locale) }
                ))
                .keyboardType(.decimalPad)
                .focused($isEditing)
                .keyboardDoneToolbar(focus: $isEditing)
                .onChange(of: isEditing) { _, editing in
                    if !editing, let cents = TripCost.cents(from: cost, locale: locale) {
                        cost = TripCost.input(cents, locale: locale)
                    }
                }
            }
            .peakInputBox()
            if !TripCost.isValid(cost, locale: locale) {
                Text("Enter $0 or more, with up to two decimal places.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct TripCostDisclosure<Content: View>: View {
    let estimate: Decimal?
    @ViewBuilder let content: () -> Content
    @Environment(\.locale) private var locale

    var body: some View {
        DisclosureGroup {
            content()
                .font(.subheadline)
        } label: {
            HStack {
                Text("Est. per person")
                Spacer(minLength: 8)
                Text(estimate?.formatted(TripCost.displayFormat(locale: locale)) ?? "—")
                    .fontWeight(.semibold)
                    .foregroundStyle(PeakTheme.action)
            }
            .font(.subheadline)
        }
    }
}

struct TripCostSummary: View {
    let costs: [Int64?]
    let capacity: Int?
    var finalizedCount: Int?
    var canFinalize = false
    var onFinalize: (() -> Void)?
    var personalSkiCost: Decimal?
    var isCompact = false
    var emptyMessage: LocalizedStringKey = "No costs entered yet."

    @Environment(\.locale) private var locale
    @Environment(\.sharedPlanningAccess) private var access

    private var total: Decimal? { TripCost.total(costs.compactMap { $0 }) }

    private var share: Decimal? {
        total.flatMap { TripCost.perPerson(total: $0, headcount: finalizedCount ?? capacity) }
    }

    private var estimate: Decimal? {
        if let share { return share + (personalSkiCost ?? 0) }
        if total == nil, let personalSkiCost, personalSkiCost > 0 { return personalSkiCost }
        return nil
    }

    var body: some View {
        if isCompact {
            TripCostDisclosure(estimate: estimate) {
                rows
                notes
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } else {
            Section {
                rows
            } header: {
                if finalizedCount == nil { Text("Estimated Cost") } else { Text("Finalized Cost") }
            } footer: {
                notes
            }
        }
    }

    @ViewBuilder
    private var rows: some View {
        let currency = TripCost.displayFormat(locale: locale)
        if let total {
            if access?.isOrganizer != false {
                LabeledContent(personalSkiCost == nil ? "Total Cost" : "Shared Trip Total") {
                    Text(total.formatted(currency))
                }
            }
            LabeledContent(personalSkiCost == nil ? "Per Person" : "Your Share of Car & Lodging") {
                if let share {
                    Text(share.formatted(currency))
                } else {
                    Text("Set Max People to estimate")
                }
            }
        } else {
            Text(emptyMessage)
                .foregroundStyle(.secondary)
        }
        if let personalSkiCost {
            if personalSkiCost > 0 {
                LabeledContent("Gear Rentals & Day Passes") {
                    Text(personalSkiCost.formatted(currency))
                }
            }
            if !isCompact, let share {
                LabeledContent("Your Estimated Cost") {
                    Text((share + personalSkiCost).formatted(currency))
                }
            }
        }
        if canFinalize, let onFinalize {
            Button(finalizedCount == nil ? "Finalize Costs" : "Update Finalized Costs", action: onFinalize)
        }
    }

    @ViewBuilder
    private var notes: some View {
        if let finalizedCount {
            Text("Shared costs were split among the \(finalizedCount) people in the trip when costs were finalized.")
        } else if let capacity, capacity > 0 {
            Text("Estimated share assumes a full trip (\(capacity) people).")
        }
        if finalizedCount == nil && costs.contains(where: { $0 != nil }) && costs.contains(nil) {
            Text("The estimate only includes costs entered so far.")
        }
    }
}
