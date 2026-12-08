import SwiftUI

struct FirstRunTip: View {
    enum Topic: String {
        case welcome, createTrip, profile, tripTabs, gearShare

        var title: LocalizedStringKey {
            switch self {
            case .welcome: "Welcome to Peak Plans"
            case .createTrip: "Start with the basics"
            case .profile: "Make your profile yours"
            case .tripTabs: "Explore your trip tabs"
            case .gearShare: "Share spare gear"
            }
        }

        var message: LocalizedStringKey {
            switch self {
            case .welcome: "Tap + to create a trip or join with an invite code."
            case .createTrip: "Pick a resort and dates, then set how many people can join, including you. You can invite friends after you create the trip."
            case .profile: "Add a display name, a photo, and your skiing or snowboarding level."
            case .tripTabs: "Use the tabs below to add flights, coordinate rides, pick a room, and check your gear."
            case .gearShare: "Tap Offer Gear to lend an item. Tap Claim Gear to reserve something to borrow."
            }
        }

        var storageKey: String { "onboarding.\(rawValue).dismissed" }
    }

    let topic: Topic
    @AppStorage private var dismissed: Bool

    init(_ topic: Topic) {
        self.topic = topic
        _dismissed = AppStorage(wrappedValue: false, topic.storageKey)
    }

    var body: some View {
        if !dismissed {
            VStack(alignment: .leading, spacing: 8) {
                Text(topic.title)
                    .font(PeakTheme.display(.headline))
                Text(topic.message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Got it") { dismissed = true }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.borderless)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(.regularMaterial, in: .rect(cornerRadius: 14))
        }
    }
}
