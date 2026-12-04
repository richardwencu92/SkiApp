import SwiftUI

enum TripSection: String, CaseIterable, Identifiable {
    case event = "Event"
    case travel = "Travel"
    case rentalCar = "Car"
    case lodging = "Lodging"
    case gear = "Gear"

    var id: Self { self }

    var icon: String {
        switch self {
        case .event: "calendar"
        case .travel: "airplane"
        case .rentalCar: "car"
        case .lodging: "bed.double"
        case .gear: "checklist"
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
                                .font(.caption2)
                                .multilineTextAlignment(.center)
                        }
                        .foregroundStyle(selectedSection == section ? PeakTheme.accent : .secondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if selectedSection == section {
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(PeakTheme.accent.opacity(0.13))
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
    let ownedRentalIDs: Set<UUID>
    var lockedRentalDrivers: [UUID: String] = [:]
    var rentalDriverIDs: Set<UUID> = []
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
    @AppStorage private var packedGear: Int
    @AppStorage private var rentalGear: Int
    @AppStorage private var liftPass: LiftPass

    init(trip: SkiTrip, checklistKey: String? = nil, onSaveOffers: @escaping ([TripGearOffer]) -> Bool) {
        self.trip = trip
        self.onSaveOffers = onSaveOffers
        let key = checklistKey ?? trip.id.uuidString
        _packedGear = AppStorage(wrappedValue: 0, "packedGear.\(key)")
        _rentalGear = AppStorage(wrappedValue: 0, "rentalGear.\(key)")
        _liftPass = AppStorage(wrappedValue: .unselected, "liftPass.\(key)")
    }

    var body: some View {
        List {
            Section("Gear") {
                ForEach([GearItem.skis, .boots, .poles, .helmet, .goggles]) { item in
                    checklistRow(item)
                }
            }

            Section("Clothing") {
                ForEach([GearItem.gloves, .jacket, .snowPants, .layers, .socks]) { item in
                    checklistRow(item)
                }
            }

            Section("Lift Tickets") {
                Picker("Pass type", selection: $liftPass) {
                    ForEach(LiftPass.allCases, id: \.self) { pass in
                        Text(pass.title).tag(pass)
                    }
                }
                .pickerStyle(.menu)

                checklistRow(.pass)
            }

            AvailableGearSection(trip: trip, onSave: onSaveOffers)
        }
        .peakPageBackground()
    }

    private var packedItems: Int {
        let legacyOuterwear = 1 << 6
        guard packedGear & legacyOuterwear != 0 else { return packedGear }
        return (packedGear & ~legacyOuterwear) | GearItem.jacket.mask | GearItem.snowPants.mask
    }

    @ViewBuilder
    private func checklistRow(_ item: GearItem) -> some View {
        let isPacked = packedItems & item.mask != 0
        if item.canRent {
            let status: GearStatus = rentalGear & item.mask != 0 ? .rent : (isPacked ? .packed : .notPacked)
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

    private func gearLabel(_ item: GearItem) -> some View {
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

    private func setGearStatus(_ status: GearStatus, for item: GearItem) {
        packedGear = status == .packed ? packedItems | item.mask : packedItems & ~item.mask
        rentalGear = status == .rent ? rentalGear | item.mask : rentalGear & ~item.mask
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

    private enum LiftPass: String, CaseIterable {
        case unselected = "Select a pass"
        case ikon = "Ikon"
        case epic = "Epic"
        case dayPasses = "Day Passes"

        var title: LocalizedStringKey {
            self == .dayPasses ? "Day Pass" : LocalizedStringKey(rawValue)
        }
    }

    private enum GearItem: Int, Identifiable {
        case skis = 0, boots = 1, poles = 2, helmet = 3, goggles = 4
        case gloves = 5, layers = 7, socks = 8, pass = 9, jacket = 10, snowPants = 11

        var id: Self { self }
        var mask: Int { 1 << rawValue }
        var canRent: Bool { self == .skis || self == .boots || self == .poles || self == .helmet }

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
            case .snowPants: Text(verbatim: "👖")
            case .layers: Image(systemName: "tshirt.fill")
            case .socks: Text(verbatim: "🧦")
            case .pass: Image(systemName: "ticket.fill")
            }
        }

        var title: String {
            switch self {
            case .skis: "Skis or snowboard"
            case .boots: "Boots"
            case .poles: "Poles"
            case .helmet: "Helmet"
            case .goggles: "Goggles"
            case .gloves: "Gloves or mittens"
            case .jacket: "Ski jacket"
            case .snowPants: "Snow pants"
            case .layers: "Base layers"
            case .socks: "Ski socks"
            case .pass: "Lift Tickets"
            }
        }
    }
}

private struct SnowGearIcon: Shape {
    enum Item {
        case boots, poles, helmet, goggles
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
