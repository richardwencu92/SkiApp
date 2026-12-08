import ImageIO
import PhotosUI
import SwiftUI

enum TripCoverEdit {
    case resortPhoto
    case stock(SkiCoverArtwork)
    case upload(Data)

    static let maxUploadBytes = 350_000
}

enum SkiCoverArtwork: String, CaseIterable {
    case powderTurn, snowboardAir, snowyCabin, redGondola, firstTracks
    case chaletSkis, winterRoadTrip, pineRun, alpineAurora

    var title: LocalizedStringKey {
        switch self {
        case .powderTurn: "Powder Turn"
        case .snowboardAir: "Snowboard Air"
        case .snowyCabin: "Snowy Cabin"
        case .redGondola: "Red Gondola"
        case .firstTracks: "First Tracks"
        case .chaletSkis: "Chalet Skis"
        case .winterRoadTrip: "Winter Road Trip"
        case .pineRun: "Pine Run"
        case .alpineAurora: "Alpine Aurora"
        }
    }

    var jpeg: Data? { NSDataAsset(name: rawValue)?.data }
    var image: UIImage? { jpeg.flatMap { UIImage(data: $0) } }
}

struct TripCoverField: View {
    let trip: SharedTrip
    let store: SharedTripStore
    let isNew: Bool
    @Binding var edit: TripCoverEdit?

    var body: some View {
        Section {
            if let edit {
                preview(for: edit)
                changePhotoLink
            } else if !isNew {
                SharedTripCoverView(trip: trip, store: store)
                changePhotoLink
            } else {
                NavigationLink {
                    TripCoverPicker(edit: $edit)
                } label: {
                    Label("Choose Cover Photo", systemImage: "photo.badge.plus")
                        .font(PeakTheme.display(.headline))
                        .foregroundStyle(PeakTheme.action)
                        .padding(.top, 126)
                        .padding(.bottom, 16)
                        .frame(maxWidth: .infinity, minHeight: 176, alignment: .bottom)
                        .background {
                            AlpineCoverBackdrop()
                                .accessibilityHidden(true)
                        }
                        .clipShape(.rect(cornerRadius: PeakTheme.coverCornerRadius))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var changePhotoLink: some View {
        NavigationLink {
            TripCoverPicker(edit: $edit)
        } label: {
            Label("Change Cover Photo", systemImage: "photo")
        }
    }

    private func preview(for edit: TripCoverEdit) -> TripCoverView {
        switch edit {
        case .resortPhoto:
            TripCoverView(resort: trip.resort, isBreckenridge: trip.preview.isBreckenridge)
        case .stock(let artwork):
            TripCoverView(resort: trip.resort, uploadedImage: artwork.image, usesResortPhoto: false)
        case .upload(let data):
            TripCoverView(resort: trip.resort, uploadedImage: UIImage(data: data), usesResortPhoto: false)
        }
    }
}

private struct TripCoverPicker: View {
    @Binding var edit: TripCoverEdit?
    @Environment(\.dismiss) private var dismiss
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var loadingPhoto = false
    @State private var photoError = false

    private var selectedStock: SkiCoverArtwork? {
        if case .stock(let artwork) = edit { return artwork }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(spacing: 12) {
                    PhotosPicker(selection: $selectedPhoto, matching: .images) {
                        Label("Upload a Photo", systemImage: "photo.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        choose(.resortPhoto)
                    } label: {
                        Label("Use Resort Photo", systemImage: "mountain.2")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    if loadingPhoto { ProgressView("Preparing photo…") }
                }

                Text("Ski Artwork")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 142), spacing: 12)], spacing: 12) {
                    ForEach(SkiCoverArtwork.allCases, id: \.self) { artwork in
                        artworkButton(artwork)
                    }
                }
            }
            .padding()
        }
        .peakPageBackground()
        .navigationTitle("Cover Photo")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(loadingPhoto)
        .task(id: selectedPhoto) {
            guard let item = selectedPhoto else { return }
            loadingPhoto = true
            defer { loadingPhoto = false }
            do {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let photo = Self.preparePhoto(data) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                try Task.checkCancellation()
                choose(.upload(photo))
            } catch {
                if !Task.isCancelled {
                    photoError = true
                    selectedPhoto = nil
                }
            }
        }
        .alert("Couldn’t Load Cover Photo", isPresented: $photoError) {
            Button("OK", role: .cancel) {}
        }
    }

    private func artworkButton(_ artwork: SkiCoverArtwork) -> some View {
        Button {
            choose(.stock(artwork))
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { geometry in
                    Group {
                        if let image = artwork.image {
                            Image(uiImage: image).resizable().scaledToFill()
                                .frame(width: geometry.size.width, height: geometry.size.height)
                        } else {
                            Image(systemName: "mountain.2")
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .foregroundStyle(PeakTheme.accent)
                        }
                    }
                    .background(PeakTheme.highlight)
                    .clipShape(.rect(cornerRadius: 10))
                }
                .frame(height: 96)
                .accessibilityHidden(true)
                HStack {
                    Text(artwork.title)
                        .font(.caption.weight(.medium))
                    Spacer(minLength: 0)
                    if selectedStock == artwork {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(PeakTheme.accent)
                    }
                }
            }
            .foregroundStyle(.primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selectedStock == artwork ? .isSelected : [])
    }

    private func choose(_ cover: TripCoverEdit) {
        edit = cover
        dismiss()
    }

    private static func preparePhoto(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        for maxSide in [1400, 1000, 720] {
            let options = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxSide,
            ] as CFDictionary
            if let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options),
               let jpeg = UIImage(cgImage: thumbnail).jpegData(compressionQuality: 0.75),
               jpeg.count <= TripCoverEdit.maxUploadBytes {
                return jpeg
            }
        }
        return nil
    }
}

struct SharedTripCoverView: View {
    let trip: SharedTrip
    let store: SharedTripStore
    var height: CGFloat = 176
    var fillsCard = false

    @State private var loadedCover: LoadedCover?

    private struct LoadedCover {
        let reference: String
        let image: UIImage
    }

    private var uploadReference: String? {
        guard let cover = trip.cover, cover.hasPrefix("upload:") else { return nil }
        return cover
    }

    var body: some View {
        TripCoverView(
            resort: trip.resort,
            height: height,
            isBreckenridge: trip.preview.isBreckenridge,
            stockResort: uploadReference == nil ? trip.cover : nil,
            uploadedImage: loadedCover?.reference == uploadReference ? loadedCover?.image : nil,
            usesResortPhoto: uploadReference == nil,
            fillsCard: fillsCard
        )
        .task(id: uploadReference) {
            guard let reference = uploadReference, loadedCover?.reference != reference,
                  let data = try? await store.loadCover(tripID: trip.id, reference: reference),
                  let image = UIImage(data: data), !Task.isCancelled else { return }
            loadedCover = LoadedCover(reference: reference, image: image)
        }
    }
}
