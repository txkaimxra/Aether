import SwiftUI

struct ASCIIBackgroundView: View {
    let state: ConnectionState
    let accent: Color
    let downloadSpeedBytesPerSec: Double
    let opacity: Double
    let scene: ASCIIScene
    let style: ASCIIRenderStyle
    let density: ASCIIDensity
    let customFrames: [[String]]

    @State private var clock = SceneClockState()

    var body: some View {
        ZStack {
            Color.black
            if scene != .off {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    Canvas { context, size in
                        let tick = clock.advance(
                            to: timeline.date.timeIntervalSinceReferenceDate,
                            targetSpeed: targetPhaseSpeed,
                            targetWarpSpeed: targetWarpVelocity
                        )
                        switch scene {
                        case .globe:
                            drawGlobe(context: &context, size: size, phase: tick.phase)
                        case .topo:
                            drawTopo(context: &context, size: size, phase: tick.phase)
                        case .warp:
                            drawWarp(
                                context: &context,
                                size: size,
                                distance: tick.warpDistance,
                                velocity: tick.warpVelocity
                            )
                        case .torus:
                            drawTorus(context: &context, size: size, phase: tick.phase)
                        case .wave:
                            drawWave(context: &context, size: size, phase: tick.phase)
                        case .custom:
                            drawCustom(context: &context, size: size, phase: tick.phase)
                        case .off:
                            break
                        }
                    }
                }
            }
            readabilityMask
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private var targetPhaseSpeed: Double {
        let base: Double
        switch state {
        case .connected: base = 0.86
        case .connecting, .disconnecting: base = 0.62
        case .disconnected, .error: base = 0.30
        }
        let trafficBoost = state == .connected ? min(0.42, downloadSpeedBytesPerSec / 16_000_000) : 0
        return base + trafficBoost
    }

    private var targetWarpVelocity: Double {
        switch state {
        case .connected:
            let boost = min(0.65, downloadSpeedBytesPerSec / 14_000_000)
            return 1.05 + boost
        case .connecting, .disconnecting:
            return 0.52
        case .disconnected, .error:
            return 0.12
        }
    }

    private var artColor: Color {
        switch state {
        case .connected: return accent
        case .connecting, .disconnecting: return AetherColor.amber
        case .error: return AetherColor.danger
        case .disconnected: return Color(hex: 0x9CA3AF)
        }
    }

    private var readabilityMask: some View {
        ZStack {
            LinearGradient(
                colors: [Color.black.opacity(0.50), Color.clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 100)
            .frame(maxHeight: .infinity, alignment: .top)

            LinearGradient(
                colors: [Color.clear, Color.black.opacity(0.44)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 220)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .allowsHitTesting(false)
    }

    // MARK: - 1. GLOBE (3D Ray-Traced Cyber-Sphere with Lambertian Shading)

    private func drawGlobe(context: inout GraphicsContext, size: CGSize, phase: Double) {
        let shades = Array(" .,:;-~=+*#%@")
        let cols: Int
        switch density {
        case .low: cols = 56
        case .medium: cols = 68
        case .high: cols = 80
        }

        let cellW = size.width / CGFloat(cols)
        let fontSize = cellW * 1.54
        let cellH = fontSize * 1.12
        let rows = max(24, Int(size.height / cellH) + 1)

        let centerX = Double(size.width) * 0.5
        let centerY = Double(size.height) * 0.43
        let radius = Double(min(size.width * 0.41, size.height * 0.255))
        guard radius > 10 else { return }

        // Axial tilt (~23.4° combined X/Z tilt so latitude rings curve in 3D) + Y-axis spin
        let tiltZ = -0.24
        let tiltX = -0.34
        let rotY = -phase * 0.56

        let cosZ = cos(tiltZ), sinZ = sin(tiltZ)
        let cosX = cos(tiltX), sinX = sin(tiltX)
        let cosY = cos(rotY), sinY = sin(rotY)

        // Normalized directional key light (top-left-front)
        let lxDir = -0.50
        let lyDir = -0.44
        let lzDir = 0.746

        func sphereCoords(nx: Double, ny: Double, nz: Double) -> (lat: Double, lon: Double) {
            let x1 = nx * cosZ - ny * sinZ
            let y1 = nx * sinZ + ny * cosZ
            let z1 = nz

            let x2 = x1
            let y2 = y1 * cosX - z1 * sinX
            let z2 = y1 * sinX + z1 * cosX

            let sx = x2 * cosY + z2 * sinY
            let sy = max(-1.0, min(1.0, y2))
            let sz = -x2 * sinY + z2 * cosY

            return (asin(sy), atan2(sx, sz))
        }

        for row in 0..<rows {
            let py = (Double(row) + 0.5) * Double(cellH) - centerY
            let ny = py / radius
            if abs(ny) >= 1.0 { continue }

            var line = ""
            line.reserveCapacity(cols)
            var rowHasInk = false

            for col in 0..<cols {
                let px = (Double(col) + 0.5) * Double(cellW) - centerX
                let nx = px / radius
                let r2 = nx * nx + ny * ny

                guard r2 < 1.0 else {
                    line.append(" ")
                    continue
                }

                let nz = sqrt(1.0 - r2)
                let (lat, lon) = sphereCoords(nx: nx, ny: ny, nz: nz)
                let cosLat = max(0.14, cos(lat))

                // 12 meridians (30° intervals) & parallels + equator
                let isMeridian = abs(sin(lon * 6.0)) * cosLat < 0.088
                let isParallel = abs(sin(lat * 6.0)) < 0.084
                let isEquator = abs(lat) < 0.036

                // Lambertian directional lighting + soft limb falloff + subtle rim highlight
                let ndotl = max(0.0, nx * lxDir + ny * lyDir + nz * lzDir)
                let limb = pow(nz, 0.48)
                let rim = pow(1.0 - nz, 2.6) * (0.18 + 0.34 * ndotl)

                var lum = 0.0
                if style == .outline {
                    if isEquator {
                        lum = 0.86 * (0.32 + 0.68 * ndotl)
                    } else if isMeridian || isParallel {
                        lum = 0.66 * (0.30 + 0.70 * ndotl)
                    } else if nz < 0.23 {
                        lum = 0.40 + 0.34 * ndotl
                    } else {
                        // Z-buffered faint back-hemisphere wireframe
                        let (bLat, bLon) = sphereCoords(nx: nx, ny: ny, nz: -nz)
                        let bMeridian = abs(sin(bLon * 6.0)) * max(0.14, cos(bLat)) < 0.075
                        let bParallel = abs(sin(bLat * 6.0)) < 0.072
                        if bMeridian || bParallel {
                            lum = 0.17
                        }
                    }
                } else {
                    // Filled mode: shaded 3D sphere + procedural surface stippling + bright grid lines
                    lum = (0.08 + 0.50 * pow(ndotl, 1.15)) * limb + rim * 0.42

                    let harmonic = sin(lat * 3.2 + 0.35) * cos(lon * 2.0 - 0.6)
                        + 0.55 * cos(lat * 4.5 + lon * 3.0)
                        + 0.28 * sin(lat * 7.0 - lon * 5.0)
                    if harmonic > 0.30, (row + col) % 2 == 0 {
                        lum += 0.18 * (0.28 + 0.72 * ndotl) * limb
                    }

                    if isEquator {
                        lum += 0.42 * (0.32 + 0.68 * ndotl)
                    } else if isMeridian || isParallel {
                        lum += 0.28 * (0.28 + 0.72 * ndotl)
                    }
                }

                let clamped = min(1.0, max(0.0, lum))
                let idx = min(shades.count - 1, Int((clamped * Double(shades.count - 1)).rounded()))
                let ch = shades[idx]
                if ch != " " { rowHasInk = true }
                line.append(ch)
            }

            if rowHasInk {
                drawLine(
                    line,
                    y: CGFloat(row) * cellH + cellH / 2,
                    size: size,
                    fontSize: fontSize,
                    opacity: opacity * 0.94,
                    context: &context
                )
            }
        }
    }

    // MARK: - 2. TOPO (Gradient-Normalized Topographic Contour Isolines)

    private func drawTopo(context: inout GraphicsContext, size: CGSize, phase: Double) {
        let contourGlyphs = Array(" .:-=+*")
        let cols: Int
        switch density {
        case .low: cols = 68
        case .medium: cols = 86
        case .high: cols = 102
        }

        let cellW = size.width / CGFloat(cols)
        let fontSize = cellW * 1.52
        let cellH = fontSize * 1.16
        let rows = max(24, Int(size.height / cellH) + 1)

        let stride = cols + 1
        var heights = [Double](repeating: 0, count: stride * (rows + 1))

        let pixelAspect = Double(size.height) / Double(max(size.width, 1))
        let scale = 3.1
        let t = phase * 0.42

        for r in 0...rows {
            let ny = (Double(r) / Double(max(rows, 1)) - 0.5) * scale * pixelAspect
            for c in 0...cols {
                let nx = (Double(c) / Double(max(cols, 1)) - 0.5) * scale
                heights[r * stride + c] = topoElevation(x: nx, y: ny, t: t)
            }
        }

        let levels = 8.5

        for row in 0..<rows {
            var line = ""
            line.reserveCapacity(cols)
            var rowHasInk = false
            let rowBase = row * stride
            let nextRowBase = (row + 1) * stride

            for col in 0..<cols {
                let h0 = heights[rowBase + col]
                let gx = heights[rowBase + col + 1] - h0
                let gy = heights[nextRowBase + col] - h0
                let grad = max(0.0045, hypot(gx, gy))

                let scaled = h0 * levels
                let band = Int(floor(scaled))
                let frac = scaled - floor(scaled)
                let distInCells = min(frac, 1.0 - frac) / (grad * levels)

                let isMajor = (band % 3 == 0)
                let threshold = isMajor ? 0.74 : 0.54

                if distInCells < threshold {
                    let sharp = 1.0 - (distInCells / threshold)
                    let boost = isMajor ? 0.24 : 0.0
                    let energy = min(1.0, sharp * 0.84 + boost)
                    let idx = min(contourGlyphs.count - 1, max(1, Int((energy * Double(contourGlyphs.count - 1)).rounded())))
                    line.append(contourGlyphs[idx])
                    rowHasInk = true
                } else if style == .filled, h0 > 0.64, row % 3 == 0, col % 4 == 0 {
                    line.append(".")
                    rowHasInk = true
                } else {
                    line.append(" ")
                }
            }

            if rowHasInk {
                let v = Double(row) / Double(max(rows - 1, 1))
                let edgeFade = 0.68 + 0.32 * sin(v * .pi)
                drawLine(
                    line,
                    y: CGFloat(row) * cellH + cellH / 2,
                    size: size,
                    fontSize: fontSize,
                    opacity: opacity * 0.90 * edgeFade,
                    context: &context
                )
            }
        }
    }

    private func topoElevation(x: Double, y: Double, t: Double) -> Double {
        // 3-octave smooth value noise with rotated second octave to eliminate grid axis bias
        let rx = x * 0.80 - y * 0.60
        let ry = x * 0.60 + y * 0.80

        let oct1 = smoothValueNoise(x: x * 0.88 + t * 0.12, y: y * 0.88 - t * 0.09)
        let oct2 = smoothValueNoise(x: rx * 1.82 - t * 0.16, y: ry * 1.82 + t * 0.11)
        let oct3 = smoothValueNoise(x: x * 3.20 + t * 0.20, y: y * 3.20 + t * 0.14)
        let swell = 0.5 + 0.5 * sin(x * 1.05 - y * 0.80 + t * 0.36)

        return oct1 * 0.52 + oct2 * 0.28 + oct3 * 0.12 + swell * 0.08
    }

    private func smoothValueNoise(x: Double, y: Double) -> Double {
        let xi = Int(floor(x))
        let yi = Int(floor(y))
        let xf = x - floor(x)
        let yf = y - floor(y)

        // Quintic Hermite interpolation (C2 continuous — zero harsh facet creases)
        let u = xf * xf * xf * (xf * (xf * 6.0 - 15.0) + 10.0)
        let v = yf * yf * yf * (yf * (yf * 6.0 - 15.0) + 10.0)

        let v00 = latticeHash(xi, yi)
        let v10 = latticeHash(xi + 1, yi)
        let v01 = latticeHash(xi, yi + 1)
        let v11 = latticeHash(xi + 1, yi + 1)

        let x0 = v00 + u * (v10 - v00)
        let x1 = v01 + u * (v11 - v01)
        return x0 + v * (x1 - x0)
    }

    private func latticeHash(_ x: Int, _ y: Int) -> Double {
        var h = UInt64(bitPattern: Int64(x &* 374_761_393 &+ y &* 668_265_263))
        h = (h ^ (h >> 13)) &* 1_274_126_177
        h = h ^ (h >> 16)
        return Double(h & 0xFFFF) / 65535.0
    }

    // MARK: - 3. WARP (3D Perspective Tunnel / Packet Stream)

    private func drawWarp(
        context: inout GraphicsContext,
        size: CGSize,
        distance: Double,
        velocity: Double
    ) {
        let cols: Int
        let particleCount: Int
        switch density {
        case .low:
            cols = 68
            particleCount = 115
        case .medium:
            cols = 84
            particleCount = 155
        case .high:
            cols = 100
            particleCount = 195
        }

        let cellW = size.width / CGFloat(cols)
        let fontSize = cellW * 1.52
        let cellH = fontSize * 1.14
        let rows = max(24, Int(size.height / cellH) + 1)
        let totalCells = cols * rows

        var grid = [Character](repeating: " ", count: totalCells)
        var zbuf = [Double](repeating: .infinity, count: totalCells)

        let centerX = Double(size.width) * 0.5
        let centerY = Double(size.height) * 0.46
        let focal = Double(min(size.width, size.height)) * 0.52
        let invCellW = 1.0 / Double(cellW)
        let invCellH = 1.0 / Double(cellH)

        let trailSteps = velocity > 0.75 ? 3 : (velocity > 0.28 ? 2 : 0)
        let trailSpan = min(0.22, max(0.0, (velocity - 0.22) * 0.13))

        for i in 0..<particleCount {
            let fi = Double(i)
            let goldenAngle = fi * 2.399963229728653
            let radialFract = positiveFract(fi * 0.61803398875 + 0.13)
            let radius = 0.16 + 0.80 * radialFract

            let theta = goldenAngle + distance * 0.06
            let cosT = cos(theta)
            let sinT = sin(theta)
            let px = cosT * radius
            let py = sinT * radius

            let zProgress = positiveFract(fi / Double(particleCount) + distance * 0.36)
            let z = 0.06 + (1.0 - zProgress) * 1.06

            // Project particle head
            let sx = centerX + (px / z) * focal
            let sy = centerY + (py / z) * focal
            let col = Int(sx * invCellW)
            let row = Int(sy * invCellH)

            if col >= 0, col < cols, row >= 0, row < rows {
                let idx = row * cols + col
                if z < zbuf[idx] {
                    zbuf[idx] = z
                    if style == .outline {
                        grid[idx] = z < 0.24 ? "+" : (z < 0.55 ? ":" : ".")
                    } else {
                        if z < 0.17 {
                            grid[idx] = "#"
                        } else if z < 0.30 {
                            grid[idx] = "*"
                        } else if z < 0.48 {
                            grid[idx] = "+"
                        } else if z < 0.72 {
                            grid[idx] = ":"
                        } else {
                            grid[idx] = "."
                        }
                    }
                }
            }

            // Radial streak trails at cruising/active velocity
            if trailSteps > 0, trailSpan > 0.005 {
                let dirChar: Character
                let absC = abs(cosT)
                let absS = abs(sinT)
                if absC > 0.85 {
                    dirChar = "-"
                } else if absS > 0.85 {
                    dirChar = "|"
                } else if cosT * sinT > 0 {
                    dirChar = "\\"
                } else {
                    dirChar = "/"
                }

                for step in 1...trailSteps {
                    let zTrail = z + Double(step) * (trailSpan / Double(trailSteps))
                    let tx = centerX + (px / zTrail) * focal
                    let ty = centerY + (py / zTrail) * focal
                    let tCol = Int(tx * invCellW)
                    let tRow = Int(ty * invCellH)

                    if tCol >= 0, tCol < cols, tRow >= 0, tRow < rows {
                        let tIdx = tRow * cols + tCol
                        if zTrail < zbuf[tIdx] {
                            zbuf[tIdx] = zTrail
                            if step == 1 && z < 0.46 {
                                grid[tIdx] = dirChar
                            } else if step == 1 {
                                grid[tIdx] = ":"
                            } else {
                                grid[tIdx] = "."
                            }
                        }
                    }
                }
            }
        }

        for row in 0..<rows {
            let slice = grid[(row * cols)..<((row + 1) * cols)]
            guard slice.contains(where: { $0 != " " }) else { continue }
            let line = String(slice)
            drawLine(
                line,
                y: CGFloat(row) * cellH + cellH / 2,
                size: size,
                fontSize: fontSize,
                opacity: opacity * 0.92,
                context: &context
            )
        }
    }

    // MARK: - 4. TORUS & WAVE (Existing Smooth Scenes)

    private func drawWave(context: inout GraphicsContext, size: CGSize, phase: Double) {
        let glyphs = Array(" .:-~=+*#")
        let columns = density.columns
        let cellW = size.width / CGFloat(columns)
        let cellH = cellW * 1.38
        let rows = Int(size.height / cellH) + 1

        let ribbons: [(base: Double, amp: Double, freq: Double, drift: Double, offset: Double)] = [
            (0.24, 0.048, 7.2, 0.95, 0.0),
            (0.46, 0.062, 5.4, 0.72, 1.9),
            (0.68, 0.044, 8.1, 0.54, 3.7)
        ]

        for row in 0..<rows {
            var line = ""
            line.reserveCapacity(columns)
            var rowHasInk = false
            let v = Double(row) / Double(max(rows - 1, 1))
            for col in 0..<columns {
                let u = Double(col) / Double(max(columns - 1, 1))
                var best = 0.0
                for ribbon in ribbons {
                    let p = phase * ribbon.drift + ribbon.offset
                    let crest = ribbon.base
                        + sin(u * ribbon.freq - p) * ribbon.amp
                        + sin(u * ribbon.freq * 0.48 - p * 0.62) * ribbon.amp * 0.32
                    let dist = abs(v - crest)
                    if dist < 0.032 {
                        best = max(best, 1 - dist / 0.032)
                    }
                }
                if best > 0.16 {
                    let index = min(glyphs.count - 1, max(1, Int(best * Double(glyphs.count - 1))))
                    line.append(glyphs[index])
                    rowHasInk = true
                } else {
                    line.append(" ")
                }
            }
            if rowHasInk {
                drawLine(
                    line,
                    y: CGFloat(row) * cellH + cellH / 2,
                    size: size,
                    fontSize: cellW * 1.52,
                    opacity: opacity * 0.9,
                    context: &context
                )
            }
        }
    }

    private func drawTorus(context: inout GraphicsContext, size: CGSize, phase: Double) {
        let shades = Array(".,-~:;=!*#$@")
        let width = density == .low ? 48 : 60
        let height = density == .low ? 24 : 30
        var buffer = Array(repeating: Character(" "), count: width * height)
        var zbuffer = Array(repeating: 0.0, count: width * height)

        let A = phase * 0.75
        let B = phase * 0.38
        let cosA = cos(A), sinA = sin(A)
        let cosB = cos(B), sinB = sin(B)

        var theta = 0.0
        while theta < .pi * 2 {
            var phi = 0.0
            while phi < .pi * 2 {
                let cosTheta = cos(theta), sinTheta = sin(theta)
                let cosPhi = cos(phi), sinPhi = sin(phi)
                let circleX = 2 + cosTheta
                let circleY = sinTheta
                let x = circleX * (cosB * cosPhi + sinA * sinB * sinPhi) - circleY * cosA * sinB
                let y = circleX * (sinB * cosPhi - sinA * cosB * sinPhi) + circleY * cosA * cosB
                let z = 5 + cosA * circleX * sinPhi + circleY * sinA
                let ooz = 1 / z
                let xp = Int(Double(width) / 2 + 26 * ooz * x)
                let yp = Int(Double(height) / 2 + 13 * ooz * y)
                let luminance = cosPhi * cosTheta * sinB - cosA * cosTheta * sinPhi - sinA * sinTheta + cosB * (cosA * sinTheta - cosTheta * sinA * sinPhi)
                if xp >= 0, xp < width, yp >= 0, yp < height {
                    let index = xp + width * yp
                    if ooz > zbuffer[index] {
                        zbuffer[index] = ooz
                        let shadeIndex = max(0, min(shades.count - 1, Int(luminance * 8)))
                        buffer[index] = luminance > 0 ? shades[shadeIndex] : "."
                    }
                }
                phi += 0.07
            }
            theta += 0.045
        }

        let fontSize = min(11, size.width / CGFloat(width) * 1.45)
        let lineHeight = fontSize * 1.15
        let startY: CGFloat = 78
        for row in 0..<height {
            let line = String(buffer[(row * width)..<((row + 1) * width)])
            drawLine(line, y: startY + CGFloat(row) * lineHeight, size: size, fontSize: fontSize, opacity: opacity * 0.95, context: &context)
        }
    }

    // MARK: - 5. CUSTOM (User Imported Photo / Frames, Clean Fallback to Globe)

    private func drawCustom(context: inout GraphicsContext, size: CGSize, phase: Double) {
        guard !customFrames.isEmpty else {
            drawGlobe(context: &context, size: size, phase: phase)
            return
        }

        let frameRate = state == .connected ? 5.0 : 2.0
        let frameIndex = max(0, Int(floor(phase * frameRate))) % customFrames.count
        let frame = customFrames[frameIndex]
        guard !frame.isEmpty else {
            drawGlobe(context: &context, size: size, phase: phase)
            return
        }

        let columns = max(frame.map(\.count).max() ?? density.columns, 1)
        let rows = frame.count
        let widthBasedFont = size.width / (CGFloat(columns) * 0.61)
        let heightBasedFont = (size.height * 0.86) / (CGFloat(rows) * 1.08)
        let fontSize = max(3.5, min(widthBasedFont, heightBasedFont))
        let lineHeight = fontSize * 1.08
        let totalHeight = CGFloat(rows) * lineHeight
        let startY = max(24, (size.height - totalHeight) / 2)
        let shimmer = state == .connected ? 0.12 : 0.04

        for (row, raw) in frame.enumerated() {
            let wave = 1 + shimmer * sin(phase * 1.2 + Double(row) * 0.14)
            drawLine(
                raw,
                y: startY + CGFloat(row) * lineHeight + lineHeight / 2,
                size: size,
                fontSize: fontSize,
                opacity: min(0.95, opacity * wave),
                context: &context
            )
        }
    }

    // MARK: - Helpers

    private func positiveFract(_ value: Double) -> Double {
        let f = value - floor(value)
        return f < 0 ? f + 1.0 : f
    }

    private func drawLine(
        _ line: String,
        y: CGFloat,
        size: CGSize,
        fontSize: CGFloat,
        opacity: Double,
        context: inout GraphicsContext
    ) {
        let text = Text(line)
            .font(.system(size: fontSize, weight: .regular, design: .monospaced))
            .tracking(0)
            .foregroundStyle(artColor.opacity(min(0.95, opacity)))
        context.draw(context.resolve(text), at: CGPoint(x: size.width / 2, y: y), anchor: .center)
    }
}

/// Integrates frame time deltas with exponential velocity smoothing so state transitions
/// and live traffic speed changes accelerate/decelerate fluidly without phase jumps.
private final class SceneClockState {
    private var lastTimestamp: TimeInterval?
    private var smoothedSpeed: Double = 0.30
    private var smoothedWarpVelocity: Double = 0.12
    private var accumulatedPhase: Double = 0
    private var accumulatedWarpDistance: Double = 0

    func advance(
        to timestamp: TimeInterval,
        targetSpeed: Double,
        targetWarpSpeed: Double
    ) -> (phase: Double, warpDistance: Double, warpVelocity: Double) {
        if let last = lastTimestamp {
            let dt = min(0.1, max(0, timestamp - last))
            let alpha = 1.0 - exp(-dt * 3.0)
            let warpAlpha = 1.0 - exp(-dt * 2.6)

            smoothedSpeed += (targetSpeed - smoothedSpeed) * alpha
            smoothedWarpVelocity += (targetWarpSpeed - smoothedWarpVelocity) * warpAlpha

            accumulatedPhase += dt * smoothedSpeed
            accumulatedWarpDistance += dt * smoothedWarpVelocity
        } else {
            smoothedSpeed = targetSpeed
            smoothedWarpVelocity = targetWarpSpeed
        }
        lastTimestamp = timestamp
        return (accumulatedPhase, accumulatedWarpDistance, smoothedWarpVelocity)
    }
}
