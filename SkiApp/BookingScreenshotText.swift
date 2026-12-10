import Foundation
import ImageIO
import Vision

nonisolated enum BookingScreenshotText {
    struct Scan: Sendable {
        let text: String
        let photo: Data?
    }

    static func read(_ imageData: Data) async throws -> String {
        try await scan(imageData).text
    }

    static func scan(_ imageData: Data, extractsPhoto: Bool = false) async throws -> Scan {
        try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            let image = extractsPhoto ? normalizedImage(imageData) : nil
            let handler = image.map { VNImageRequestHandler(cgImage: $0, options: [:]) }
                ?? VNImageRequestHandler(data: imageData, options: [:])
            try handler.perform([request])

            let observations = (request.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }
            var rows: [[VNRecognizedTextObservation]] = []
            for observation in observations {
                if let previous = rows.last?.first,
                   abs(previous.boundingBox.midY - observation.boundingBox.midY) <
                    min(previous.boundingBox.height, observation.boundingBox.height) / 2 {
                    rows[rows.count - 1].append(observation)
                } else {
                    rows.append([observation])
                }
            }
            let text = rows.map { row in
                row.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
                    .compactMap { $0.topCandidates(1).first?.string }
                    .joined(separator: " ")
            }.joined(separator: "\n")
            let photo = image.flatMap { LodgingScreenshotPhoto.extract(from: $0, textBoxes: observations.map(\.boundingBox)) }
            return Scan(text: text, photo: photo)
        }.value
    }

    private static func normalizedImage(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1800,
        ] as CFDictionary)
    }
}
