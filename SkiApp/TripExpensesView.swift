import FirebaseFirestore
import SwiftUI

struct TripExpense: Codable, Identifiable {
    var id = UUID().uuidString
    var title = ""
    var category: TripExpenseCategory? = nil
    var cents: Int64 = 0
    let payerID: String
    var splitIDs: [String]
    var createdBy: String
    var createdAt = Date()
}

enum TripExpenseCategory: String, Codable, CaseIterable, Identifiable {
    case gas, groceries, drinks, other

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .gas: "Gas"
        case .groceries: "Groceries"
        case .drinks: "Drinks"
        case .other: "Other"
        }
    }
}

enum TripExpenseChange {
    case add, edit, remove
}

struct ExpensePerson: Identifiable {
    let id: String
    let name: String
    let going: Bool
    var photo: Data = Data()
}

struct SharedTripExpensesView<Costs: View>: View {
    let trip: SharedTrip
    let members: [SharedTripMember]
    let store: SharedTripStore
    let tripCharges: [TripReimbursements.Charge]?
    let personalCost: Decimal
    @ViewBuilder let costs: () -> Costs

    @State private var expenses: [TripExpense] = []
    @State private var listener: ListenerRegistration?
    @State private var loaded = false
    @State private var failed = false

    private var people: [ExpensePerson] {
        members.filter { trip.memberIDs.contains($0.id) }.map {
            ExpensePerson(id: $0.id, name: $0.id == store.userID ? store.displayName : $0.name, going: $0.status == .going, photo: $0.photoThumbnail ?? Data())
        }
    }

    var body: some View {
        TripExpensesView(expenses: expenses, people: people, userID: store.userID,
                         isOrganizer: trip.organizerID == store.userID,
                         availability: failed ? .failed(listen) : loaded ? .ready : .loading,
                         tripCharges: tripCharges, personalCost: personalCost) { expense, change in
            try await store.saveExpense(expense, tripID: trip.id, change: change)
        } costs: {
            costs()
        }
        .onAppear(perform: listen)
        .onDisappear {
            listener?.remove()
            listener = nil
        }
    }

    private func listen() {
        listener?.remove()
        failed = false
        listener = store.watchExpenses(tripID: trip.id) { result in
            Task { @MainActor in
                switch result {
                case .success(let expenses):
                    self.expenses = expenses
                    loaded = true
                    failed = false
                case .failure:
                    failed = true
                }
            }
        }
    }
}

enum TripExpenseAvailability {
    case loading, ready, failed(() -> Void)
}

struct TripExpensesView<Costs: View>: View {
    let expenses: [TripExpense]
    let people: [ExpensePerson]
    let userID: String
    let isOrganizer: Bool
    var availability: TripExpenseAvailability = .ready
    let tripCharges: [TripReimbursements.Charge]?
    let personalCost: Decimal
    let save: (TripExpense, TripExpenseChange) async throws -> Void
    @ViewBuilder let costs: () -> Costs

    @Environment(\.locale) private var locale
    @State private var editor: TripExpense?

    var body: some View {
        List {
            Section {
                netCost
            } footer: {
                Text("Car and lodging are already included above.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Section {
                switch availability {
                case .loading:
                    ProgressView()
                case .failed(let retry):
                    Text("Couldn’t Load Expenses").foregroundStyle(.secondary)
                    Button("Try Again", action: retry)
                        .tint(PeakTheme.pine)
                case .ready:
                    Button("Add Expense", systemImage: "plus") {
                        let going = people.filter(\.going).map(\.id)
                        editor = TripExpense(payerID: userID, splitIDs: going.isEmpty ? [userID] : going, createdBy: userID)
                    }
                    .tint(PeakTheme.pine)
                    .disabled(!people.contains { $0.id == userID })

                    if expenses.isEmpty {
                        Text("No shared expenses yet.").foregroundStyle(.secondary)
                    } else {
                        ForEach(expenses.sorted { $0.createdAt > $1.createdAt }) { expense in
                            if isOrganizer || expense.createdBy == userID {
                                Button { editor = expense } label: { expenseRow(expense) }
                                    .buttonStyle(.plain)
                                    .accessibilityHint("Edit expense")
                            } else {
                                expenseRow(expense)
                            }
                        }
                    }
                }
            } header: {
                Text("Other Shared Expenses")
            }
        }
        .peakTripList()
        .sheet(item: $editor) { expense in
            TripExpenseForm(expense: expense, people: people, locale: locale,
                            existing: expenses.contains { $0.id == expense.id }, save: save)
        }
    }

    private var summary: TripReimbursements.Summary? {
        guard case .ready = availability, let tripCharges else { return nil }
        return TripReimbursements.summary(
            for: userID,
            charges: tripCharges + expenses.map { .init(expense: $0) }
        )
    }

    private var netCost: some View {
        let summary = summary
        return DisclosureGroup {
            if let summary {
                if summary.balances.isEmpty {
                    Text("No outstanding balances with other participants.")
                        .foregroundStyle(.secondary)
                }
                ForEach(summary.balances) { balance in
                    let participant = people.first { $0.id == balance.id }
                    let displayName = name(balance.id)
                    LabeledContent {
                        Text(currency(abs(balance.cents) / 100))
                    } label: {
                        HStack(spacing: 8) {
                            ProfileAvatar(photoData: participant?.photo ?? Data(), size: 28, name: displayName)
                                .accessibilityHidden(true)
                            if balance.cents > 0 {
                                Text("You owe \(displayName)")
                            } else {
                                Text("\(displayName) owes you")
                            }
                        }
                    }
                }
                if personalCost > 0 {
                    LabeledContent("Gear Rentals & Day Passes", value: currency(personalCost))
                }
            } else {
                Text("Net cost is available when trip costs and shared expenses are loaded.")
                    .foregroundStyle(.secondary)
            }
            costs()
        } label: {
            LabeledContent("Your Net Cost", value: summary.map { currency($0.shareCents / 100 + personalCost) } ?? "—")
        }
    }

    private func expenseRow(_ expense: TripExpense) -> some View {
        LabeledContent {
            Text(formatted(expense.cents))
        } label: {
            Text(verbatim: expense.title)
            Text((expense.category ?? .other).title)
                .foregroundStyle(.secondary)
            Text("Paid by \(name(expense.payerID)) · Split \(expense.splitIDs.count) ways")
                .foregroundStyle(.secondary)
        }
    }

    private func name(_ id: String) -> String {
        if id == userID { return String(localized: "You", locale: locale) }
        return people.first { $0.id == id }?.name ?? String(localized: "Participant", locale: locale)
    }

    private func formatted(_ cents: Int64) -> String {
        currency(TripCost.amount(cents))
    }

    private func currency(_ amount: Decimal) -> String {
        amount.formatted(TripCost.displayFormat(locale: locale).precision(.fractionLength(2)))
    }
}

private struct TripExpenseForm: View {
    let people: [ExpensePerson]
    let locale: Locale
    let existing: Bool
    let save: (TripExpense, TripExpenseChange) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft: TripExpense
    @State private var amount: String
    @State private var splitMode: SplitMode

