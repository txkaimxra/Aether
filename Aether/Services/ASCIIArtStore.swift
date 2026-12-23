import Foundation
import UIKit

enum ASCIIArtStore {
    private static var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private static var fileURL: URL {
        documentsDirectory.appendingPathComponent("ascii_frames.json")
    }

    private static var sourceImageURL: URL {
        documentsDirectory.appendingPathComponent("ascii_source.jpg")
    }

    /// Loads user-imported frames or bundled `ascii_frames.json`. Returns empty array if none exist,
    /// allowing `ASCIIBackgroundView` to render the smooth animated geometric ribbon wave fallback.
    static func loadUserFrames() -> [[String]] {
        if let bundled = Bundle.main.url(forResource: "ascii_frames", withExtension: "json"),
           let frames = decode(bundled) {
            return frames
        }
        if let frames = decode(fileURL) {
            return frames
        }
        return []
    }

    static func save(_ frames: [[String]]) {
        guard let data = try? JSONEncoder().encode(frames) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    static func saveSourceImage(_ image: UIImage) {
        guard let data = image.jpegData(compressionQuality: 0.85) else { return }
        try? data.write(to: sourceImageURL, options: .atomic)
    }

    static func loadSourceImage() -> UIImage? {
        guard let data = try? Data(contentsOf: sourceImageURL) else { return nil }
        return UIImage(data: data)
    }

    static func clearCustomArt() {
        try? FileManager.default.removeItem(at: fileURL)
        try? FileManager.default.removeItem(at: sourceImageURL)
    }

    private static func decode(_ url: URL) -> [[String]]? {
        guard let data = try? Data(contentsOf: url),
              let frames = try? JSONDecoder().decode([[String]].self, from: data),
              !frames.isEmpty else { return nil }
        return frames
    }
}
