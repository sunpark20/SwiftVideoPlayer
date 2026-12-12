import AVFoundation
import Combine
import MediaPlayer
import SwiftUI
import UIKit

// MARK: - 시스템 값 조작

@MainActor
public enum ScreenBrightness {
    public static var value: Double {
        get { Double(activeScreen?.brightness ?? 0.5) }
        set { activeScreen?.brightness = CGFloat(clamp01(newValue)) }
    }

    private static var activeScreen: UIScreen? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?
            .screen
    }
}

/// 음량은 읽기(`AVAudioSession.outputVolume`)만 공개돼 있고 쓰기 API가 없다.
/// 유일한 방법이 `MPVolumeView` 안의 `UISlider`를 직접 건드리는 것이고,
/// 이 뷰가 계층에 붙어 있으면 **시스템 음량 HUD도 함께 억제된다** — 우리 HUD와 겹치지 않으려면
/// 그 부수효과가 오히려 필요하다. `isHidden = true`로 두면 둘 다 동작하지 않으므로
/// 화면 밖 좌표로 밀어내는 방식을 쓴다. 시뮬레이터에는 슬라이더가 없어 실기기에서만 확인된다.
@MainActor
public final class SystemVolume {
    public static let shared = SystemVolume()

    private let host = MPVolumeView(frame: CGRect(x: -500, y: -500, width: 1, height: 1))
    private var slider: UISlider?

    private init() {}

    public var value: Double { Double(AVAudioSession.sharedInstance().outputVolume) }

    // 초기 구독은 HUD를 띄우지 않고, 버튼·제어 센터·제스처로 실제 바뀐 값만 전달한다.
    public lazy var changes: AnyPublisher<Double, Never> = AVAudioSession.sharedInstance()
        .publisher(for: \.outputVolume, options: [.new])
        .map(Double.init)
        .receive(on: RunLoop.main)
        .eraseToAnyPublisher()

    public func install(in window: UIWindow?) {
        guard let window, host.superview == nil else { return }
        host.alpha = 0.001
        window.addSubview(host)
    }

    public func set(_ newValue: Double) {
        // 슬라이더는 addSubview 직후엔 아직 없을 수 있어 쓸 때마다 한 번 더 찾는다.
        if slider == nil {
            slider = host.subviews.compactMap { $0 as? UISlider }.first
        }
        guard let slider else { return }
        slider.value = Float(clamp01(newValue))
        slider.sendActions(for: .valueChanged)
    }
}

private func clamp01(_ value: Double) -> Double { max(0, min(1, value)) }

// MARK: - 순수 제스처 계산

public struct RelativeSeekResult: Equatable {
    public let appliedDelta: Double
    public let target: Double
    public init(appliedDelta: Double, target: Double) { self.appliedDelta = appliedDelta; self.target = target }
}

public enum RateHapticStrength: Equatable {
    case light
    case medium
    case strong
}

/// UIKit 상태나 플레이어에 의존하지 않는 탐색 계산. 같은 입력은 항상 같은 결과를 돌려준다.
public enum PlayerGestureMath {
    /// 기준 이동거리를 다 끌었을 때 도달하는 최대 탐색량.
    public static let maxSeekSeconds: Double = 3_600
    /// 그 중 이동거리에 정비례하는 몫. 나머지는 3제곱 항이 담당한다.
    /// 이 선형 바닥이 없으면 시작 구간이 거의 무반응이 된다.
    public static let linearSeekSeconds: Double = 60
    /// 최대치에 도달하는 손가락 이동거리(pt). 화면 폭 비율이 아니라 **고정 거리**를 쓰는 이유는
    /// 가로 풀화면(932pt)과 세로 인라인(393pt)에서 pt당 감도가 같아야 하기 때문이다.
    /// 화면이 이보다 좁으면 그 폭까지로 줄인다.
    public static let fullScaleTravel: CGFloat = 380
    public static let doubleTapSeekSeconds: Double = 10
    public static let minimumDistance: CGFloat = 12

