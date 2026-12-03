import SwiftUI

struct TripCoverView: View {
    var resort: String
    var height: CGFloat = 176
    var isBreckenridge = false

    private struct ResortPhoto: Decodable {
        let imageURL: URL
        let sourceURL: URL
        let author: String
        let license: String
        let licenseURL: URL
    }

    private static let photos: [String: ResortPhoto] = {
        guard let url = Bundle.main.url(forResource: "ResortPhotos", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: ResortPhoto].self, from: data)) ?? [:]
    }()

    var body: some View {
        if isBreckenridge, let photo = UIImage(named: "Breckenridge.jpg") {
            VStack(alignment: .leading, spacing: 5) {
                cover(Image(uiImage: photo))
                credits(
                    author: "Jasen Miller",
                    source: URL(string: "https://commons.wikimedia.org/wiki/File:Breckenridge_Ski_Resort_from_town.jpg")!,
                    license: "CC BY 2.0",
                    licenseURL: URL(string: "https://creativecommons.org/licenses/by/2.0/")!
                )
            }
        } else if let photo = Self.photos[resort] {
            AsyncImage(url: photo.imageURL) { phase in
                if let image = phase.image {
                    VStack(alignment: .leading, spacing: 5) {
                        cover(image)
                        credits(author: photo.author, source: photo.sourceURL, license: photo.license, licenseURL: photo.licenseURL)
                    }
                } else {
                    placeholder
                }
            }
        } else {
            placeholder
        }
    }

    private func cover(_ image: Image) -> some View {
        GeometryReader { geometry in
            image
                .resizable()
                .scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .accessibilityLabel(Text(resort))
        }
        .frame(height: height)
        .clipShape(.rect(cornerRadius: 20))
    }

    private func credits(author: String, source: URL, license: String, licenseURL: URL) -> some View {
        HStack(spacing: 5) {
            Link(destination: source) { Text("Photo by \(author)") }
            Text("·")
            Link(license, destination: licenseURL)
            Text("· Cropped to fit")
        }
        .font(.caption2)
    }

    private var placeholder: some View {
        Image(systemName: "mountain.2.fill")
            .font(.system(size: 60, weight: .light))
            .foregroundStyle(PeakTheme.accent.opacity(0.8))
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background {
                LinearGradient(
                    colors: [PeakTheme.accent.opacity(0.23), PeakTheme.highlight],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
            .clipShape(.rect(cornerRadius: 20))
            .accessibilityHidden(true)
    }
}
