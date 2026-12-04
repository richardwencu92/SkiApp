import SwiftUI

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

    static func input(_ cents: Int64?, locale: Locale) -> String {
        cents.map { amount($0).formatted(.number.locale(locale).precision(.fractionLength(2))) } ?? ""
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
                .onChange(of: isEditing) { _, editing in
                    if !editing, let cents = TripCost.cents(from: cost, locale: locale) {
                        cost = TripCost.input(cents, locale: locale)
                    }
                }
            }
            if !TripCost.isValid(cost, locale: locale) {
                Text("Enter a nonnegative amount with up to two decimal places.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct TripCostSummary: View {
    let costs: [Int64?]
    let capacity: Int?
    var finalizedCount: Int?
    var canFinalize = false
    var onFinalize: (() -> Void)?

    @Environment(\.locale) private var locale
    @Environment(\.sharedPlanningAccess) private var access

    var body: some View {
        let enteredCosts = costs.compactMap { $0 }
        Section {
            if let total = TripCost.total(enteredCosts) {
                if access?.isOrganizer != false {
                    LabeledContent("Total Cost") {
                        Text(total.formatted(.currency(code: "USD").locale(locale)))
                    }
                }
                LabeledContent("Per Person") {
                    if let share = TripCost.perPerson(total: total, headcount: finalizedCount ?? capacity) {
                        Text(share.formatted(.currency(code: "USD").locale(locale)))
                    } else {
                        Text("Capacity not set")
                    }
                }
            } else {
                Text("No costs entered yet.")
                    .foregroundStyle(.secondary)
            }
            if canFinalize, let onFinalize {
                Button(finalizedCount == nil ? "Finalize Costs" : "Update Finalized Costs", action: onFinalize)
            }
        } header: {
            if finalizedCount == nil { Text("Estimated Cost") } else { Text("Finalized Cost") }
        } footer: {
            if let finalizedCount {
                Text("Split across \(finalizedCount) trip members at finalization.")
            } else if let capacity, capacity > 0 {
                Text("Estimate based on trip capacity (\(capacity) people).")
            }
            if finalizedCount == nil && !enteredCosts.isEmpty && enteredCosts.count < costs.count {
                Text("Only entered costs are included.")
            }
        }
    }
}
