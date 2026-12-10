import SwiftUI

enum TripSection: String, CaseIterable, Identifiable {
    case event = "Event"
    case travel = "Travel"
    case lodging = "Lodging"
    case gear = "Gear"
    case expenses = "Expenses"

    var id: Self { self }

    var icon: String {
        switch self {
        case .event: "calendar"
        case .travel: "airplane"
        case .lodging: "bed.double"
        case .gear: "checklist"
        case .expenses: "receipt"
        }
    }
}

struct TripSectionSelector: View {
    @Binding var selectedSection: TripSection

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 0) {
                ForEach(TripSection.allCases) { section in
                    Button {
                        selectedSection = section
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: section.icon)
                                .font(.body)
                                .accessibilityHidden(true)
                            Text(LocalizedStringKey(section.rawValue))
                                .font(PeakTheme.display(.caption2))
                                .multilineTextAlignment(.center)
                        }
                        .foregroundStyle(selectedSection == section ? PeakTheme.action : .secondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .overlay(alignment: .bottom) {
                            if selectedSection == section {
                                Rectangle()
                                    .fill(PeakTheme.action)
                                    .frame(width: 24, height: 2)
                                    .allowsHitTesting(false)
                                    .accessibilityHidden(true)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selectedSection == section ? .isSelected : [])
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
        }
        .background(.bar)
    }

}

struct SharedPlanningAccess {
    let isOrganizer: Bool
    var ownsLodging = false
    var userID: String? = nil
    let ownedRentalIDs: Set<UUID>
    var lockedRentalDrivers: [UUID: String] = [:]
    var rentalDriverIDs: Set<UUID> = []
    var payerOptions: [SharedTripMember] = []
    let displayName: String
}

private struct SharedPlanningAccessKey: EnvironmentKey {
    static let defaultValue: SharedPlanningAccess? = nil
}

extension EnvironmentValues {
    var sharedPlanningAccess: SharedPlanningAccess? {
        get { self[SharedPlanningAccessKey.self] }
        set { self[SharedPlanningAccessKey.self] = newValue }
    }
}

struct TripGearView: View {
    let trip: SkiTrip
    let onSaveOffers: ([TripGearOffer]) -> Bool
    let communal: () -> CommunalItemsSection
    @Environment(\.locale) private var locale
    @AppStorage private var packedGear: Int
    private var personalSkiCosts: PersonalSkiCosts
    @State private var editingDayTicket = false
    @State private var dayTicketInput = ""

    init(trip: SkiTrip, checklistKey: String? = nil, onSaveOffers: @escaping ([TripGearOffer]) -> Bool,
         communal: @escaping () -> CommunalItemsSection) {
        self.trip = trip
        self.onSaveOffers = onSaveOffers
        self.communal = communal
        let key = checklistKey ?? trip.id.uuidString
        personalSkiCosts = PersonalSkiCosts(checklistKey: key)
        _packedGear = AppStorage(wrappedValue: 0, "packedGear.\(key)")
    }

    private var borrowedMask: Int {
        TripGearOffer.borrowedMask(for: trip.id, in: trip.gearOffers ?? [], locale: locale)
    }

