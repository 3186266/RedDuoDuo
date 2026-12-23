// Copyright (c) 2026 DouDuo contributors (https://github.com/81199000/DouDuo)
// License: MIT — see Licenses/DouDuo-MIT.txt.
// Derived from DouDuo's foldable-layout handling.
// Modified for RedDuoDuo: iOS 16 compatible workbench split layout
// (the original iOS 27.1 reservedRegions physical-hinge path was removed).
import SwiftUI

/// A2：iPhone Duo 半折「追剧台」几何引擎。
/// - 原版在 iOS 27.1+ 读取 `GeometryProxy.reservedRegions(kind: .division)` 物理铰链折痕带，
///   iOS 16 兼容移植已移除该依赖，仅保留用户手动开关「追剧台」时的横竖屏分屏布局。
enum DuoFoldLayout {
    struct SplitPanes: Equatable {
        let videoRect: CGRect
        let panelRect: CGRect
        let hingeRect: CGRect?
        let isBookPosture: Bool
        let isPhysicalFold: Bool
    }

    /// 保留兼容字段：iOS 16 设备不存在受支持的物理折叠铰链 API。
    static var canUsePhysicalFold: Bool { false }

    /// 计算「追剧台」布局：在用户手动开启追剧台时按横竖宽屏划分双屏区域。
    static func resolvePanes(in geo: GeometryProxy, manualWorkbench: Bool) -> SplitPanes? {
        guard manualWorkbench else { return nil }
        let size = geo.size
        guard size.width > 200, size.height > 200 else { return nil }

        if size.width >= size.height {
            // 横向宽屏：左 56% 播剧，右 44% 追剧台
            let splitX = floor(size.width * 0.56)
            let gap: CGFloat = 1
            let videoRect = CGRect(x: 0, y: 0, width: splitX, height: size.height)
            let panelRect = CGRect(x: splitX + gap, y: 0, width: max(1, size.width - splitX - gap), height: size.height)
            return SplitPanes(videoRect: videoRect, panelRect: panelRect, hingeRect: nil, isBookPosture: true, isPhysicalFold: false)
        } else {
            // 竖向折叠台：上 46% 播剧，下 54% 追剧台
            let splitY = floor(size.height * 0.46)
            let gap: CGFloat = 1
            let videoRect = CGRect(x: 0, y: 0, width: size.width, height: splitY)
            let panelRect = CGRect(x: 0, y: splitY + gap, width: size.width, height: max(1, size.height - splitY - gap))
            return SplitPanes(videoRect: videoRect, panelRect: panelRect, hingeRect: nil, isBookPosture: false, isPhysicalFold: false)
        }
    }
}
