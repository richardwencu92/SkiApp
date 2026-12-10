import Foundation

enum TripReimbursements {
    struct Charge {
        let cents: Int64
        let payerID: String
        let splitIDs: [String]

        init(cents: Int64, payerID: String, splitIDs: [String]) {
            self.cents = cents
            self.payerID = payerID
            self.splitIDs = splitIDs
        }

        init(expense: TripExpense) {
            self.init(cents: expense.cents, payerID: expense.payerID, splitIDs: expense.splitIDs)
        }
    }

    struct ParticipantBalance: Identifiable {
        let id: String
        // Positive means you owe this participant.
        let cents: Decimal
    }

    struct Summary {
        var shareCents: Decimal = 0
        var balances: [ParticipantBalance] = []
    }

    static func summary(for userID: String, charges: [Charge]) -> Summary {
        var summary = Summary()
        var balances: [String: Decimal] = [:]

        for charge in charges where charge.cents > 0 {
            let participants = Set(charge.splitIDs).sorted()
            guard !participants.isEmpty else { continue }

            let share = charge.cents / Int64(participants.count)
            let remainder = charge.cents % Int64(participants.count)
            for (index, participant) in participants.enumerated() {
                let cents = Decimal(share + (Int64(index) < remainder ? 1 : 0))
                if participant == userID {
                    summary.shareCents += cents
                    if charge.payerID != userID {
                        balances[charge.payerID, default: 0] += cents
                    }
                } else if charge.payerID == userID {
                    balances[participant, default: 0] -= cents
                }
            }
        }

        summary.balances = balances.compactMap { id, cents in
            cents == 0 ? nil : ParticipantBalance(id: id, cents: cents)
        }.sorted { $0.id < $1.id }
        return summary
    }
}
