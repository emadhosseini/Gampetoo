import AVFoundation
import SwiftUI

/// Native counterpart of `ChromaKeyVideo.tsx`: loops `GampetooIntro.mp4` (an H.264 transcode of
/// `public/Gampetoo.webm`; AVFoundation can't play VP9/webm) and keys out near-black per frame with the web's
/// luma ramp (8...64). Shows nothing until the first frame; falls back to the PNG poster if the clip is missing.
public struct GampetooIntroMascot: View {
    @State private var player = LumaKeyPlayer()
    @Environment(\.scenePhase) private var scenePhase

    public init() {}

    public var body: some View {
        Group {
            if player.broken {
                BundleAssetImage("Gampetoo", ext: "png").scaledToFit()
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                    ZStack {
                        if let frame = player.frame(at: context.date) {
                            Image(decorative: frame, scale: 1).resizable().scaledToFit()
                        } else {
                            Color.clear
                        }
                    }
                }
            }
        }
        .onAppear { player.start() }
        .onDisappear { player.stop() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { player.start() } else { player.stop() }
        }
        .accessibilityHidden(true)
    }
}

@MainActor
@Observable
private final class LumaKeyPlayer {
    private(set) var broken = false
    @ObservationIgnored private var player: AVQueuePlayer?
    @ObservationIgnored private var looper: AVPlayerLooper?
    @ObservationIgnored private var outputs: [ObjectIdentifier: AVPlayerItemVideoOutput] = [:]
    @ObservationIgnored private var last: CGImage?

    func start() {
        if let player { player.play(); return }
        guard let url = Bundle.main.url(forResource: "GampetooIntro", withExtension: "mp4", subdirectory: "Images")
                ?? Bundle.main.url(forResource: "GampetooIntro", withExtension: "mp4") else {
            broken = true
            return
        }
        let queue = AVQueuePlayer()
        queue.isMuted = true
        queue.preventsDisplaySleepDuringVideoPlayback = false
        looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: url))
        player = queue
        queue.play()
    }

    func stop() { player?.pause() }

    func frame(at _: Date) -> CGImage? {
        guard let item = player?.currentItem else { return last }
        let key = ObjectIdentifier(item)
        let output: AVPlayerItemVideoOutput
        if let existing = outputs[key] {
            output = existing
        } else {
            output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            ])
            item.add(output)
            outputs[key] = output
        }
        let time = item.currentTime()
        guard output.hasNewPixelBuffer(forItemTime: time),
              let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil),
              let image = Self.keyed(buffer) else { return last }
        last = image
        return image
    }

    private static func keyed(_ buffer: CVPixelBuffer) -> CGImage? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        var data = Data(bytes: base, count: stride * height)
        data.withUnsafeMutableBytes { raw in
            let p = raw.bindMemory(to: UInt8.self)
            for y in 0..<height {
                var i = y * stride
                for _ in 0..<width {
                    let luma = Int(max(p[i], p[i + 1], p[i + 2]))
                    if luma <= 8 {
                        p[i] = 0; p[i + 1] = 0; p[i + 2] = 0; p[i + 3] = 0
                    } else if luma < 64 {
                        let a = (luma - 8) * 255 / 56
                        p[i] = UInt8(Int(p[i]) * a / 255)
                        p[i + 1] = UInt8(Int(p[i + 1]) * a / 255)
                        p[i + 2] = UInt8(Int(p[i + 2]) * a / 255)
                        p[i + 3] = UInt8(a)
                    } else {
                        p[i + 3] = 255
                    }
                    i += 4
                }
            }
        }
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: stride,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }
}
