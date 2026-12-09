import SwiftUI
import UIKit
import CoreImage

/// Tactile interactive Waveform Progress Bar matching WaveformProgressBar.kt.
public struct WaveformProgressBar: View {
    let currentMs: Int64
    let durationMs: Int64
    let isPlaying: Bool
    let accentColor: Color
    let onSeek: (Int64) -> Void

    @State private var isDragging = false
    @State private var dragProgress: Double = 0
    @State private var accumulatedPhase: Double = 0
    @State private var lastTickDate: Date? = nil

    public init(
        currentMs: Int64,
        durationMs: Int64,
        isPlaying: Bool,
        accentColor: Color = SieloColors.sand,
        onSeek: @escaping (Int64) -> Void
    ) {
        self.currentMs = currentMs
        self.durationMs = durationMs
        self.isPlaying = isPlaying
        self.accentColor = accentColor
        self.onSeek = onSeek
    }

    public var body: some View {
        let baseProgress = durationMs > 0 ? min(1.0, max(0.0, Double(currentMs) / Double(durationMs))) : 0.0
        let activeProgress = isDragging ? dragProgress : baseProgress

        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isPlaying)) { timeline in
            let currentPhase: Double = {
                guard isPlaying else { return accumulatedPhase }
                let now = timeline.date
                if let prev = lastTickDate {
                    let dt = min(0.1, now.timeIntervalSince(prev))
                    return accumulatedPhase + dt
                }
                return accumulatedPhase
            }()

            GeometryReader { geo in
                let slotWidth: CGFloat = 5.2 // 2.8pt bar + 2.4pt spacing (matching Android)
                let count = min(75, max(46, Int(geo.size.width / slotWidth)))
                let barWidth = (geo.size.width / CGFloat(count)) * 0.54
                let spacing = (geo.size.width / CGFloat(count)) * 0.46
                let waveCycles = 3.5
                let spatialFreq = (waveCycles * 2.0 * .pi) / Double(max(1, count - 1))
                let waveSpeed = 1.8
                let minBarHeight: CGFloat = 12
                let maxBarHeight = max(20, geo.size.height - 8)
                let amplitude = (maxBarHeight - minBarHeight) / 2.0
                let midHeight = minBarHeight + amplitude

                HStack(spacing: spacing) {
                    ForEach(0..<count, id: \.self) { index in
                        let fraction = Double(index) / Double(max(1, count - 1))
                        let isActive = fraction <= activeProgress
                        let wavePhase = (Double(index) * spatialFreq) - (currentPhase * waveSpeed)
                        let heightFactor = CGFloat(sin(wavePhase))
                        let barHeight = min(maxBarHeight, max(minBarHeight, midHeight + amplitude * heightFactor))
                        Capsule()
                            .fill(isActive ? accentColor : SieloColors.slateBlue.opacity(0.35))
                            .frame(width: barWidth, height: barHeight)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            isDragging = true
                            dragProgress = min(1.0, max(0.0, value.location.x / max(1, geo.size.width)))
                        }
                        .onEnded { value in
                            let finalProgress = min(1.0, max(0.0, value.location.x / max(1, geo.size.width)))
                            isDragging = false
                            if durationMs > 0 {
                                onSeek(Int64(finalProgress * Double(durationMs)))
                            }
                        }
                )
            }
            .onChange(of: timeline.date) { newDate in
                guard isPlaying else {
                    lastTickDate = nil
                    return
                }
                if let prev = lastTickDate {
                    accumulatedPhase += min(0.1, newDate.timeIntervalSince(prev))
                }
                lastTickDate = newDate
            }
            .onChange(of: isPlaying) { playing in
                lastTickDate = playing ? Date() : nil
            }
        }
        .frame(height: 58)
    }
}

/// Extracts a rich ambient glow color from an artwork URL using CoreImage CIAreaAverage.
@MainActor
public final class ArtworkGlowLoader: ObservableObject {
    @Published public private(set) var glowColor: Color = SieloColors.sand
    private var lastURL: String?

    public init() {}

    public func update(urlString: String?) {
        guard let urlString, urlString != lastURL, let url = URL(string: urlString) else {
            if urlString == nil { glowColor = SieloColors.sand }
            return
        }
        lastURL = urlString
        Task.detached(priority: .utility) {
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let uiImage = UIImage(data: data),
                  let ciImage = CIImage(image: uiImage) else { return }

            let extent = ciImage.extent
            let filter = CIFilter(name: "CIAreaAverage", parameters: [
                kCIInputImageKey: ciImage,
                kCIInputExtentKey: CIVector(cgRect: extent)
            ])
            guard let output = filter?.outputImage else { return }
            var bitmap = [UInt8](repeating: 0, count: 4)
            let context = CIContext(options: [.workingColorSpace: kCFNull as Any])
            context.render(output, toBitmap: &bitmap, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)

            let color = Color(
                .sRGB,
                red: Double(bitmap[0]) / 255.0,
                green: Double(bitmap[1]) / 255.0,
                blue: Double(bitmap[2]) / 255.0,
                opacity: 1.0
            )
            await MainActor.run { [weak self] in
                self?.glowColor = color
            }
        }
    }
}
