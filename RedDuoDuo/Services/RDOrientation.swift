import UIKit

/// 全局屏幕方向控制：普通页面锁定竖屏，播放页允许横竖切换，视频内按钮可直接强制横屏/竖屏。
/// iOS 16+ 使用 `UIWindowScene.requestGeometryUpdate`，并配合 AppDelegate 的支持方向回调生效。
final class RDOrientation {
    static let shared = RDOrientation()

    private(set) var mask: UIInterfaceOrientationMask = .portrait

    private var activeScene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first(where: { $0.activationState == .foregroundActive && $0.windows.contains(where: \.isKeyWindow) })
            ?? scenes.first
    }

    private var currentOrientation: UIInterfaceOrientation {
        activeScene?.interfaceOrientation ?? .portrait
    }

    /// 进入播放页：允许传感器自由横竖屏旋转。
    func beginPlayer() {
        apply(.allButUpsideDown, preferred: nil)
    }

    /// 播放页内按钮：当前竖屏则强制横屏，当前横屏则回到竖屏。
    func toggleLandscape() {
        if currentOrientation.isLandscape {
            apply(.portrait, preferred: .portrait)
        } else {
            apply(.landscapeRight, preferred: .landscapeRight)
        }
    }

    /// 退出播放页：恢复竖屏并重新锁定。
    func endPlayer() {
        apply(.portrait, preferred: .portrait)
        // 全屏 cover 关闭动画期间个别系统会忽略首次旋转请求，延迟再确认一次。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self else { return }
            guard self.mask == .portrait else { return }
            self.apply(.portrait, preferred: .portrait)
        }
    }

    private func apply(_ newMask: UIInterfaceOrientationMask, preferred: UIInterfaceOrientation?) {
        mask = newMask
        guard let scene = activeScene else {
            refreshControllers()
            UIViewController.attemptRotationToDeviceOrientation()
            return
        }
        refreshControllers()
        if #available(iOS 16.0, *) {
            let preferences = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: newMask)
            scene.requestGeometryUpdate(preferences) { _ in }
        }
        // 某些系统版本/场景下 requestGeometryUpdate 之后仍需要刷新 presented VC 的支持方向。
        DispatchQueue.main.async { [weak self] in
            self?.refreshControllers()
        }
        if let preferred {
            // 兼容旧版旋转路径；仅在显式强制方向时调用，不影响普通场景。
            UIDevice.current.setValue(preferred.rawValue, forKey: "orientation")
        }
        UIViewController.attemptRotationToDeviceOrientation()
    }

    private func refreshControllers() {
        guard let scene = activeScene else { return }
        for window in scene.windows {
            var controller = window.rootViewController
            while let current = controller {
                current.setNeedsUpdateOfSupportedInterfaceOrientations()
                controller = current.presentedViewController
            }
        }
    }
}

/// SwiftUI App 生命周期下提供全局支持方向。
final class RDAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        RDOrientation.shared.mask
    }
}
