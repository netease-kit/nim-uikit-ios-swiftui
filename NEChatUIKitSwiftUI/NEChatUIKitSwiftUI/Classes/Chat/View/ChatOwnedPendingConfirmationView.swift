// Copyright (c) 2026 NetEase. All rights reserved.

import NEBaseUIKitSwiftUI
import SwiftUI
import UIKit

/// Both legacy SwiftUI and owned native transports use this same description.
enum ChatPendingConfirmationDialog {
  static func make(for pending: ChatPendingConfirmation) -> NECommonDialogState {
    let title: String
    let message: String?
    switch pending {
    case .deleteMessage:
      title = NEChatUIKitSwiftUIBundle.localized("message_delete_confirm", value: "Whether to delete this message")
      message = nil
    case .revokeMessage:
      title = NEChatUIKitSwiftUIBundle.localized("message_revoke_confirm", value: "Whether to recall this message")
      message = nil
    case let .deleteSelected(messageIds):
      title = String(format: NEChatUIKitSwiftUIBundle.localized("chat_confirm_delete_selected_format", value: "Delete %d selected messages?"), messageIds.count)
      message = nil
    case .forwardSelected:
      title = NEChatUIKitSwiftUIBundle.localized("exception_description", value: "Exception details")
      message = NEChatUIKitSwiftUIBundle.localized("exist_invalid", value: "Some messages can't be forwarded. Remove them before retry?")
    }
    return NECommonDialogState(
      id: "chatPendingConfirmation:\(pending.id)", title: title, message: message,
      presentationStyle: .alert,
      actions: [
        NECommonDialogAction(id: "cancel", title: NEChatUIKitSwiftUIBundle.localized("cancel", value: "Cancel"), role: .cancel),
        NECommonDialogAction(id: "confirm", title: NEChatUIKitSwiftUIBundle.localized("sure", value: "OK"), role: .normal),
      ]
    )
  }
}

/// A stable owner-scoped native transport. The VM remains the only desired
/// action authority; the coordinator owns only its one actual native receipt.
@MainActor
struct ChatOwnedPendingConfirmationView: UIViewControllerRepresentable {
  struct Desired {
    let source: ChatPendingActionPresentation
    let dialog: NECommonDialogState
  }

  let owner: ChatPresentationOwner
  // A render dependency only. The weak reader remains the live authority.
  let currentSource: ChatPendingActionPresentation?
  let readDesired: @MainActor () -> Desired?
  let performAction: @MainActor (ChatPendingActionPresentation, Bool) -> Void

  init(owner: ChatPresentationOwner,
       readDesired: @escaping @MainActor () -> Desired?,
       performAction: @escaping @MainActor (ChatPendingActionPresentation, Bool) -> Void) {
    self.init(owner: owner, currentSource: nil, readDesired: readDesired,
              performAction: performAction)
  }

  init(owner: ChatPresentationOwner, currentSource: ChatPendingActionPresentation?,
       readDesired: @escaping @MainActor () -> Desired?,
       performAction: @escaping @MainActor (ChatPendingActionPresentation, Bool) -> Void) {
    self.owner = owner
    self.currentSource = currentSource
    self.readDesired = readDesired
    self.performAction = performAction
  }

  private static func currentSource(for viewModel: ChatSessionViewModel,
                                    owner: ChatPresentationOwner) -> ChatPendingActionPresentation? {
    guard viewModel.presentationOwner == owner, !viewModel.isPresentationEnded else { return nil }
    let state = viewModel.state
    guard let source = state.pendingActionPresentation, source.owner == owner,
          state.pendingConfirmation == source.expected,
          state.timelinePresentationGeneration == source.timelineGeneration else { return nil }
    return source
  }

