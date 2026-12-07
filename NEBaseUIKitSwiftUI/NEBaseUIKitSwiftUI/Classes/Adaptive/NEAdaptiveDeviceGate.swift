// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import Foundation
import UIKit

/// SwiftUI 宿主的折叠屏门禁，与 UIKit `NEBaseUIKit.NEAdaptiveDeviceGate`
/// 保持相同的判定顺序：场景几何优先，Duo 型号兜底。
public enum NEAdaptiveDeviceGate {
    public static var isFoldableDevice: Bool {
        if foldableBySceneGeometry { return true }
        return foldableByModel
    }

    public static var foldableBySceneGeometry: Bool {
        guard #available(iOS 27.1, *), let window = activeWindow else { return false }
        let occlusions = window.reservedRegions(kind: .occlusion)
            .filter(\.isActive)
            .map(\.frame)
        return isFoldableGeometry(safeAreaInsets: window.safeAreaInsets,
                                  windowSize: window.bounds.size,
                                  activeOcclusions: occlusions)
    }

    public static func isFoldableGeometry(safeAreaInsets: UIEdgeInsets,
                                          windowSize: CGSize,
                                          activeOcclusions: [CGRect]) -> Bool {
        let hasSingleSidedInset = (safeAreaInsets.left > 0) != (safeAreaInsets.right > 0)
        guard hasSingleSidedInset else { return false }
        return activeOcclusions.contains { isSideControlArea(frame: $0, windowSize: windowSize) }
    }

    public static func isSideControlArea(frame: CGRect, windowSize: CGSize) -> Bool {
        guard windowSize.width > 1, windowSize.height > 1 else { return false }
        guard frame.width > 0, frame.height > frame.width else { return false }
        guard frame.width <= windowSize.width * 0.3 else { return false }
        return frame.minX <= 1 || frame.maxX >= windowSize.width - 1
    }

    private static var activeWindow: UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap(\.windows).first(where: { $0.isKeyWindow }) ?? scenes.flatMap(\.windows).first
    }

    private static func isFoldable(identifier: String,
                                   simulatorModelIdentifier: String?,
                                   isSimulator: Bool) -> Bool {
        if isSimulator { return simulatorModelIdentifier == "iPhone19,4" }
        return identifier == "iPhone19,4"
    }

    private static let foldableByModel: Bool = {
        var systemInfo = utsname()
        uname(&systemInfo)
        let identifier = withUnsafeBytes(of: &systemInfo.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
        #if targetEnvironment(simulator)
        let simulatorModelIdentifier = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"]
        return isFoldable(identifier: identifier,
                          simulatorModelIdentifier: simulatorModelIdentifier,
                          isSimulator: true)
        #else
        return isFoldable(identifier: identifier, simulatorModelIdentifier: nil, isSimulator: false)
        #endif
    }()
}
