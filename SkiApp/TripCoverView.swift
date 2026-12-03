import SwiftUI

struct TripCoverView: View {
    let trip: SkiTrip
    var height: CGFloat = 176

    @ViewBuilder
    var body: some View {
        if let photo = UIImage(named: "Breckenridge.jpg") {
            VStack(alignment: .leading, spacing: 5) {
                GeometryReader { geometry in
                    Image(uiImage: photo)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                        .accessibilityLabel("Breckenridge Ski Resort viewed from town")
                }
                .frame(height: height)
                .clipShape(.rect(cornerRadius: 20))

                if !trip.isBreckenridge {
                    Text("Breckenridge · Sample cover photo")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 5) {
                    Link("Photo by Jasen Miller", destination: URL(string: "https://commons.wikimedia.org/wiki/File:Breckenridge_Ski_Resort_from_town.jpg")!)
                    Text("·")
                    Link("CC BY 2.0", destination: URL(string: "https://creativecommons.org/licenses/by/2.0/")!)
                    Text("· Cropped to fit")
                }
                .font(.caption2)
            }
        } else {
            Image(systemName: "mountain.2.fill")
                .font(.system(size: 60, weight: .light))
                .foregroundStyle(Color.blue.opacity(0.65))
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background {
                    LinearGradient(
                        colors: [Color.blue.opacity(0.23), Color.cyan.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
                .clipShape(.rect(cornerRadius: 20))
                .accessibilityHidden(true)
        }
    }
}
