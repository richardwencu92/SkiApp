import SwiftUI

enum TripSection: String, CaseIterable, Identifiable {
    case event = "Event"
    case travel = "Travel"
    case rentalCar = "Rental Car"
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

struct TripGearView: View {
    @AppStorage private var packedGear: Int
    @AppStorage private var liftPass: LiftPass

    init(tripID: UUID) {
        _packedGear = AppStorage(wrappedValue: 0, "packedGear.\(tripID.uuidString)")
        _liftPass = AppStorage(wrappedValue: .unselected, "liftPass.\(tripID.uuidString)")
    }

    var body: some View {
        List {
            Section("Gear") {
                ForEach([GearItem.skis, .boots, .poles, .helmet, .goggles]) { item in
                    checklistRow(item)
                }
            }

            Section("Clothing") {
                ForEach([GearItem.gloves, .outerwear, .layers, .socks]) { item in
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
        }
    }

    private func checklistRow(_ item: GearItem) -> some View {
        let isPacked = packedGear & item.mask != 0
        return Button {
            packedGear ^= item.mask
        } label: {
            HStack(spacing: 12) {
                Image(systemName: item.icon)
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
        case gloves = 5, outerwear = 6, layers = 7, socks = 8, pass = 9

        var id: Self { self }
        var mask: Int { 1 << rawValue }

        var icon: String {
            switch self {
            case .skis: "figure.skiing.downhill"
            case .boots: "shoe.fill"
            case .poles: "line.diagonal"
            case .helmet: "shield.fill"
            case .goggles: "eyeglasses"
            case .gloves: "hand.raised.fill"
            case .outerwear: "jacket.fill"
            case .layers: "tshirt.fill"
            case .socks: "sock"
            case .pass: "ticket.fill"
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
            case .outerwear: "Jacket and snow pants"
            case .layers: "Base layers"
            case .socks: "Ski socks"
            case .pass: "Lift pass"
            }
        }
    }
}
