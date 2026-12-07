// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be found in
// the LICENSE file.

import UIKit
import NEBaseUIKitSwiftUI

/// 普通皮肤下用系统 UIAlertController 呈现动作菜单，和 Swift NormalUI 的 `showActionSheet` 完全一致
/// （系统样式、系统遮罩、覆盖整个窗口）。
public enum ChatSystemActionSheet {
  public static func present(actions: [NECommonDialogAction],
                      onSelect: @escaping (NECommonDialogAction) -> Void,
                      onCancel: @escaping () -> Void) {
    guard let presenter = topViewController() else { return }
    let alert = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
    for action in actions where action.role != .cancel {
      let style: UIAlertAction.Style = action.role == .destructive ? .destructive : .default
      alert.addAction(UIAlertAction(title: action.title, style: style) { _ in
        onSelect(action)
      })
    }
    let cancelAction = actions.first { $0.role == .cancel }
    alert.addAction(UIAlertAction(title: cancelAction?.title ?? "取消", style: .cancel) { _ in
      onCancel()
    })
    presenter.present(alert, animated: true)
  }

  private static func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first
    var controller = window?.rootViewController
    while let presented = controller?.presentedViewController {
      controller = presented
    }
    return controller
  }
}
