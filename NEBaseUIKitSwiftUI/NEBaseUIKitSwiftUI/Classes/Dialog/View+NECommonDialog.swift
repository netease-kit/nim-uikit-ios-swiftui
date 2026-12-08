// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import SwiftUI
import UIKit

/// 动作菜单统一用系统 UIAlertController 呈现，和 Swift 的 `showActionSheet` 一致。
/// 折叠屏展开（regular 宽度）时 SwiftUI 的 `confirmationDialog` 会退化成位置错误的
/// popover，系统 action sheet 不会。
public enum NECommonSystemActionSheet {
  public static func present(actions: [NECommonDialogAction],
                             onSelect: @escaping (NECommonDialogAction) -> Void,
                             onCancel: @escaping () -> Void) {
    guard let presenter = topViewController() else { return }
    let alert = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
    for action in actions where action.role != .cancel {
      let style: UIAlertAction.Style = action.role == .destructive ? .destructive : .default
      let item = UIAlertAction(title: action.title, style: style) { _ in
        onSelect(action)
      }
      item.isEnabled = action.isEnabled
      alert.addAction(item)
    }
    let cancelAction = actions.first { $0.role == .cancel }
    alert.addAction(UIAlertAction(
      title: cancelAction?.title ?? NEBaseUIKitSwiftUIBundle.localized("cancel", fallback: "Cancel"),
      style: .cancel
    ) { _ in
      onCancel()
    })
    if UIDevice.current.userInterfaceIdiom == .pad,
       let popover = alert.popoverPresentationController,
       let view = presenter.view {
      popover.sourceView = view
      popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
      popover.permittedArrowDirections = []
    }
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

public extension View {
  func neCommonConfirmationDialog(_ dialog: NECommonDialogState?,
                                  onAction: @escaping (NECommonDialogAction) -> Void,
                                  onDismiss: @escaping () -> Void) -> some View {
    modifier(
      NECommonConfirmationDialogModifier(
        dialog: dialog,
        onAction: onAction,
        onDismiss: onDismiss
      )
    )
  }
}

private struct NECommonConfirmationDialogModifier: ViewModifier {
  var dialog: NECommonDialogState?
  var onAction: (NECommonDialogAction) -> Void
  var onDismiss: () -> Void

  func body(content: Content) -> some View {
    content
      .alert(
        dialog?.title ?? "",
        isPresented: presentationBinding(for: .alert)
      ) {
        if let dialog {
          ForEach(dialog.actions) { action in
            dialogButton(for: action)
          }
        }
      } message: {
        if let message = dialog?.message {
          Text(message)
        }
      }
      .confirmationDialog(
        dialog?.title ?? "",
        isPresented: presentationBinding(for: .actionSheet),
        titleVisibility: dialog?.showsTitle == false ? .hidden : .visible
      ) {
        if let dialog {
          ForEach(dialog.actions) { action in
            dialogButton(for: action)
          }
        }
      } message: {
        if let message = dialog?.message {
          Text(message)
        }
      }
      .tint(NEUIKitSwiftUIStyle.ColorToken.darkText)
  }

  private func presentationBinding(for style: NECommonDialogPresentationStyle) -> Binding<Bool> {
    Binding(
      get: { dialog?.presentationStyle == style },
      set: { isPresented in
        if !isPresented {
          onDismiss()
        }
      }
    )
  }

  @ViewBuilder
  private func dialogButton(for action: NECommonDialogAction) -> some View {
    Button(role: action.role.buttonRole) {
      onAction(action)
    } label: {
      if let imageName = action.imageName {
        HStack {
          Image(imageName, bundle: action.imageBundle)
          Text(action.title)
        }
      } else if let systemImageName = action.systemImageName {
        HStack {
          NECommonFallbackIconView(name: systemImageName)
            .frame(width: 16, height: 16)
          Text(action.title)
        }
      } else {
        Text(action.title)
      }
    }
    .disabled(!action.isEnabled)
  }
}

/// 键盘/第一响应者仲裁。Swift 的覆盖页在呈现前统一 `endEditing`，避免底层
/// 聊天输入框在覆盖页首次布局时把焦点抢回去（SwiftUI 没有 presentation 级的
/// responder 移交，只能在这里补齐）。
public enum NECommonKeyboard {
  /// 收起当前窗口的第一响应者。等价于 Swift 的 `view.window?.endEditing(true)`。
  public static func dismissCurrent() {
    UIApplication.shared.sendAction(
      #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil
    )
  }

  /// 如果聊天输入框仍占着键盘，主动释放。覆盖页/弹窗出现时 SwiftUI 会重排
  /// 聊天列，历史焦点可能在下一次 runloop 又把键盘抢回去；这里只处理聊天
  /// 输入框（`id.chatMessageInput`），不会动覆盖页自己的输入控件。
  public static func dismissChatInputIfFocused() {
    guard let textView = currentFirstResponder() as? UITextView,
          textView.accessibilityIdentifier == "id.chatMessageInput" else { return }
    textView.resignFirstResponder()
  }

  /// 当前窗口的第一响应者；用于判断某个输入控件是否还拥有键盘。
  public static func currentFirstResponder() -> UIResponder? {
    let windows = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows)
    return windows.lazy.compactMap { $0.neFirstResponder() }.first
  }
}

private extension UIView {
  func neFirstResponder() -> UIResponder? {
    if isFirstResponder { return self }
    for subview in subviews {
      if let responder = subview.neFirstResponder() { return responder }
    }
    return nil
  }
}

/// 覆盖页/弹窗期间对聊天输入框的焦点门禁。Swift 的覆盖页出现前会统一
/// `endEditing`；SwiftUI 里聊天编辑器可能因为列重排再次 `becomeFirstResponder`，
/// 单次 resign 压不住。门禁让聊天输入框整段时间内都不再接受焦点，覆盖页
/// 自己的输入控件不受影响。
@MainActor
public final class NECommonChatFocusGate: ObservableObject {
  public static let shared = NECommonChatFocusGate()

  @Published public private(set) var suppressionCount = 0
  public var isSuppressed: Bool { suppressionCount > 0 }

  private init() {}

  public func acquire() {
    suppressionCount += 1
    NECommonKeyboard.dismissChatInputIfFocused()
  }

  public func release() {
    suppressionCount = max(0, suppressionCount - 1)
  }
}