    private enum SplitMode: Hashable {
        case everyoneGoing, selected
    }
    @State private var saving = false
    @State private var failed = false
    @State private var confirmingDelete = false

    init(expense: TripExpense, people: [ExpensePerson], locale: Locale, existing: Bool,
         save: @escaping (TripExpense, TripExpenseChange) async throws -> Void) {
        self.people = people
        self.locale = locale
        self.existing = existing
        self.save = save
        _draft = State(initialValue: expense)
        _amount = State(initialValue: TripCost.input(existing ? expense.cents : nil, locale: locale))
        _splitMode = State(initialValue: existing ? .selected : .everyoneGoing)
    }

    private var availableIDs: Set<String> { Set(people.map(\.id)) }
    private var normalized: TripExpense {
        var expense = draft
        expense.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        expense.cents = TripCost.cents(from: amount, locale: locale) ?? 0
        expense.category = draft.category ?? .other
        expense.splitIDs = splitMode == .everyoneGoing
            ? people.filter(\.going).map(\.id).sorted()
            : Set(draft.splitIDs).intersection(availableIDs).sorted()
        return expense
    }

    private var canSave: Bool {
        let expense = normalized
        return !expense.title.isEmpty && expense.title.utf8.count <= 120 &&
            (1...100_000_000).contains(expense.cents) &&
            availableIDs.contains(expense.payerID) && !expense.splitIDs.isEmpty
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Expense name", text: $draft.title)
                    Picker("Category", selection: Binding(
                        get: { draft.category ?? .other },
                        set: { draft.category = $0 }
                    )) {
                        ForEach(TripExpenseCategory.allCases) { category in
                            Text(category.title).tag(category)
                        }
                    }
                    TextField("Amount (USD)", text: $amount)
                        .keyboardType(.decimalPad)
                }
                Section("Split") {
                    Picker("Split", selection: $splitMode) {
                        Text("Everyone Going").tag(SplitMode.everyoneGoing)
                        Text("Selected People").tag(SplitMode.selected)
                    }
                    .pickerStyle(.segmented)

                    if splitMode == .selected {
                        ForEach(people) { person in
                            Toggle(isOn: Binding(
                                get: { draft.splitIDs.contains(person.id) },
                                set: { selected in
                                    if selected { draft.splitIDs.append(person.id) }
                                    else { draft.splitIDs.removeAll { $0 == person.id } }
                                }
                            )) {
                                Text(verbatim: person.name)
                            }
                        }
                    } else {
                        Text("Split evenly among everyone marked Going.")
                            .foregroundStyle(.secondary)
                    }
                }
                if existing {
                    Button("Delete Expense", role: .destructive) { confirmingDelete = true }
                }
            }
            .peakTripList()
            .navigationTitle(existing ? "Edit Expense" : "Add Expense")
            .navigationBarTitleDisplayMode(.inline)
            .disabled(saving)
            .interactiveDismissDisabled(saving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { submit(remove: false) }
                        .tint(PeakTheme.pine)
                        .disabled(saving || !canSave)
                }
            }
            .confirmationDialog("Delete Expense?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete Expense", role: .destructive) { submit(remove: true) }
            }
            .alert("Couldn’t Save Expense", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    private func submit(remove: Bool) {
        guard !saving else { return }
        saving = true
        let expense = normalized
        Task {
            defer { saving = false }
            do {
                try await save(expense, remove ? .remove : existing ? .edit : .add)
                dismiss()
            } catch {
                failed = true
            }
        }
    }
}
