import CoreGraphics
import UIKit

enum ImageToASCIIConverter {
    static let filledRamp = Array(" .'`^\",:;Il!i><~+_-?][}{1)(|\\/tfjrxnuvczXYUJCLQ0OZmwqpdbkhao*#MW&8%B@$")

    static func convert(
        _ image: UIImage,
        columns: Int,
        style: ASCIIRenderStyle = .filled
    ) -> [String] {
        let cols = max(40, columns)
        let normalized = normalizeOrientation(image)
        guard let cgImage = normalized.cgImage else { return [] }

        let aspect = CGFloat(cgImage.height) / CGFloat(max(cgImage.width, 1))
        let rows = max(24, Int((CGFloat(cols) * aspect * 0.52).rounded()))
        let width = cols
        let height = rows

        var pixels = [UInt8](repeating: 0, count: width * height)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return [] }

        context.interpolationQuality = .high
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        switch style {
        case .filled:
            return renderFilled(pixels: pixels, width: width, height: height)
        case .outline:
            return renderOutlineSobel(pixels: pixels, width: width, height: height)
        }
    }

    /// Clean, high-aesthetic layered ribbon / geometric grid wave fallback (zero creepy portrait).
    static func geometricWaveFrame(columns: Int, rows: Int = 56, phase: Double = 0, style: ASCIIRenderStyle = .filled) -> [String] {
        let cols = max(48, columns)
        let totalRows = max(32, rows)
        let glyphs = Array(" .:-=+*#%@")
        var lines: [String] = []
        lines.reserveCapacity(totalRows)

        for row in 0..<totalRows {
            let v = Double(row) / Double(max(totalRows - 1, 1))
            var line = ""
            line.reserveCapacity(cols)

            for col in 0..<cols {
                let u = Double(col) / Double(max(cols - 1, 1))
                // Smooth forward-drifting organic ribbons (no mirroring or sudden phase flips)
                let wave1 = sin(u * 7.6 - phase * 0.95) * 0.062
                    + sin(u * 3.4 - phase * 0.45) * 0.024
                let wave2 = sin(u * 5.8 - phase * 0.72 + 1.7) * 0.056
                    + sin(u * 2.9 - phase * 0.35 + 0.8) * 0.020
                let wave3 = sin(u * 8.4 - phase * 0.56 + 3.4) * 0.048

                let ribbon1 = abs(v - (0.26 + wave1))
                let ribbon2 = abs(v - (0.50 + wave2))
                let ribbon3 = abs(v - (0.74 + wave3))

                let bandWidth = style == .outline ? 0.018 : 0.040
                var energy = 0.0
                for dist in [ribbon1, ribbon2, ribbon3] {
                    if dist < bandWidth {
                        energy = max(energy, 1.0 - dist / bandWidth)
                    }
                }

                if style == .outline {
                    if energy > 0.52 {
                        line.append("~")
                    } else if energy > 0.24 {
                        line.append(":")
                    } else if energy > 0.08 {
                        line.append(".")
                    } else {
                        line.append(" ")
                    }
                } else {
                    if energy > 0.14 {
                        let idx = min(glyphs.count - 1, max(1, Int(energy * Double(glyphs.count - 1))))
                        line.append(glyphs[idx])
                    } else {
                        line.append(" ")
                    }
                }
            }
            lines.append(line)
        }
        return lines
    }

    // MARK: - Filled & Edge-Detected Outline Rendering

    private static func renderFilled(pixels: [UInt8], width: Int, height: Int) -> [String] {
        let minPx = Int(pixels.min() ?? 0)
        let maxPx = Int(pixels.max() ?? 255)
        let span = max(1, maxPx - minPx)

        var lines: [String] = []
        lines.reserveCapacity(height)
        for row in 0..<height {
            var line = ""
            line.reserveCapacity(width)
            let rowOffset = row * width
            for col in 0..<width {
                let raw = Int(pixels[rowOffset + col])
                let normalized = Double(raw - minPx) / Double(span)
                let index = min(filledRamp.count - 1, max(0, Int((normalized * Double(filledRamp.count - 1)).rounded())))
                line.append(filledRamp[index])
            }
            lines.append(line)
        }
        return lines
    }

    private static func renderOutlineSobel(pixels: [UInt8], width: Int, height: Int) -> [String] {
        func px(_ x: Int, _ y: Int) -> Double {
            let cx = min(max(x, 0), width - 1)
            let cy = min(max(y, 0), height - 1)
            return Double(pixels[cy * width + cx]) / 255.0
        }

        var lines: [String] = []
        lines.reserveCapacity(height)

        for y in 0..<height {
            var line = ""
            line.reserveCapacity(width)
            for x in 0..<width {
                let gx = -px(x - 1, y - 1) - 2 * px(x - 1, y) - px(x - 1, y + 1)
                    + px(x + 1, y - 1) + 2 * px(x + 1, y) + px(x + 1, y + 1)
                let gy = -px(x - 1, y - 1) - 2 * px(x, y - 1) - px(x + 1, y - 1)
                    + px(x - 1, y + 1) + 2 * px(x, y + 1) + px(x + 1, y + 1)

                let mag = hypot(gx, gy)
                if mag < 0.22 {
                    line.append(" ")
                } else if mag < 0.36 {
                    line.append(".")
                } else {
                    let angle = atan2(gy, gx) * 180.0 / .pi
                    let absAngle = abs(angle)
                    if absAngle < 22.5 || absAngle >= 157.5 {
                        line.append("|")
                    } else if absAngle >= 67.5 && absAngle < 112.5 {
                        line.append("-")
                    } else if (angle >= 22.5 && angle < 67.5) || (angle <= -112.5 && angle > -157.5) {
                        line.append("/")
                    } else {
                        line.append("\\")
                    }
                }
            }
            lines.append(line)
        }
        return lines
    }

    private static func normalizeOrientation(_ image: UIImage) -> UIImage {
        guard image.imageOrientation != .up else { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }
}