  static func forViewModel(_ viewModel: ChatSessionViewModel,
                           owner: ChatPresentationOwner) -> Self {
    Self(owner: owner, currentSource: currentSource(for: viewModel, owner: owner),
         readDesired: { [weak viewModel] in
      guard let viewModel, let source = currentSource(for: viewModel, owner: owner) else { return nil }
      return Desired(source: source, dialog: ChatPendingConfirmationDialog.make(for: source.expected))
    }, performAction: { [weak viewModel] source, confirms in
      guard let viewModel, viewModel.presentationOwner == owner, !viewModel.isPresentationEnded else { return }
      let state = viewModel.state
      guard source.owner == owner, state.pendingActionPresentation == source,
            state.pendingConfirmation == source.expected,
            state.timelinePresentationGeneration == source.timelineGeneration else { return }
      if confirms { viewModel.confirmPendingAction(token: source.token) }
      else { viewModel.dismissPendingAction(token: source.token) }
    })
  }

  func makeCoordinator() -> Coordinator {
    Coordinator(owner: owner, readDesired: readDesired, performAction: performAction)
  }

  func makeUIViewController(context: Context) -> HostController {
    let host = HostController()
    host.coordinator = context.coordinator
    context.coordinator.host = host
    return host
  }

  func updateUIViewController(_ controller: HostController, context: Context) {
    context.coordinator.update(owner: owner, readDesired: readDesired, performAction: performAction)
    context.coordinator.reconcile()
  }

  static func dismantleUIViewController(_ controller: HostController, coordinator: Coordinator) {
    coordinator.retire()
    controller.coordinator = nil
  }

  @MainActor
  final class HostController: UIViewController {
    weak var coordinator: Coordinator?
    override func loadView() {
      let content = UIView(frame: .zero)
      content.backgroundColor = .clear
      content.isUserInteractionEnabled = false
      view = content
    }
    override func viewDidAppear(_ animated: Bool) {
      super.viewDidAppear(animated)
      coordinator?.reconcile()
    }
  }

  @MainActor
  final class Coordinator: NSObject {
    private enum Phase { case presenting, presented, dismissing }
    @MainActor
    private final class NativeReceipt {
      let source: ChatPendingActionPresentation
      let dialog: NECommonDialogState
      let alert: UIAlertController
      weak var sourceWindow: UIWindow?
      var phase = Phase.presenting
      var actionSent = false
      init(desired: Desired, alert: UIAlertController, window: UIWindow) {
        source = desired.source
        dialog = desired.dialog
        self.alert = alert
        sourceWindow = window
      }
    }

    private let owner: ChatPresentationOwner
    private var readDesired: (@MainActor () -> Desired?)?
    private var performAction: (@MainActor (ChatPendingActionPresentation, Bool) -> Void)?
    weak var host: HostController?
    private var receipt: NativeReceipt?
    private var retired = false

    init(owner: ChatPresentationOwner, readDesired: @escaping @MainActor () -> Desired?,
         performAction: @escaping @MainActor (ChatPendingActionPresentation, Bool) -> Void) {
      self.owner = owner
      self.readDesired = readDesired
      self.performAction = performAction
    }

    func update(owner: ChatPresentationOwner, readDesired: @escaping @MainActor () -> Desired?,
                performAction: @escaping @MainActor (ChatPendingActionPresentation, Bool) -> Void) {
      guard !retired else { return }
      guard owner == self.owner else { retire(); return }
      self.readDesired = readDesired
      self.performAction = performAction
    }

    func currentDesired() -> Desired? {
      guard !retired, let desired = readDesired?(), desired.source.owner == owner else { return nil }
      return desired
    }

    private func ownPresenter() -> (UIViewController, UIWindow)? {
      guard let host, let window = host.viewIfLoaded?.window else { return nil }
      var candidate: UIViewController = host
      while let parent = candidate.parent {
        guard parent.viewIfLoaded?.window === window else { return nil }
        candidate = parent
      }
      guard !candidate.isBeingDismissed, !candidate.isBeingPresented else { return nil }
      return (candidate, window)
    }