    /// 배속 범위. `PlaybackCoordinator`와 Apple 오디오 엔진이 같은 값을 쓴다.
    /// 느린 쪽도 빠른 쪽과 대칭으로 −10x(0.1배)까지다. TimePitch 자체는 1/32까지 받는다.
    public static let minimumRate: Double = 1.0 / 10
    public static let maximumRate: Double = 10
    /// 위로 이 거리만큼 끌 때마다 배속이 2배가 된다(아래로 끌면 1/2). 1.0→4.0이 150pt다.
    public static let rateDragPointsPerDoubling: CGFloat = 75
    /// 한 번의 드래그에서 반영하는 최대 이동거리(pt). 시작 배속의 ×32 / ÷32까지다.
    public static let rateDragMaxTravel: CGFloat = 375

    /// 로그(배율) 드래그. 같은 거리는 위아래 어디서나 같은 배율이다.
    /// `rate = start × 2^(−dy / 75)`을 범위로 제한한 뒤 구간 단위로 반올림한다.
    public static func dragRate(start: Double, translationHeight: CGFloat) -> Double {
        guard start.isFinite, start > 0 else { return quantizedRate(1.0) }
        let travel = translationHeight.isFinite
            ? min(rateDragMaxTravel, max(-rateDragMaxTravel, translationHeight)) : 0
        let raw = start * pow(2, Double(-travel / rateDragPointsPerDoubling))
        return quantizedRate(raw)
    }

    /// 배율(factor) 격자. 1.0, 1.1…4.0(0.1), 4.5…10(0.5) 순이며 값은 소수 첫째 자리로
    /// 고정한 정확한 십진 값이다. 빠른 쪽은 이 값을 그대로 배속으로 쓰고(최대 10),
    /// 느린 쪽은 `rate = 1/factor`로 쓴다(최대 10 → 0.1). 화면에는 `−Nx`로 표시한다.
    private static let factorGrid: [Double] = {
        var grid: [Double] = (0...30).map { (10 + Double($0)) / 10 }   // 1.0…4.0
        grid += (1...12).map { 4 + Double($0) * 0.5 }                  // 4.5…10
        return grid
    }()
    /// 빠른 쪽 격자의 마지막 인덱스(배속 10).
    private static let maxFastIndex = factorGrid.firstIndex(of: 10) ?? 0
    /// 느린 쪽 격자의 마지막 인덱스(배율 10, 배속 0.1).
    private static let maxSlowIndex = factorGrid.count - 1

    /// 배율 `f`에 가장 가까운 격자 인덱스. 같은 거리면 낮은 인덱스(1.0에 가까운 쪽)를 쓴다.
    private static func nearestIndex(of factor: Double, limit: Int) -> Int {
        var best = 0
        var bestDistance = Double.infinity
        for index in 0...limit {
            let distance = abs(factorGrid[index] - factor)
            if distance < bestDistance - 1e-12 {
                best = index
                bestDistance = distance
            }
        }
        return best
    }

    /// 배속 → 부호 있는 격자 인덱스(양수: 빠름, 음수: 느림, 0: 1.0x).
    private static func signedIndex(of rate: Double) -> Int {
        guard rate.isFinite, rate > 0 else { return 0 }
        if rate >= 1 {
            return nearestIndex(of: min(rate, maximumRate), limit: maxFastIndex)
        }
        let factor = 1 / rate
        if factor >= factorGrid[maxSlowIndex] { return -maxSlowIndex }
        return -nearestIndex(of: factor, limit: maxSlowIndex)
    }

    private static func rate(atSignedIndex index: Int) -> Double {
        let clamped = min(maxFastIndex, max(-maxSlowIndex, index))
        if clamped == 0 { return 1.0 }
        if clamped > 0 { return factorGrid[clamped] }
        if -clamped == maxSlowIndex { return minimumRate }
        return 1 / factorGrid[-clamped]
    }

    /// 표시·저장값을 안정시키는 양자화. 배율 공간에서 가장 가까운 격자점으로 맞춘다
    /// (빠른 쪽 1.0~10, 느린 쪽 배율 1.0~10). 하한(배율 10 이상)은 정확히 0.1이다.
    public static func quantizedRate(_ value: Double) -> Double {
        guard value.isFinite, value > 0 else { return 1.0 }
        return rate(atSignedIndex: signedIndex(of: value))
    }

