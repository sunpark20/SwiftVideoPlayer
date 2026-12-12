import AVFoundation
import SwiftUI

/// The caller owns the player and its playback lifetime.
@MainActor
public struct VideoPlayerView: View {
    private let player: AVPlayer
    @State private var fullscreen = false
    @State private var speed: Float = 1

    public init(player: AVPlayer) { self.player = player }

    public var body: some View {
        content(false)
            .fullScreenCover(isPresented: $fullscreen) { content(true) }
    }

    private func content(_ expanded: Bool) -> some View {
        VideoCanvas(player: player)
            .overlay(alignment: .bottom) {
                HStack(spacing: 24) {
                    Button { skip(-10) } label: { Image(systemName: "gobackward.10") }
                    Button {
                        if player.timeControlStatus == .paused { player.playImmediately(atRate: speed) }
                        else { player.pause() }
                    } label: { Image(systemName: "playpause.fill") }
                    Button { skip(10) } label: { Image(systemName: "goforward.10") }
                    Menu("\(speed.formatted())×") {
                        ForEach([Float(0.5), 1, 1.25, 1.5, 2], id: \.self) { rate in
                            Button("\(rate.formatted())×") {
                                speed = rate
                                player.defaultRate = rate
                                if player.rate != 0 { player.rate = rate }
                            }
                        }
                    }
                    Button { fullscreen = !expanded } label: {
                        Image(systemName: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    }
                }.padding().background(.thinMaterial, in: Capsule()).padding(.bottom)
            }
    }

    private func skip(_ delta: Double) {
        let target = PlayerGestureMath.relativeSeek(from: player.currentTime().seconds, by: delta,
                                                    duration: player.currentItem?.duration.seconds ?? 0).target
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
    }
}

@MainActor
private struct VideoCanvas: View {
    let player: AVPlayer
    @State private var base: Double?
    @State private var horizontal = false
    @State private var surface: PlayerSurface?

    var body: some View {
        GeometryReader { geo in
            if let surface {
                PlayerSurfaceView(surface: surface, token: 0)
                    .gesture(DragGesture(minimumDistance: 12).onChanged { drag in
                        let left = drag.startLocation.x < geo.size.width / 2
                        if base == nil {
                            horizontal = abs(drag.translation.width) > abs(drag.translation.height)
                            base = horizontal ? player.currentTime().seconds :
                                (left ? ScreenBrightness.value : SystemVolume.shared.value)
                        }
                        guard let base else { return }
                        if horizontal {
                            let target = PlayerGestureMath.seekTarget(base: base, translation: drag.translation.width,
                                width: geo.size.width, duration: player.currentItem?.duration.seconds ?? 0)
                            player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
                        } else {
                            let value = base - Double(drag.translation.height / max(1, geo.size.height))
                            if left { ScreenBrightness.value = value }
                            else { SystemVolume.shared.install(in: surface.window); SystemVolume.shared.set(value) }
                        }
                    }.onEnded { _ in base = nil })
            }
        }.background(.black)
            .onAppear { surface = PlayerSurface(player: player) }
            .onChange(of: player) { _, next in surface?.playerLayer.player = next }
    }
}
