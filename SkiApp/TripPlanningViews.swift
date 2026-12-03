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
    @AppStorage private var liftPass: LiftPass

    init(trip: SkiTrip, checklistKey: String? = nil, onSaveOffers: @escaping ([TripGearOffer]) -> Bool) {
        self.trip = trip
        self.onSaveOffers = onSaveOffers
        let key = checklistKey ?? trip.id.uuidString
        _packedGear = AppStorage(wrappedValue: 0, "packedGear.\(key)")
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

            Section("Lift Pass") {
                Picker("Pass type", selection: $liftPass) {
                    ForEach(LiftPass.allCases, id: \.self) { pass in
                        Text(LocalizedStringKey(pass.rawValue)).tag(pass)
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

    private func checklistRow(_ item: GearItem) -> some View {
        let isPacked = packedItems & item.mask != 0
        return Button {
            packedGear = packedItems ^ item.mask
        } label: {
            HStack(spacing: 12) {
                item.icon
                    .foregroundStyle(.secondary)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                Text(LocalizedStringKey(item.title))
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: isPacked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isPacked ? Color.accentColor : .secondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(Text(isPacked ? "Packed" : "Not packed"))
    }

    private enum LiftPass: String, CaseIterable {
        case unselected = "Select a pass"
        case ikon = "Ikon"
        case epic = "Epic"
        case dayPasses = "Day Passes"
    }

    private enum GearItem: Int, Identifiable {
        case skis = 0, boots = 1, poles = 2, helmet = 3, goggles = 4
        case gloves = 5, layers = 7, socks = 8, pass = 9, jacket = 10, snowPants = 11

        var id: Self { self }
        var mask: Int { 1 << rawValue }

        @ViewBuilder
        var icon: some View {
            switch self {
            case .skis: Image(systemName: "figure.skiing.downhill")
            case .boots: Image(systemName: "shoe.fill")
            case .poles: Image(systemName: "line.diagonal")
            case .helmet: Image(systemName: "shield.fill")
            case .goggles: Image(systemName: "eyeglasses")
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
            case .pass: "Lift pass"
            }
        }
    }
}