    /// +/− 버튼이 가는 다음 값. 배율 격자 위로 한 칸 움직인다.
    /// `direction`이 양수면 빠르게, 음수면 느리게, 0이면 현재 값을 격자에 맞춰 돌려준다.
    /// 올림은 −2.0x→−1.1x→1.0x→1.1x…3.9→4.0→4.5, 내림은 4.5→4.0→3.9→…→1.0x→−1.1x→…→−10x(그대로)이다.
    public static func rateStep(at current: Double, direction: Int) -> Double {
        guard current.isFinite else { return 1.0 }
        let index = signedIndex(of: current)
        if direction == 0 { return rate(atSignedIndex: index) }
        return rate(atSignedIndex: index + (direction > 0 ? 1 : -1))
    }

    /// 배속이 `from`에서 `to`로 바뀔 때의 햅틱 강도. 격자에 맞춘 값이 같으면 nil이다.
    /// 양 끝(0.1·10)에 닿으면 강, 1.0에 닿거나 지나가면 중, 나머지(1.0을 떠날 때 포함)는 약.
    public static func rateHaptic(from: Double, to: Double) -> RateHapticStrength? {
        guard from.isFinite, from > 0, to.isFinite, to > 0 else { return nil }
        let start = signedIndex(of: from)
        let end = signedIndex(of: to)
        guard start != end else { return nil }
        if end == maxFastIndex || end == -maxSlowIndex { return .strong }
        // 격자 0이 1.0이다. 0에서 출발한 이동은 '지나감'이 아니다.
        if end == 0 || start.signum() * end.signum() < 0 { return .medium }
        return .light
    }

    /// 화면 폭 기준 중앙 밴드 비율. 이 안에서 시작한 세로 드래그는 밝기·음량이 아니라 풀화면 취소다.
    /// 15%만 떼어 가므로 밝기·음량은 좌우로 각각 42.5%씩 남는다.
    public static let exitBandRatio: CGFloat = 0.15
    /// 취소로 인정하는 최소 세로 이동거리(pt). 위·아래 방향 모두 같은 값을 쓴다.
    public static let exitDragTravel: CGFloat = 60

    public static func isInExitBand(locationX: CGFloat, width: CGFloat) -> Bool {
        guard locationX.isFinite, width.isFinite, width > 0 else { return false }
        let half = width * exitBandRatio / 2
        return abs(locationX - width / 2) <= half
    }

    public static func shouldExitFullscreen(translationHeight: CGFloat) -> Bool {
        guard translationHeight.isFinite else { return false }
        return abs(translationHeight) >= exitDragTravel
    }

    /// 이동거리에 대해 가속하는 탐색량. 속도가 아니라 **거리**에만 의존시켜야
    /// 끌었다가 되돌려 취소·조정하는 동작이 성립한다(실제 seek은 onEnded에서 한 번뿐).
    public static func scrubDelta(translation: CGFloat, width: CGFloat) -> Double {
        guard translation.isFinite, width.isFinite, width > 0 else { return 0 }
        let travel = min(fullScaleTravel, width)
        let ratio = max(-1, min(1, Double(translation / travel)))
        let magnitude = abs(ratio)
        let curved = linearSeekSeconds * magnitude
            + (maxSeekSeconds - linearSeekSeconds) * magnitude * magnitude * magnitude
        return ratio < 0 ? -curved : curved
    }

    public static func seekTarget(
        base: Double,
        translation: CGFloat,
        width: CGFloat,
        duration: Double
    ) -> Double {
        clampTime(base + scrubDelta(translation: translation, width: width), duration: duration)
    }

    public static func relativeSeek(
        from currentTime: Double,
        by requestedDelta: Double,
        duration: Double
    ) -> RelativeSeekResult {
        let base = clampTime(currentTime, duration: duration)
        let delta = requestedDelta.isFinite ? requestedDelta : 0
        let target = clampTime(base + delta, duration: duration)
        return RelativeSeekResult(appliedDelta: target - base, target: target)
    }

    public static func clampTime(_ seconds: Double, duration: Double) -> Double {
        guard seconds.isFinite else { return 0 }
        let lowerBounded = max(0, seconds)
        guard duration.isFinite, duration > 0 else { return lowerBounded }
        return min(duration, lowerBounded)
    }

    public static func doubleTapDelta(locationX: CGFloat, width: CGFloat) -> Double {
        guard locationX.isFinite, width.isFinite, width > 0 else { return 0 }
        return locationX > width / 2 ? doubleTapSeekSeconds : -doubleTapSeekSeconds
    }
}

