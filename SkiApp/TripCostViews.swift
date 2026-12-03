import SwiftUI

enum TripCost {
    static func amount(_ cents: Int64) -> Decimal {
        Decimal(cents) / 100
    }

    static func total(_ costs: [Int64]) -> Decimal? {
        guard !costs.isEmpty else { return nil }
        return costs.reduce(Decimal.zero) { $0 + amount($1) }
    }

    static func input(_ cents: Int64?, locale: Locale) -> String {
        cents.map { amount($0).formatted(.number.locale(locale).grouping(.never)) } ?? ""
    }

    static func isValid(_ input: String, locale: Locale) -> Bool {
        input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || cents(from: input, locale: locale) != nil
    }

    static func cents(from input: String, locale: Locale) -> Int64? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let amount = try? Decimal(trimmed, format: .number.locale(locale), lenient: false),
              amount >= 0, amount <= Self.amount(Int64.max) else { return nil }
        let cents = amount * 100
        let integer = NSDecimalNumber(decimal: cents).int64Value
        return Decimal(integer) == cents ? integer : nil
    }
}

struct TripCostField: View {
    @Binding var cost: String
    let locale: Locale

    var body: some View {
        Section("Cost") {
            TextField("Total Cost (USD)", text: $cost)
                .keyboardType(.decimalPad)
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
    let participantCount: Int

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
                    Text((total / Decimal(participantCount)).formatted(.currency(code: "USD").locale(locale)))
                }
            } else {
                Text("No costs entered yet.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Cost Split")
        } footer: {
            Text("Split evenly across the organizer and all participants (\(participantCount) total).")
            if !enteredCosts.isEmpty && enteredCosts.count < costs.count {
                Text("Only entered costs are included.")
            }
        }
    }
}
