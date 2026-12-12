import AVFoundation
import SwiftUI
import UIKit

/// AVPlayerLayer를 그대로 등에 업은 UIView.
///
/// `VideoPlayer`(SwiftUI)나 `AVPlayerViewController` 대신 이걸 쓰는 이유는 두 가지다.
/// 하나는 시스템 오버레이(audio enhance가 들어 있는 그 메뉴)를 통째로 없애기 위해서고,
/// 다른 하나는 `AVPlayerViewController`가 컨트롤을 꺼도 자체 탭·팬 인식기를 뷰 계층에
/// 남겨 두어 우리 더블탭·드래그와 경합하기 때문이다. 순수 레이어면 제스처가 전부 우리 것이다.
public final class PlayerSurface: UIView {
    public override class var layerClass: AnyClass { AVPlayerLayer.self }

    public var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    public init(player: AVPlayer) {
        super.init(frame: .zero)
        backgroundColor = .black
        playerLayer.player = player
        playerLayer.videoGravity = .resizeAspect
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("not used") }
}

/// surface를 담아 두는 컨테이너. surface **인스턴스 자체는 앱에 하나뿐**이고
/// 인라인 ↔ 풀화면을 오갈 때 이 호스트들 사이를 옮겨 다닌다.
/// 레이어를 새로 만들면 전환마다 검은 프레임이 한 장 스치는데, 재부모화는 그게 없다.
public final class PlayerSurfaceHost: UIView {
    public func attach(_ surface: PlayerSurface) {
        guard surface.superview !== self else { return }
        surface.frame = bounds
        surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(surface)
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        for view in subviews { view.frame = bounds }
    }
}

public struct PlayerSurfaceView: UIViewRepresentable {
    let surface: PlayerSurface

    /// 값이 바뀌면 SwiftUI가 `updateUIView`를 부른다. 풀화면을 닫고 돌아왔을 때
    /// 인라인 호스트가 surface를 다시 가져오게 만드는 유일한 신호라 반드시 필요하다.
    let token: Int

    public init(surface: PlayerSurface, token: Int) { self.surface = surface; self.token = token }

    public func makeUIView(context: Context) -> PlayerSurfaceHost {
        let host = PlayerSurfaceHost()
        host.backgroundColor = .black
        host.attach(surface)
        return host
    }

    public func updateUIView(_ host: PlayerSurfaceHost, context: Context) {
        host.attach(surface)
    }
}