    var body: some View {
        let borrowed = borrowedMask
        let otherBorrowed = (trip.gearOffers ?? []).filter {
            $0.claimedBy == trip.id && $0.resolvedChecklistItem(locale: locale) == nil
        }
        TripGearList(trip: trip, onSave: onSaveOffers) {
            Section("Gear") {
                ForEach(TripGearItem.equipment) { item in
                    checklistRow(item, borrowed: borrowed)
                }
                ForEach(otherBorrowed) { offer in
                    LabeledContent {
                        borrowedStatus
                    } label: {
                        Text(verbatim: offer.item)
                    }
                }
            }

            Section("Clothing") {
                ForEach(TripGearItem.clothing) { item in
                    checklistRow(item, borrowed: borrowed)
                }
            }

            Section("Lift Tickets") {
                Picker("Pass type", selection: Binding(
                    get: { ticketOptions.contains(personalSkiCosts.liftPass) ? personalSkiCosts.liftPass : .unselected },
                    set: { personalSkiCosts.liftPass = $0 }
                )) {
                    ForEach(ticketOptions, id: \.self) { pass in
                        Text(pass.title).tag(pass)
                    }
                }
                .pickerStyle(.menu)

                if personalSkiCosts.liftPass == .dayPasses {
                    Toggle("25% Friends & Family Discount", isOn: Binding(
                        get: { personalSkiCosts.friendsAndFamilyDiscount },
                        set: { personalSkiCosts.friendsAndFamilyDiscount = $0 }
                    ))
                    if personalSkiCosts.friendsAndFamilyDiscount {
                        LabeledContent("Discounted Day Pass per Day") {
                            Text(personalSkiCosts.dayTicketRate(for: trip.resort)
                                .formatted(TripCost.displayFormat(locale: locale)))
                        }
                    }
                }

                checklistRow(.pass)
                blackoutNotice
            }

            communal()

            if personalSkiCosts.rentalGear & ~borrowed != 0 || personalSkiCosts.liftPass == .dayPasses {
                let days = PersonalSkiCosts.skiDays(from: trip.startDate, to: trip.endDate)
                Section {
                    LabeledContent("Ski Days") { Text(days, format: .number) }
                    if personalSkiCosts.liftPass == .dayPasses {
                        Button {
                            dayTicketInput = TripCost.input(personalSkiCosts.dayTicketCents(for: trip.resort), locale: locale)
                            editingDayTicket = true
                        } label: {
                            LabeledContent("Day Pass per Day") {
                                Text(TripCost.amount(personalSkiCosts.dayTicketCents(for: trip.resort))
                                    .formatted(TripCost.displayFormat(locale: locale)))
                                Image(systemName: "pencil")
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                    LabeledContent("Gear Rentals & Day Passes") {
                        Text(personalSkiCosts.estimate(days: days, resort: trip.resort, excludingRentalGear: borrowed).formatted(TripCost.displayFormat(locale: locale)))
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Gear rentals are estimated at $60 per day. Arrival and departure days are excluded.")
                        if personalSkiCosts.liftPass == .dayPasses {
                            if personalSkiCosts.dayTicketOverride != nil {
                                Text("Using your day pass price.")
                            } else if ResortDayTicketRates.publishedCents(for: trip.resort) == nil {
                                Text("No resort estimate available. Using $150 per ski day.")
                            }
                        }
                    }
                }
            }
        }
        .alert("Day Pass per Day", isPresented: $editingDayTicket) {
            TextField("Price (USD)", text: $dayTicketInput)
                .keyboardType(.decimalPad)
            Button("Save") {
                if let cents = TripCost.cents(from: dayTicketInput, locale: locale) {
                    personalSkiCosts.dayTicketOverride = cents
                }
            }
            .disabled(TripCost.cents(from: dayTicketInput, locale: locale) == nil)
            if personalSkiCosts.dayTicketOverride != nil {
                Button("Reset to Estimated Price") { personalSkiCosts.dayTicketOverride = nil }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enter the adult ticket price for one ski day.")
        }
    }

    private var passNetwork: ResortPassNetwork? { ResortPassNetwork.forResort(trip.resort) }

    private var ticketOptions: [LiftPass] {
        switch passNetwork {
        case .epic: [.unselected, .epic, .dayPasses]
        case .ikon: [.unselected, .ikon, .dayPasses]
        case nil: [.unselected, .dayPasses]
        }
    }

    @ViewBuilder
    private var blackoutNotice: some View {
        if let network = passNetwork {
            let dates = network.blackouts(for: trip)
            VStack(alignment: .leading, spacing: 5) {
                if !dates.isEmpty {
                    Label("Blackout dates during this trip", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                    Text(dates.map { $0.formatted(.dateTime.month(.abbreviated).day().locale(locale)) }
                        .formatted(.list(type: .and).locale(locale)))
                } else if network.hasCalendar(for: trip) {
                    Text("No listed blackout dates during this trip")
                } else {
                    Text("No blackout calendar available for these dates")
                }
                Text(network.passNote(for: trip.resort))
                    .foregroundStyle(.secondary)
                Link("Official blackout dates", destination: network.source(for: trip.resort))
            }
            .font(.footnote)
        } else {
            Text("No pass blackout dates available for this resort.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var packedItems: Int {
        let legacyOuterwear = 1 << 6
        guard packedGear & legacyOuterwear != 0 else { return packedGear }
        return (packedGear & ~legacyOuterwear) | TripGearItem.jacket.mask | TripGearItem.snowPants.mask
    }

    @ViewBuilder
    private func checklistRow(_ item: TripGearItem, borrowed: Int = 0) -> some View {
        let isPacked = packedItems & item.mask != 0
        if borrowed & item.mask != 0 {
            LabeledContent {
                borrowedStatus
            } label: {
                gearLabel(item)
            }
        } else if item.canRent {
            let status: GearStatus = personalSkiCosts.rentalGear & item.mask != 0 ? .rent : (isPacked ? .packed : .notPacked)
            LabeledContent {
                Picker(LocalizedStringKey(item.title), selection: Binding(
                    get: { status },
                    set: { setGearStatus($0, for: item) }
                )) {
                    ForEach(GearStatus.allCases, id: \.self) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            } label: {
                gearLabel(item)
            }
        } else {
            Button {
                packedGear = packedItems ^ item.mask
            } label: {
                HStack {
                    gearLabel(item)
                    Spacer()
                    Image(systemName: isPacked ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isPacked ? Color.accentColor : .secondary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(Text(isPacked ? "Packed" : "Not packed"))
        }
    }

    private var borrowedStatus: some View {
        Label("Borrowed", systemImage: "checkmark.circle.fill")
            .foregroundStyle(PeakTheme.action)
    }

    private func gearLabel(_ item: TripGearItem) -> some View {
        HStack(spacing: 12) {
            item.icon
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(item.title))
                .foregroundStyle(.primary)
        }
        .frame(minHeight: 28)
    }

    private func setGearStatus(_ status: GearStatus, for item: TripGearItem) {
        packedGear = status == .packed ? packedItems | item.mask : packedItems & ~item.mask
        personalSkiCosts.rentalGear = status == .rent ? personalSkiCosts.rentalGear | item.mask : personalSkiCosts.rentalGear & ~item.mask
    }

    private enum GearStatus: CaseIterable {
        case notPacked, packed, rent

        var title: LocalizedStringKey {
            switch self {
            case .notPacked: "Not packed"
            case .packed: "Packed"
            case .rent: "Rent"
            }
        }
    }

    enum LiftPass: String, CaseIterable {
        case unselected = "Select a pass"
        case ikon = "Ikon"
        case epic = "Epic"
        case dayPasses = "Day Passes"

        var title: LocalizedStringKey {
            self == .dayPasses ? "Day Pass" : LocalizedStringKey(rawValue)
        }
    }
}

extension TripGearItem {
    @ViewBuilder
    var icon: some View {
        switch self {
        case .skis: Image(systemName: "figure.skiing.downhill")
        case .boots: SnowGearIcon(item: .boots).stroke(lineWidth: 1.65)
        case .poles: SnowGearIcon(item: .poles).stroke(lineWidth: 1.65)
        case .helmet: SnowGearIcon(item: .helmet).stroke(lineWidth: 1.65)
        case .goggles: SnowGearIcon(item: .goggles).stroke(lineWidth: 1.65)
        case .gloves: Image(systemName: "hand.raised.fill")
        case .jacket: Image(systemName: "jacket.fill")
        case .snowPants: SnowGearIcon(item: .snowPants).stroke(lineWidth: 1.65)
        case .layers: Image(systemName: "tshirt.fill")
        case .pass: Image(systemName: "ticket.fill")
        }
    }
}

private struct SnowGearIcon: Shape {
    enum Item {
        case boots, poles, helmet, goggles, snowPants
    }

    let item: Item

    func path(in rect: CGRect) -> Path {
        let size = min(rect.width, rect.height) / 24
        let offset = CGPoint(x: rect.midX - size * 12, y: rect.midY - size * 12)
        var path = Path()

        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        func move(_ x: CGFloat, _ y: CGFloat) { path.move(to: point(x, y)) }
        func line(_ x: CGFloat, _ y: CGFloat) { path.addLine(to: point(x, y)) }
        func curve(_ x: CGFloat, _ y: CGFloat, _ cx: CGFloat, _ cy: CGFloat) {
            path.addQuadCurve(to: point(x, y), control: point(cx, cy))
        }

        switch item {
        case .snowPants:
            move(5, 3)
            line(19, 3)
            line(20, 10)
            line(21, 21)
            line(14, 21)
            line(12, 10)
            line(10, 21)
            line(3, 21)
            line(4, 10)
            path.closeSubpath()
            move(5, 6)
            line(19, 6)
            move(4, 14)
            line(9, 15)
            move(15, 15)
            line(20, 14)
            move(4, 18)
            line(10, 18)
            move(14, 18)
            line(20, 18)
        case .boots:
            move(4, 20)
            line(4, 16)
            line(6, 13)
            line(6, 3)
            line(14, 3)
            line(14, 10)
            line(17, 15)
            line(20, 16)
            curve(22, 18, 22, 16)
            line(22, 20)
            path.closeSubpath()
            move(4, 17)
            line(19, 17)
            move(7, 7)
            line(12, 7)
            move(7, 11)
            line(12, 11)
        case .poles:
            move(8, 3)
            line(4, 21)
            move(18, 3)
            line(14, 21)
            move(4, 4)
            line(8, 5)
            move(14, 4)
            line(18, 5)
            move(2, 17)
            line(8, 19)
            move(12, 17)
            line(18, 19)
        case .helmet:
            move(3, 15)
            line(3, 12)
            curve(12, 4, 3, 4)
            curve(21, 12, 21, 4)
            line(21, 14)
            line(13, 14)
            line(11, 19)
            line(7, 19)
            curve(3, 15, 3, 19)
            path.closeSubpath()
            move(6, 12)
            curve(11, 8, 6, 8)
            move(13, 14)
            line(21, 17)
        case .goggles:
            move(3, 8)
            curve(6, 6, 3, 6)
            line(18, 6)
            curve(21, 8, 21, 6)
            line(21, 14)
            curve(18, 17, 21, 17)
            line(15, 17)
            line(12, 14)
            line(9, 17)
            line(6, 17)
            curve(3, 14, 3, 17)
            path.closeSubpath()
            move(1, 9)
            line(3, 9)
            move(21, 9)
            line(23, 9)
            move(1, 13)
            line(3, 13)
            move(21, 13)
            line(23, 13)
            move(6, 12)
            line(9, 9)
        }
        return path.applying(CGAffineTransform(a: size, b: 0, c: 0, d: size, tx: offset.x, ty: offset.y))
    }
}

enum TripCountLimit {
    static let capacity = 50
    static let parkingSpots = 20
    static let bedsPerRoom = 12
    static let passengerSeats = 15
}

struct TripCountStepper<Label: View>: View {
    @Binding var value: Int
    let minimum: Int
    let maximum: Int
    @ViewBuilder let label: () -> Label

    var body: some View {
        Stepper(
            onIncrement: value < maximum ? increment : nil,
            onDecrement: value > minimum ? decrement : nil,
            label: label
        )
    }

    private func increment() {
        guard value < maximum else { return }
        value += 1
    }

    private func decrement() {
        guard value > minimum else { return }
        value -= 1
    }
}