    func reconcile() {
      guard !retired else { return }
      if let native = receipt {
        guard native.phase == .presented else { return }
        guard let sourceWindow = native.sourceWindow, host?.viewIfLoaded?.window === sourceWindow else {
          dismiss(native, reason: "source window changed")
          return
        }
        if currentDesired()?.source != native.source {
          dismiss(native, reason: "desired changed")
        }
        return
      }
      guard let desired = currentDesired(), desired.dialog.presentationStyle == .alert,
            let (presenter, window) = ownPresenter(), presenter.presentedViewController == nil else { return }
      let alert = UIAlertController(title: desired.dialog.title, message: desired.dialog.message, preferredStyle: .alert)
      let native = NativeReceipt(desired: desired, alert: alert, window: window)
      for action in desired.dialog.actions {
        let style: UIAlertAction.Style
        switch action.role {
        case .normal: style = .default
        case .destructive: style = .destructive
        case .cancel: style = .cancel
        @unknown default: continue
        }
        let confirms: Bool
        switch action.id {
        case "confirm": confirms = true
        case "cancel": confirms = false
        default: continue
        }
        let nativeAction = UIAlertAction(title: action.title, style: style) { [weak self, weak alert] _ in
          self?.semanticAction(source: desired.source, alert: alert, confirms: confirms)
        }
        nativeAction.isEnabled = action.isEnabled
        alert.addAction(nativeAction)
      }
      // The system alert owns its own presentation delegate. Actions and public
      // transition completions supply all supported source-bound callbacks.
      alert.view.tintColor = UIColor(NEUIKitSwiftUIStyle.ColorToken.darkText)
      receipt = native
      log("present.begin", native)
      presenter.present(alert, animated: true) { [self, native] in
        guard receipt === native, native.phase == .presenting else { return }
        native.phase = .presented
        log("present.completion", native)
        if retired || native.actionSent { dismiss(native, reason: retired ? "retired" : "semantic action") }
        else { reconcile() }
      }
    }

    private func semanticAction(source: ChatPendingActionPresentation, alert: UIAlertController?, confirms: Bool) {
      guard !retired, let native = receipt, native.source == source, native.alert === alert,
            native.phase != .dismissing, !native.actionSent else { return }
      guard let sourceWindow = native.sourceWindow, host?.viewIfLoaded?.window === sourceWindow else {
        reconcile()
        return
      }
      native.actionSent = true
      log(confirms ? "action.confirm" : "action.cancel", native)
      if currentDesired()?.source == native.source { performAction?(native.source, confirms) }
      // A real native action may arrive after the alert's view detached. The
      // original host window, source and controller authenticate this action.
      // If presentation is still completing, its actual completion does cleanup.
      if native.phase == .presented { dismiss(native, reason: "semantic action") }
    }

    private func dismiss(_ native: NativeReceipt, reason: String) {
      guard receipt === native, native.phase != .dismissing else { return }
      native.phase = .dismissing
      log("dismiss.begin reason=\(reason)", native)
      native.alert.dismiss(animated: true) { [self, native] in
        guard receipt === native else { return }
        log("dismiss.completion", native)
        guard native.alert.viewIfLoaded?.window == nil else {
          log("dismiss.stillAttached", native)
          return
        }
        receipt = nil
        if !retired { reconcile() }
      }
    }

    func retire() {
      guard !retired else { return }
      retired = true
      readDesired = nil
      performAction = nil
      if let native = receipt, native.phase == .presented { dismiss(native, reason: "host retired") }
      // A presenting receipt is cleaned by its actual present completion; an
      // in-flight dismissal is cleaned by its exact completion. Neither retains VM.
    }

    private func log(_ event: String, _ native: NativeReceipt) {
      let sourceWindow = native.sourceWindow.map { String(describing: ObjectIdentifier($0)) } ?? "nil"
      let hostWindow = host?.viewIfLoaded?.window.map { String(describing: ObjectIdentifier($0)) } ?? "nil"
      NEChatSwiftUILogger.log("chatConfirmation native \(event) token=\(native.source.token) controller=\(ObjectIdentifier(native.alert)) sourceWindow=\(sourceWindow) hostWindow=\(hostWindow) phase=\(native.phase) attached=\(native.alert.viewIfLoaded?.window != nil) retired=\(retired)")
    }
  }
}
