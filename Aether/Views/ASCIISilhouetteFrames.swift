import Foundation

enum ASCIISilhouetteFrames {
    /// Clean geometric ribbon wave frames used as an optional preset sequence.
    static let frames: [[String]] = (0..<12).map { step in
        let phase = Double(step) * (.pi * 2.0 / 12.0)
        return ImageToASCIIConverter.geometricWaveFrame(columns: 64, rows: 32, phase: phase, style: .filled)
    }
}
