import SwiftUI

struct TripCoverView: View {
    var resort: String
    var height: CGFloat = 176
    var isBreckenridge = false
    var stockResort: String?
    var uploadedImage: UIImage?
    var usesResortPhoto = true
    var fillsCard = false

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
        if let uploadedImage {
            cover(Image(uiImage: uploadedImage), label: Text("Cover Photo"))
        } else if !usesResortPhoto {
            placeholder
        } else if stockResort == nil, isBreckenridge, let photo = UIImage(named: "Breckenridge.jpg") {
            creditedCover(Image(uiImage: photo), label: Text(resort)) {
                credits(
                    author: "Jasen Miller",
                    source: URL(string: "https://commons.wikimedia.org/wiki/File:Breckenridge_Ski_Resort_from_town.jpg")!,
                    license: "CC BY 2.0",
                    licenseURL: URL(string: "https://creativecommons.org/licenses/by/2.0/")!
                )
            }
        } else if let photo = Self.photos[stockResort ?? resort] {
            AsyncImage(url: photo.imageURL) { phase in
                if let image = phase.image {
                    creditedCover(image, label: Text(stockResort ?? resort)) {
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

    @ViewBuilder
    private func creditedCover(_ image: Image, label: Text, @ViewBuilder attribution: () -> some View) -> some View {
        if fillsCard {
            cover(image, label: label)
                .overlay(alignment: .topLeading) {
                    attribution()
                        .foregroundStyle(.white)
                        .padding(6)
                        .background(.black.opacity(0.75), in: .rect(cornerRadius: 6))
                        .padding(8)
                }
        } else {
            VStack(alignment: .leading, spacing: 5) {
                cover(image, label: label)
                attribution()
            }
        }
    }

    private func cover(_ image: Image, label: Text) -> some View {
        GeometryReader { geometry in
            image
                .resizable()
                .scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .accessibilityLabel(label)
        }
        .frame(height: height)
        .clipShape(.rect(cornerRadius: fillsCard ? 0 : PeakTheme.coverCornerRadius))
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
        AlpineCoverBackdrop()
            .frame(height: height)
            .clipShape(.rect(cornerRadius: fillsCard ? 0 : PeakTheme.coverCornerRadius))
            .accessibilityHidden(true)
    }
}

struct AlpineCoverBackdrop: View {
    var body: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.height, geometry.size.width) * 0.42
            ZStack {
                LinearGradient(colors: [PeakTheme.coverSky, PeakTheme.highlight],
                               startPoint: .topLeading, endPoint: .bottomTrailing)

                Circle()
                    .fill(PeakTheme.coverSun)
                    .frame(width: size * 0.36)
                    .offset(x: size * 0.48, y: -size * 0.44)

                Image(systemName: "mountain.2.fill")
                    .font(.system(size: size, weight: .light))
                    .foregroundStyle(PeakTheme.coverRidge)
                    .offset(y: -size * 0.14)

                HStack(alignment: .bottom, spacing: 5) {
                    pine(size: size * 0.3)
                    pine(size: size * 0.43)
                    pine(size: size * 0.34)
                }
                .offset(x: size * 0.48, y: size * 0.32)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func pine(size: CGFloat) -> some View {
        Image(systemName: "tree.fill")
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(PeakTheme.pine)
    }
}
