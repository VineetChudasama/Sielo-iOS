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

    private let barCount = 64

    private func amplitude(at index: Int) -> CGFloat {
        let t = Double(index) / Double(max(1, barCount - 1))
        let wave1 = abs(sin(t * .pi * 3.5 + 0.6))
        let wave2 = abs(cos(t * .pi * 7.0)) * 0.35
        return min(1.0, max(0.20, CGFloat(0.22 + wave1 * 0.65 + wave2 * 0.25)))
    }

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

        GeometryReader { geo in
            HStack(spacing: 2.5) {
                ForEach(0..<barCount, id: \.self) { index in
                    let threshold = Double(index) / Double(barCount)
                    let isActive = threshold <= activeProgress
                    let heightFactor = amplitude(at: index)
                    Capsule()
                        .fill(isActive ? accentColor : SieloColors.slateBlue.opacity(0.42))
                        .frame(width: 2.5, height: max(6, geo.size.height * heightFactor))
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
        .frame(height: 36)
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
