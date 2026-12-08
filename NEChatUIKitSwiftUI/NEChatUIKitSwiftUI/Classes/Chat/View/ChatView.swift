// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import Combine
import SwiftUI
import NEChatKit
import NEBaseUIKitSwiftUI
import NIMSDK

private struct NEChatChildRouteBackActionKey: EnvironmentKey {
  static let defaultValue: (() -> Void)? = nil
}

public extension EnvironmentValues {
  var neChatChildRouteBackAction: (() -> Void)? {
    get { self[NEChatChildRouteBackActionKey.self] }
    set { self[NEChatChildRouteBackActionKey.self] = newValue }
  }
}

public struct ChatView: View {
  private static let applicationWillResignActiveNotification = Notification.Name("UIApplicationWillResignActiveNotification")
  private static let applicationDidEnterBackgroundNotification = Notification.Name("UIApplicationDidEnterBackgroundNotification")
  private static let applicationDidBecomeActiveNotification = Notification.Name("UIApplicationDidBecomeActiveNotification")
  /// 键盘出现/换帧后等布局稳定再测一次输入区底边，避免按动画中间的 frame 计算。
  private func scheduleKeyboardAdjustment() {
    guard usesAdaptiveContainer else { return }
    keyboardAdjustmentGeneration &+= 1
    let generation = keyboardAdjustmentGeneration
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
      guard generation == keyboardAdjustmentGeneration,
            let keyboardTop = keyboardTopInWindow,
            inputOverlayBottomInWindow > 0 else { return }
      // 当前测量值已包含上一次的 offset，加回去得到未抬升的底边，避免
      // 键盘换帧后把上一次的抬升当成 0 再叠一次/退回去。
      let unadjustedBottom = inputOverlayBottomInWindow + keyboardAdjustment
      keyboardAdjustment = max(0, unadjustedBottom - keyboardTop)
    }
  }

  private static func keyboardTop(from notification: Notification) -> CGFloat? {
    guard let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else {
      return nil
    }
    return frame.minY
  }

  private static let keyboardWillShowNotification = Notification.Name("UIKeyboardWillShowNotification")
  private static let keyboardWillHideNotification = Notification.Name("UIKeyboardWillHideNotification")
  private static let keyboardDidHideNotification = Notification.Name("UIKeyboardDidHideNotification")
  private static let keyboardAnimationDurationUserInfoKey = "UIKeyboardAnimationDurationUserInfoKey"

  @Environment(\.dismiss) private var dismiss
  @Environment(\.neAdaptiveNavigationContext) private var navigationContext
  @Environment(\.neAdaptivePageSourceActions) private var sourceActions
  @Environment(\.neChatOwnedPresentationActions) private var ownedActions
  @Environment(\.neCommonWindowOverlayPresentationID) private var windowOverlayPresentationID
  @Environment(\.neAdaptiveColumnOverlayCenter) private var columnOverlayCenter
  @Environment(\.neAdaptiveColumnOverlayMaximumHeight) private var columnOverlayMaximumHeight
  @Environment(\.neAdaptiveUsesContainer) private var usesAdaptiveContainer
  @Environment(\.neChatChildRouteBackAction) private var chatRouteBackAction
  @Environment(\.scenePhase) private var scenePhase
  @StateObject private var viewModel: ChatSessionViewModel
  @State private var isSecurityWarningDismissed = false
  @State private var pushedRoute: PushedRoutePresentation?
  @State private var presentedMediaPreview: ChatMediaPreviewState?
  @State private var inputOverlayHeight: CGFloat = Self.normalInputOverlayReservedHeight
  @State private var routePresentationGeneration = 0
  @State private var routeAwaitingKeyboardDismissal: AwaitingKeyboardRoutePresentation?
  @State private var isInputFocused = false
  @State private var isKeyboardVisible = false
  /// 键盘顶边的窗口坐标；外壳把页面钉在原始高度后，SwiftUI 的键盘安全区
  /// 只按系统给的高度收缩，可能仍差一条预测栏，需要显式补这部分。
  @State private var keyboardTopInWindow: CGFloat?
  /// 自适应外壳里系统键盘避让比真实键盘顶边少一条预测栏，测出输入区
  /// 底边与键盘顶边的差值后整体上移，保证富文本面板的发送行可见。
  @State private var keyboardAdjustment: CGFloat = 0
  @State private var inputOverlayBottomInWindow: CGFloat = 0
  @State private var keyboardAdjustmentGeneration = 0
  @State private var isTimelineReady = false
  @State private var isApplicationActive: Bool
  @State private var wasTimelinePresentationActive = false
  @State private var timelineVisibilityMeasurementGeneration = 0
  @State private var handledTeamLifecycleExitIds = Set<String>()
  @State private var isBotSubSessionActionSheetPresented = false
  @State private var isBotSubSessionRenamePresented = false
  @State private var isBotSubSessionDeletePresented = false
  @State private var botSubSessionRenameText = ""
  @State private var botDialogActivationID = UUID()
  @State private var isBotSubSessionOperationInFlight = false
  @State private var shouldPresentBotSubSessionActionSheetAfterKeyboardDismissal = false
  @State private var didHandleBotSubSessionRemoval = false
  private let token: ChatThemeToken
  private let browserDestination: ((URL, String) -> AnyView)?
  private let onReplaceChatRoute: ((NEChatSwiftUIRoute) -> Void)?
  private let onBotSubSessionRemoved: (() -> Void)?
  private let onTeamLifecycleExit: ((String) -> Void)?
  private let presentationOwner: ChatPresentationOwner?
  private let shellPresented: Bool
  private let isInteractive: Bool
  private let presentationCommands: ChatPresentationCommandChannel?

  @MainActor
  public init(viewModel: ChatSessionViewModel,
              token: ChatThemeToken? = nil,
              browserDestination: ((URL, String) -> AnyView)? = nil,
              onReplaceChatRoute: ((NEChatSwiftUIRoute) -> Void)? = nil,
              onBotSubSessionRemoved: (() -> Void)? = nil,
              onTeamLifecycleExit: ((String) -> Void)? = nil,
              presentationOwner: ChatPresentationOwner? = nil,
              shellPresented: Bool = true,
              isInteractive: Bool = true) {
    self.init(viewModel: viewModel, token: token, browserDestination: browserDestination,
              onReplaceChatRoute: onReplaceChatRoute,
              onBotSubSessionRemoved: onBotSubSessionRemoved,
              onTeamLifecycleExit: onTeamLifecycleExit,
              presentationOwner: presentationOwner, shellPresented: shellPresented,
              isInteractive: isInteractive, presentationCommands: nil)
  }

  @MainActor
  public init(viewModel: ChatSessionViewModel,
              token: ChatThemeToken? = nil,
              browserDestination: ((URL, String) -> AnyView)? = nil,
              onReplaceChatRoute: ((NEChatSwiftUIRoute) -> Void)? = nil,
              onBotSubSessionRemoved: (() -> Void)? = nil,
              onTeamLifecycleExit: ((String) -> Void)? = nil,
              presentationOwner: ChatPresentationOwner? = nil,
              shellPresented: Bool = true,
              isInteractive: Bool = true,
              presentationCommands: ChatPresentationCommandChannel?) {
    _viewModel = StateObject(wrappedValue: viewModel)
    _isApplicationActive = State(initialValue: viewModel.config.isApplicationActiveProvider())
    self.token = token ?? viewModel.config.themeToken
    self.browserDestination = browserDestination
    self.onReplaceChatRoute = onReplaceChatRoute
    self.onBotSubSessionRemoved = onBotSubSessionRemoved
    self.onTeamLifecycleExit = onTeamLifecycleExit
    self.presentationOwner = presentationOwner
    self.shellPresented = shellPresented
    self.isInteractive = isInteractive
    self.presentationCommands = presentationCommands
  }

  @ViewBuilder
  public var body: some View {
    if let presentationOwner, let presentationCommands {
      let readStatus = makePresentationViewStatusReader(owner: presentationOwner)
      ChatPresentationCommandConsumer(
        owner: presentationOwner, channel: presentationCommands,
        readStatus: readStatus, statusChangeToken: readStatus(),
        nativeStatusInvalidations: viewModel.presentationViewStatusInvalidations,
        execute: executePresentationCommand
      ) { chatPresentationContent }
    } else {
      chatPresentationContent
    }
  }

  @MainActor
  private func makePresentationViewStatusReader(owner: ChatPresentationOwner)
    -> @MainActor () -> ChatPresentationViewStatus? {
    let vm = viewModel
    let mounted = $isTimelineReady
    let awaiting = $routeAwaitingKeyboardDismissal
    let pushed = $pushedRoute
    let media = $presentedMediaPreview
    let botActions = $isBotSubSessionActionSheetPresented
    let botRename = $isBotSubSessionRenamePresented
    let botDelete = $isBotSubSessionDeletePresented
    let botOperation = $isBotSubSessionOperationInFlight
    let awaitingBotActions = $shouldPresentBotSubSessionActionSheetAfterKeyboardDismissal
    return { [weak vm, mounted, awaiting, pushed, media,
              botActions, botRename, botDelete, botOperation, awaitingBotActions] in
      guard let vm, vm.presentationOwner == owner, !vm.isPresentationEnded else { return nil }
      let state = vm.state
      return ChatPresentationViewStatus(
        owner: owner, contentMounted: mounted.wrappedValue,
        hasPendingLocalRoute: state.route.currentRoute != nil || awaiting.wrappedValue != nil,
        hasPushedRoute: pushed.wrappedValue != nil,
        hasMediaCover: media.wrappedValue != nil,
        hasLocalDialogOrSheet: state.pendingConfirmation != nil ||
          state.teamLifecycleAlert?.requiresUserConfirmation == true ||
          botActions.wrappedValue ||
          botRename.wrappedValue || botDelete.wrappedValue,
        hasNativeBoundary: vm.hasActiveNativeBoundaryPresentation,
        hasBlockingInteraction: state.operationMenu != nil ||
          state.forwardSheet != nil || state.input.recording.isActive ||
          botOperation.wrappedValue || awaitingBotActions.wrappedValue
      )
    }
  }

  private var chatRootContent: some View {
    VStack(spacing: 0) {
      if viewModel.config.shouldShowTitleBar {
        header
      }
      bodyTopContent
      content
        .overlay {
        }
      bodyBottomContent

      if viewModel.state.multiSelect == nil {
        inputOverlay
      }

      if let multiSelect = viewModel.state.multiSelect {
        MultiSelectActionBar(
          state: multiSelect,
          token: token,
          onSingleForward: { viewModel.requestSelectedForward(merged: false) },
          onMergedForward: { viewModel.requestSelectedForward(merged: true) },
          onDelete: { viewModel.requestSelectedDelete() },
          onCancel: { viewModel.clearSelection() }
        )
      }
    }
  }

  private var chatChromeContent: some View {
    chatRootContent
      .allowsHitTesting(isManagedInteractionAllowed)
      .ignoresSafeArea(.container, edges: .bottom)
      .onPreferenceChange(ChatInputOverlayBottomPreferenceKey.self) { bottom in
        inputOverlayBottomInWindow = bottom
      }
      .onPreferenceChange(ChatInputOverlayHeightPreferenceKey.self) { height in
        DispatchQueue.main.async {
          guard height > 0, abs(inputOverlayHeight - height) > 0.5 else {
            return
          }
          let didExpand = height > inputOverlayHeight
          inputOverlayHeight = height
          if didExpand {
            viewModel.inputAreaDidExpand()
          }
        }
      }
      .background(token.pageBackground)
      .overlay {
        voiceRecordingOverlay
      }
      .chatTheme(token)
      .navigationBarBackButtonHidden(true)
      .toolbar(.hidden, for: .navigationBar)
      .onAppear {
        isTimelineReady = true
        isApplicationActive = viewModel.config.isApplicationActiveProvider()
        if let presentationOwner {
          // First mount initializes host facts before native-return work. On a
          // cover return, previously received host fields retain precedence.
          viewModel.presentationDidMount(
            owner: presentationOwner,
            initialVisibility: ChatPresentationVisibility(
              shellVisible: shellPresented, contentVisible: isLocalTimelineContentVisible,
              isInteractive: isInteractive
            )
          )
          if isCurrentPresentation { presentationCommands?.ownerDidMount(presentationOwner) }
        } else {
          viewModel.onAppear()
        }
        updatePageVisibility()
      }
      .onDisappear {
        withdrawOwnedBotDialogRequests()
        isTimelineReady = false
        wasTimelinePresentationActive = false
        if let presentationOwner {
          viewModel.presentationDidUnmount(owner: presentationOwner)
        } else {
          viewModel.onDisappear()
        }
      }
      .onChange(of: shellPresented) { newValue in
        if !newValue { withdrawOwnedBotDialogRequests() }
        if let presentationOwner {
          viewModel.presentationVisibilityDidChange(.shell(newValue), owner: presentationOwner)
        }
        updatePageVisibility()
      }
      .onChange(of: isInteractive) { newValue in
        if !newValue { withdrawOwnedBotDialogRequests() }
        if let presentationOwner {
          viewModel.presentationVisibilityDidChange(.interactivity(newValue), owner: presentationOwner)
        }
        updatePageVisibility()
      }
      .onChange(of: viewModel.isPresentationEnded) { ended in
        guard presentationOwner != nil, ended else { return }
        if presentationCommands?.owner == presentationOwner {
          presentationCommands?.invalidate()
        }
        revokeOwnedPresentation()
      }
      .onChange(of: pushedRoute) { route in
        if route != nil { withdrawOwnedBotDialogRequests() }
        updatePageVisibility()
      }
      .onChange(of: presentedMediaPreview?.uiID) { previewID in
        if previewID != nil { withdrawOwnedBotDialogRequests() }
        updatePageVisibility()
      }
      .onChange(of: viewModel.state.clientRuntime.shouldShowNetworkWarning) { isVisible in
        NEChatSwiftUILogger.log(
          "offlineHistory banner conversationId=\(viewModel.context.conversationId) visible=\(isVisible) rows=\(viewModel.state.rows.count) loadingOlder=\(viewModel.state.isLoadingOlder) hasMoreOlder=\(viewModel.state.hasMoreOlder)"
        )
      }
      .onChange(of: scenePhase) { phase in
        guard phase == .active else {
          applicationDidBecomeInactive()
          return
        }
        // scenePhase and UIApplication notifications are delivered in an
        // unspecified order. Recheck on the next run loop so the active state
        // cannot remain false after returning from the background.
        DispatchQueue.main.async {
          isApplicationActive = viewModel.config.isApplicationActiveProvider()
          updatePageVisibility()
        }
      }
      .onChange(of: viewModel.state.teamLifecycleAlert) { alert in
        guard isCurrentPresentation, alert?.requiresUserConfirmation == false else {
          return
        }
        let teamId = alert?.teamId
        viewModel.closeTeamLifecycleRouteIfNeeded()
        if let teamId {
          notifyTeamLifecycleExitIfNeeded(teamId: teamId)
        }
      }
  }

  private var chatPresentationContent: some View {
    chatChromeContent
      .neCommonTransientOverlay(
        viewModel.state.toast?.presentationTarget == nil ? viewModel.state.toast : nil,
        placement: .top,
        topPadding: 52,
        onDismiss: { viewModel.consumeToast($0) }
      ) { toast in
        ChatToastView(toast: toast, token: token)
      }
      .neCommonConfirmationDialog(
        viewModel.presentationOwner == nil ? pendingConfirmationDialogState : nil,
        onAction: handlePendingConfirmationDialogAction,
        onDismiss: {
          guard viewModel.presentationOwner == nil else { return }
          viewModel.dismissPendingAction()
        }
      )
      .background {
        if let owner = viewModel.presentationOwner,
           presentationOwner == nil || presentationOwner == owner {
          ChatOwnedPendingConfirmationView.forViewModel(viewModel, owner: owner)
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .id(owner.occurrenceID)
        }
      }
      .neCommonConfirmationDialog(
        teamLifecycleDialogState,
        onAction: handleTeamLifecycleDialogAction,
        onDismiss: {}
      )
      .overlay {
        botSubSessionDialogOverlay
      }
      .background { ownedBotSubSessionWindowOverlay }
      .overlay { if usesOwnedBotWindow { ownedBotSourceToastOverlay } }
      .modifier(ChatCompatibleNavigationDestinationModifier(item: pushedRouteItemBinding) { route in
        routeDestination(route.route, receiptSource: route.receiptSource,
                         settingLifetime: route.settingLifetime)
          .neAdaptiveNavigationPage(childNavigationContext)
          .neAdaptivePageLifecycleScope(nil)
          .id(route.id)
          .environment(\.neChatChildRouteBackAction, childRouteBackAction(for: route))
          .onAppear {
            // Match UIKit viewWillDisappear even when a custom destination keeps
            // the parent SwiftUI chat view mounted in the navigation stack.
            viewModel.setPageVisible(false)
          }
      }
      )
      .fullScreenCover(item: presentedMediaPreviewBinding) { item in
        ChatMediaPreviewView(
          preview: item.preview,
          token: token,
          onSaveImage: viewModel.config.mediaImageSaveHandler
        )
        .ignoresSafeArea()
      }
      .onChange(of: currentRoutePresentation?.id) { _ in
        syncRoutePresentation()
      }
      .onChange(of: viewModel.state.topic?.isRemoved) { isRemoved in
        guard isCurrentPresentation, isRemoved == true, !didHandleBotSubSessionRemoval else {
          return
        }
        didHandleBotSubSessionRemoval = true
        botDialogActivationID = UUID()
        isBotSubSessionActionSheetPresented = false
        isBotSubSessionRenamePresented = false
        isBotSubSessionDeletePresented = false
        shouldPresentBotSubSessionActionSheetAfterKeyboardDismissal = false
        if let chatRouteBackAction {
          chatRouteBackAction()
        } else {
          dismiss()
        }
        DispatchQueue.main.async {
          guard isCurrentPresentation else { return }
          onBotSubSessionRemoved?()
        }
      }
      .onReceive(NotificationCenter.default.publisher(for: Self.keyboardWillShowNotification)) { notification in
        isKeyboardVisible = true
        keyboardTopInWindow = Self.keyboardTop(from: notification)
        scheduleKeyboardAdjustment()
        syncTimelineForKeyboardAppearance(notification)
      }
      .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { notification in
        keyboardTopInWindow = Self.keyboardTop(from: notification)
        scheduleKeyboardAdjustment()
      }
      .onReceive(NotificationCenter.default.publisher(for: Self.keyboardWillHideNotification)) { _ in
        isKeyboardVisible = false
        keyboardTopInWindow = nil
        keyboardAdjustmentGeneration &+= 1
        keyboardAdjustment = 0
      }
      .onReceive(NotificationCenter.default.publisher(for: Self.applicationWillResignActiveNotification)) { _ in
        applicationDidBecomeInactive()
      }
      .onReceive(NotificationCenter.default.publisher(for: Self.applicationDidEnterBackgroundNotification)) { _ in
        applicationDidBecomeInactive()
      }
      .onReceive(NotificationCenter.default.publisher(for: Self.applicationDidBecomeActiveNotification)) { _ in
        isApplicationActive = viewModel.config.isApplicationActiveProvider()
        updatePageVisibility()
      }
      .onReceive(NotificationCenter.default.publisher(for: Self.keyboardDidHideNotification)) { _ in
        isKeyboardVisible = false
        resumeRoutePresentationAfterKeyboardDismissal()
        viewModel.inputAreaDidContract()
        presentPendingBotSubSessionActionSheetIfNeeded()
      }
      .onChange(of: viewModel.timelineScrollTarget?.id) { targetId in
        let target = viewModel.timelineScrollTarget
        NEChatSwiftUILogger.log(
          "chatAction scrollTarget viewChanged id=\(targetId ?? "nil") messageId=\(target?.messageId ?? "nil") anchor=\(target?.anchor.rawValue ?? "nil") reason=\(target?.reason.rawValue ?? "nil") ageMs=\(target?.ageMilliseconds.description ?? "nil") state=\(viewModel.state.timelineScrollTarget?.id ?? "nil") rows=\(viewModel.state.rows.count) last=\(viewModel.state.rows.last?.id ?? "nil") indicator=\(viewModel.state.newMessageIndicator?.count.description ?? "nil")"
        )
      }
  }

  @ViewBuilder
  private var voiceRecordingOverlay: some View {
    if token.styleMode == .fun,
       viewModel.state.input.recording.isActive {
      FunVoiceRecordingOverlay(
        state: viewModel.state.input.recording,
        token: token
      )
      .ignoresSafeArea()
      .allowsHitTesting(false)
    }
  }

  private var header: some View {
    NECommonNavigationBarView(
      title: "",
      backAction: {
        // 键盘/输入态是聊天页内部的临时状态：先收起键盘，不要直接退出聊天
        // 落到空白占位。Swift 的聊天页在退出前会结束编辑；这里把顺序显式化。
        if usesAdaptiveContainer, isKeyboardVisible || isInputFocused {
          viewModel.dismissInputKeyboard()
          isInputFocused = false
          return
        }
        if let chatRouteBackAction {
          chatRouteBackAction()
        } else {
          dismiss()
        }
      },
      trailingAction: titleBarRightAction,
      onTrailingAction: viewModel.state.multiSelect != nil
        ? { viewModel.clearSelection() }
        : (viewModel.config.shouldShowTitleBarRightAction
          ? {
            if viewModel.isBotSubSession {
              guard viewModel.canManageCurrentBotSubSession else {
                return
              }
              presentBotSubSessionActionSheet()
            } else {
              viewModel.performTitleBarRightAction()
            }
          }
          : nil),
      backgroundColor: token.navigationBackground,
      separatorColor: token.dividerColor,
      showsSeparator: true,
      titleTruncationMode: .middle
    )
    .neCommonTheme(NEChatCommonPresentation.commonTheme(for: token))
    .overlay(alignment: .top) {
      HStack(spacing: 4) {
        Text(chatTitle)
          .font(.system(size: 17, weight: .semibold))
          .foregroundColor(token.incomingTextColor)
          .lineLimit(1)
          .truncationMode(.middle)
        if isEarpieceMode {
          Image("op_earpiece", bundle: NEChatUIKitSwiftUIBundle.bundle)
            .renderingMode(.original)
            .resizable()
            .scaledToFit()
            .frame(width: 16, height: 16)
            .accessibilityLabel(NEChatUIKitSwiftUIBundle.localized("operation_earpiece", value: "Earpiece"))
        }
      }
      .frame(maxWidth: .infinity)
      .frame(height: 44)
      .padding(.horizontal, 72)
      .allowsHitTesting(false)
    }
  }

  private var isEarpieceMode: Bool {
    !SettingRepo.shared.getHandsetMode()
  }

  private var chatTitle: String {
    guard let p2pPresenceSubtitle else {
      return viewModel.title
    }
    if viewModel.state.p2pPresence.isTyping {
      return p2pPresenceSubtitle
    }
    return viewModel.title + p2pPresenceSubtitle
  }

  private var titleBarRightAction: NECommonNavigationAction? {
    if viewModel.state.multiSelect != nil {
      return NECommonNavigationAction(
        id: "chatMultiSelectCancel",
        title: NEChatUIKitSwiftUIBundle.localized("cancel", value: "Cancel")
      )
    }
    guard viewModel.config.shouldShowTitleBarRightAction else {
      return nil
    }
    if viewModel.isBotSubSession,
       !viewModel.canManageCurrentBotSubSession {
      return nil
    }

    if let imageName = viewModel.config.titleBarRightImageName {
      return NECommonNavigationAction(
        id: "chatTitleRight",
        title: NEChatUIKitSwiftUIBundle.localized("chat_more", value: "More"),
        imageName: imageName,
        imageBundle: NEChatUIKitSwiftUIBundle.bundle,
        imageSize: CGSize(width: 24, height: 24)
      )
    }

    return NECommonNavigationAction(
      id: "chatTitleRight",
      title: NEChatUIKitSwiftUIBundle.localized("chat_more", value: "More"),
      systemImage: viewModel.config.titleBarRightSystemImageName,
      imageSize: CGSize(width: 20, height: 20)
    )
  }

  private var p2pPresenceSubtitle: String? {
    guard viewModel.context.kind == .p2p,
          viewModel.config.isP2PPresenceEnabled else {
      return nil
    }
    if viewModel.state.p2pPresence.isTyping {
      return NEChatUIKitSwiftUIBundle.localized("editing", value: "Typing")
    }
    let accountId = viewModel.context.sessionId ??
      V2NIMConversationIdUtil.conversationTargetId(viewModel.context.conversationId)
    guard IMKitConfigCenter.shared.enableOnlineStatus,
          let accountId,
          !NEAIUserManager.shared.isAIUser(accountId) else {
      return nil
    }
    return viewModel.state.p2pPresence.isOnline
      ? NEChatUIKitSwiftUIBundle.localized("p2p_chat_online", value: "(Online)")
      : NEChatUIKitSwiftUIBundle.localized("p2p_chat_offline", value: "(Offline)")
  }

  @ViewBuilder
  private var content: some View {
    switch viewModel.state.phase {
    case .empty:
      VStack(spacing: 0) {
        chatStatusBanners
        if viewModel.shouldShowBotSubSessionGuide {
          BotSubSessionChatGuideView(title: viewModel.botSubSessionGuideTitle, token: token)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }
    case .loading:
      NEChatCommonPresentation.loadingView(token: token)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    case .failed(_), .refreshing, .loadingMore, .loaded, .idle:
      // A failed history request must never replace the chat surface with an
      // error page. Keep the current timeline visible and let the view model
      // retry/recover through its normal lifecycle and toast handling.
      ZStack(alignment: .bottomTrailing) {
        VStack(spacing: 0) {
          chatStatusBanners

          if let topMessage = viewModel.state.topMessage {
            TopPinnedMessageBanner(state: topMessage, token: token) {
              NEChatSwiftUILogger.log(
                "chatAction topBanner buttonTap id=\(topMessage.id) source=\(topMessage.source) rowId=\(topMessage.row?.id ?? "nil") rowServerId=\(topMessage.row?.serverId ?? "nil")"
              )
              viewModel.focusTopMessage()
            } onClose: {
              viewModel.closeTopMessage()
            }
          }

          ChatTimelineView(
              rows: viewModel.state.rows,
              isLoadingOlder: viewModel.state.isLoadingOlder,
              isLoadingNewer: viewModel.state.isLoadingNewer,
              hasMoreOlder: viewModel.state.hasMoreOlder,
              hasMoreNewer: viewModel.state.hasMoreNewer,
              isOlderPaginationSuspended: viewModel.isOlderPaginationSuspendedForNetworkBreak,
              isMultiSelecting: viewModel.state.multiSelect != nil,
              isActive: isTimelineActive,
              visibilityMeasurementGeneration: timelineVisibilityMeasurementGeneration,
              diagnosticConversationId: viewModel.context.conversationId,
              scrollTarget: viewModel.timelineScrollTarget,
              isScrollTargetCurrent: { target in
                guard let current = viewModel.timelineScrollTarget else {
                  return false
                }
                return current.id == target.id
              },
              keepsBottomPinned: viewModel.state.keepsTimelineBottomPinned,
              operationMenu: viewModel.state.operationMenu,
              token: token,
              shouldShowAvatar: { row in
                viewModel.config.shouldShowAvatar(row, viewModel.context)
              },
              shouldShowSenderName: { row in
                viewModel.config.shouldShowSenderName(row, viewModel.context)
              },
              customMessageContent: { row in
                viewModel.config.messageContentProvider?(
                  customMessageContext(for: row)
                )
              },
              customMessageLayout: { row in
                defaultCustomMessageLayout(for: row)
              },
              canLoadOlder: { viewModel.canLoadOlderMessages },
              onLoadNewer: { viewModel.loadNewerMessages() },
              onLatestRowVisibilityChange: { viewModel.updateLatestTimelineRowVisibility($0) },
              onBottomVisibilityChange: { viewModel.updateTimelineBottomVisibility($0) },
              onScrollInteraction: {
                viewModel.timelineUserDidInteract()
                viewModel.timelineInteractionWillDismissInput()
                viewModel.dismissInputKeyboard()
                viewModel.dismissOperations()
              },
              onScrollTargetConsumed: { targetId in
                let didCompleteRouteTimelineRestore = viewModel.consumeTimelineScrollTarget(id: targetId)
                if didCompleteRouteTimelineRestore {
                  requestFreshVisibleTimelineMeasurement()
                }
              },
              onSelect: { viewModel.toggleSelection(presentationID: $0.uiID) },
              onAvatarTap: { viewModel.handleAvatarTap($0) },
              onAvatarLongPress: { viewModel.handleAvatarLongPress($0) },
              onTap: { row in
                if !viewModel.handleMessageInteraction(.messageTap, row: row) {
                  viewModel.handleMessageTap(row)
                }
              },
              onAIStreamAction: { action, row in
                viewModel.performAIStreamAction(action, presentationID: row.uiID)
              },
              onReedit: { row in
                viewModel.reeditMessage(row)
              },
              onReplyTap: { row in
                viewModel.focusReply(for: row)
              },
              onOpenURL: { url, displayText, source, row in
                guard viewModel.state.multiSelect == nil else {
                  return
                }
                viewModel.handleURLInteraction(
                  url,
                  displayText: displayText,
                  source: source,
                  message: row
                )
              },
              onReadReceiptTap: { row in
                if !viewModel.handleMessageInteraction(.readReceipt, row: row) {
                  viewModel.openReadReceipt(row: row)
                }
              },
              onResendTap: { row in
                viewModel.retryFailedMessage(row)
              }
            ) { row in
              if !viewModel.handleMessageInteraction(.messageLongPress, row: row) {
                viewModel.showOperations(for: row)
              }
            } onTextSelectionChange: { row, selectedText, isFullSelection in
                viewModel.updateTextSelection(
                  selectedText,
                  isFullSelection: isFullSelection,
                  forPresentationID: row.uiID
                )
              } onOperationDismiss: {
                guard isCurrentPresentation, isTimelineActive else { return }
                viewModel.dismissOperations()
              }
          .timelinePresentationEvents(handleTimelinePresentationEvent)
          .dismissOperationsOnAdaptiveWidthChange(
            presentationOwner != nil && isCurrentPresentation && navigationContext?.isEnabled == true)
          .id(viewModel.state.timelinePresentationGeneration)
        }

        if viewModel.state.multiSelect == nil,
           let indicator = viewModel.state.newMessageIndicator,
           indicator.count >= 0 {
          NewMessageIndicatorView(state: indicator, token: token) {
            NEChatSwiftUILogger.log(
              "chatAction jumpDown buttonTap count=\(indicator.count) first=\(indicator.firstMessageId ?? "nil") requiresReload=\(indicator.requiresLatestReload) currentTarget=\(viewModel.timelineScrollTarget?.id ?? "nil") currentReason=\(viewModel.timelineScrollTarget?.reason.rawValue ?? "nil") targetAgeMs=\(viewModel.timelineScrollTarget?.ageMilliseconds.description ?? "nil") rows=\(viewModel.state.rows.count) last=\(viewModel.state.rows.last?.id ?? "nil")"
            )
            viewModel.clearNewMessageIndicator()
          }
          .padding(.trailing, indicator.count > 0 ? -16 : 16)
          .padding(.bottom, newMessageIndicatorBottomPadding)
        }

      }
    @unknown default:
      Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  private func handleTimelinePresentationEvent(_ event: ChatTimelinePresentationEvent) {
    switch event {
    case let .loadOlder(anchorID): viewModel.loadOlderPresentationMessages(visibleAnchorId: anchorID)
    case let .visibleAnchor(id): viewModel.updateVisiblePresentationAnchor(id)
    case let .visibleRows(ids): viewModel.updateVisiblePresentationRows(ids)
    case let .operation(operation, id): viewModel.performOperation(operation, presentationID: id)
    }
  }

  private var pendingConfirmationDialogState: NECommonDialogState? {
    viewModel.state.pendingConfirmation.map(ChatPendingConfirmationDialog.make(for:))
  }

  private var teamLifecycleDialogState: NECommonDialogState? {
    // Match UIKit: only the currently visible route owns system alert presentation.
    // Keep the lifecycle state pending while a child page handles the same event.
    guard pushedRoute == nil else {
      return nil
    }
    guard let alert = viewModel.state.teamLifecycleAlert else {
      return nil
    }
    guard alert.requiresUserConfirmation else {
      return nil
    }

    return NECommonDialogState(
      id: alert.id,
      title: alert.message,
      presentationStyle: .alert,
      actions: [
        NECommonDialogAction(
          id: "confirm",
          title: NEChatUIKitSwiftUIBundle.localized("sure", value: "OK"),
          role: .normal
        ),
      ]
    )
  }

  private func handlePendingConfirmationDialogAction(_ action: NECommonDialogAction) {
    switch action.id {
    case "confirm":
      viewModel.confirmPendingAction()
    default:
      viewModel.dismissPendingAction()
    }
  }

  private func handleTeamLifecycleDialogAction(_ action: NECommonDialogAction) {
    guard action.id == "confirm" else {
      return
    }
    confirmTeamLifecycleAndDismiss()
  }

  @ViewBuilder
  private var botSubSessionDialogOverlay: some View {
    if isBotSubSessionActionSheetPresented,
       viewModel.canManageCurrentBotSubSession {
      if usesOwnedBotWindow {
        ownedBotSubSessionActionSheet.ignoresSafeArea()
      } else {
      BotSubSessionChatActionSheet(
        title: viewModel.title,
        token: token,
        onCancel: {
          isBotSubSessionActionSheetPresented = false
        },
        onRename: {
          viewModel.dismissInputForOperationMenu()
          resignCurrentFirstResponder()
          botSubSessionRenameText = viewModel.title
          isBotSubSessionActionSheetPresented = false
          isBotSubSessionRenamePresented = true
        },
        onDelete: {
          isBotSubSessionActionSheetPresented = false
          isBotSubSessionDeletePresented = true
        }
      )
      .ignoresSafeArea()
      }
    } else if !usesOwnedBotWindow, isBotSubSessionRenamePresented,
              viewModel.canManageCurrentBotSubSession {
      BotSubSessionChatRenameDialog(
        name: $botSubSessionRenameText,
        isSaving: isBotSubSessionOperationInFlight,
        token: token,
        onCancel: {
          isBotSubSessionRenamePresented = false
        },
        onSave: saveBotSubSessionName
      )
      .ignoresSafeArea()
    } else if !usesOwnedBotWindow, isBotSubSessionDeletePresented,
              viewModel.canManageCurrentBotSubSession {
      BotSubSessionChatDeleteDialog(
        title: NEChatUIKitSwiftUIBundle.localized("bot_sub_session_delete_title", value: "Topic deletion"),
        message: String(
          format: NEChatUIKitSwiftUIBundle.localized("bot_sub_session_delete_topic", value: "Delete topic \"%@\"?"),
          viewModel.title
        ),
        isDeleting: isBotSubSessionOperationInFlight,
        token: token,
        onCancel: {
          isBotSubSessionDeletePresented = false
        },
        onDelete: deleteBotSubSession
      )
      .ignoresSafeArea()
    }
  }

  private func deleteBotSubSession() {
    Self.executeBotSubSessionDelete(viewModel: viewModel,
      operation: $isBotSubSessionOperationInFlight, presented: $isBotSubSessionDeletePresented)
  }

  private func presentBotSubSessionActionSheet() {
    if usesOwnedBotWindow {
      guard let vm = makeOwnedBotDialogReader()() else { return }
      consumeOwnedBotToastForCurrentActivation()
      let activation = UUID()
      botDialogActivationID = activation
      botSubSessionRenameText = vm.title
      vm.dismissInputForOperationMenu()
      isInputFocused = false
      guard isKeyboardVisible else {
        let readCurrent = makeOwnedBotDialogReader(activation: activation)
        let presented = $isBotSubSessionActionSheetPresented
        DispatchQueue.main.async {
          guard readCurrent() != nil else { return }
          presented.wrappedValue = true
        }
        return
      }
      shouldPresentBotSubSessionActionSheetAfterKeyboardDismissal = true
      return
    }
    botSubSessionRenameText = viewModel.title
    viewModel.dismissInputForOperationMenu()
    guard isKeyboardVisible else {
      DispatchQueue.main.async {
        guard viewModel.canManageCurrentBotSubSession else {
          return
        }
        isBotSubSessionActionSheetPresented = true
      }
      return
    }
    shouldPresentBotSubSessionActionSheetAfterKeyboardDismissal = true
  }

  private func presentPendingBotSubSessionActionSheetIfNeeded() {
    guard shouldPresentBotSubSessionActionSheetAfterKeyboardDismissal else {
      return
    }
    shouldPresentBotSubSessionActionSheetAfterKeyboardDismissal = false
    if usesOwnedBotWindow {
      guard makeOwnedBotDialogReader(activation: botDialogActivationID)() != nil else { return }
      isBotSubSessionActionSheetPresented = true
      return
    }
    guard viewModel.canManageCurrentBotSubSession else {
      return
    }
    isBotSubSessionActionSheetPresented = true
  }

  private func saveBotSubSessionName() {
    Self.executeBotSubSessionRename(viewModel: viewModel, name: $botSubSessionRenameText,
      operation: $isBotSubSessionOperationInFlight, presented: $isBotSubSessionRenamePresented)
  }

  // MARK: Current-window bot dialog projection

  private func consumeOwnedBotToastForCurrentActivation() {
    guard let value = viewModel.state.toast,
          value.presentationTarget?.origin.continuationEpoch == botDialogActivationID,
          value.presentationTarget?.origin.sourceOccurrenceID == presentationOwner?.occurrenceID else { return }
    viewModel.consumeToast(value)
  }

  private func withdrawOwnedBotDialogRequests() {
    guard usesOwnedBotWindow else { return }
    consumeOwnedBotToastForCurrentActivation()
    botDialogActivationID = UUID()
    shouldPresentBotSubSessionActionSheetAfterKeyboardDismissal = false
    isBotSubSessionActionSheetPresented = false
    isBotSubSessionRenamePresented = false
    isBotSubSessionDeletePresented = false
  }

  private var usesOwnedBotWindow: Bool {
    presentationOwner != nil || viewModel.presentationOwner != nil
  }

  private enum BotDialogKind { case actions, rename, delete }

  /// Original bindings and VM remain authority for both render/result and action reads.
  /// Inactive only rejects new actions; it does not revoke the original modal/result.
  @MainActor
  private func makeOwnedBotDialogReader(activation: UUID? = nil,
      kind: BotDialogKind? = nil, requiresActiveAction: Bool = true)
    -> @MainActor () -> ChatSessionViewModel? {
    let vm = viewModel, owner = presentationOwner, contextID = viewModel.context.id
    let currentDetail = ownedActions?.isCurrentDetailPage
    let actualActivation = $botDialogActivationID
    let mounted = $isTimelineReady, active = $isApplicationActive
    let pushed = $pushedRoute, media = $presentedMediaPreview
    let awaiting = $routeAwaitingKeyboardDismissal
    let actions = $isBotSubSessionActionSheetPresented
    let rename = $isBotSubSessionRenamePresented, delete = $isBotSubSessionDeletePresented
    return { [weak vm, actualActivation, mounted, active, pushed, media, awaiting,
              actions, rename, delete] in
      guard let vm, let owner, vm.presentationOwner == owner, !vm.isPresentationEnded,
            vm.context.id == contextID, currentDetail?() == true, mounted.wrappedValue,
            pushed.wrappedValue == nil, media.wrappedValue == nil,
            awaiting.wrappedValue == nil, vm.state.route.currentRoute == nil,
            let visibility = vm.presentationVisibility(owner: owner), visibility.shellVisible,
            vm.canManageCurrentBotSubSession else { return nil }
      if requiresActiveAction {
        guard active.wrappedValue, visibility.contentVisible, visibility.isInteractive else { return nil }
      }
      if let activation, actualActivation.wrappedValue != activation { return nil }
      switch kind {
      case .actions?: guard actions.wrappedValue else { return nil }
      case .rename?: guard rename.wrappedValue else { return nil }
      case .delete?: guard delete.wrappedValue else { return nil }
      case nil: break
      }
      return vm
    }
  }

  private var ownedBotSubSessionActionSheet: some View {
    let activation = botDialogActivationID
    let readCurrent = makeOwnedBotDialogReader(activation: activation, kind: .actions)
    let actualActivation = $botDialogActivationID
    let actions = $isBotSubSessionActionSheetPresented
    let rename = $isBotSubSessionRenamePresented, delete = $isBotSubSessionDeletePresented
    let name = $botSubSessionRenameText, input = $isInputFocused
    return BotSubSessionChatActionSheet(title: viewModel.title, token: token,
      onCancel: {
        guard let vm = readCurrent() else { return }
        Self.consumeOwnedBotToast(vm, activation: activation)
        actions.wrappedValue = false
        actualActivation.wrappedValue = UUID()
      }, onRename: {
        guard let vm = readCurrent() else { return }
        Self.consumeOwnedBotToast(vm, activation: activation)
        vm.dismissInputForOperationMenu()
        input.wrappedValue = false
        name.wrappedValue = vm.title
        actions.wrappedValue = false
        actualActivation.wrappedValue = UUID()
        rename.wrappedValue = true
      }, onDelete: {
        guard let vm = readCurrent() else { return }
        Self.consumeOwnedBotToast(vm, activation: activation)
        actions.wrappedValue = false
        actualActivation.wrappedValue = UUID()
        delete.wrappedValue = true
      })
  }

  @ViewBuilder
  private var ownedBotSubSessionWindowOverlay: some View {
    if usesOwnedBotWindow, let owner = presentationOwner,
       let presentationID = windowOverlayPresentationID,
       presentationID == owner.occurrenceID,
       makeOwnedBotDialogReader(requiresActiveAction: false)() != nil {
      let activation = botDialogActivationID
      let origin = ChatToastOrigin(dialogOccurrenceID: activation,
        sourceOccurrenceID: owner.occurrenceID, continuationEpoch: activation)
      let actualActivation = $botDialogActivationID
      let originalName = $botSubSessionRenameText
      let rename = $isBotSubSessionRenamePresented, delete = $isBotSubSessionDeletePresented
      let operation = $isBotSubSessionOperationInFlight
      let weakVM = viewModel, theme = token
      if isBotSubSessionRenamePresented {
        let readAction = makeOwnedBotDialogReader(activation: activation, kind: .rename)
        let readResult = makeOwnedBotDialogReader(activation: activation, kind: .rename, requiresActiveAction: false)
        let ui = BotSubSessionWindowRequestUI(toastTarget: .window(origin), isCurrentSource: { readResult() != nil })
        let name = Binding<String>(get: { originalName.wrappedValue }, set: { value in
          guard readAction() != nil, value.count <= 20 else { return }
          originalName.wrappedValue = value
        })
        let toast = viewModel.state.toast.flatMap { $0.presentationTarget?.origin == origin ? $0 : nil }
        Color.clear.allowsHitTesting(false)
          .neCommonWindowOverlay(identity: .init(presentationID: presentationID,
            pageID: owner.occurrenceID, activationID: activation, kind: "bot.rename"),
            withdraw: { [weak weakVM] in
              guard let vm = weakVM, vm.presentationOwner == owner,
                    actualActivation.wrappedValue == activation, rename.wrappedValue else { return }
              Self.consumeOwnedBotToast(vm, activation: activation)
              rename.wrappedValue = false
              actualActivation.wrappedValue = UUID()
            }) { size in
              BotSubSessionWindowRenameDialog(name: name, origin: origin, toast: toast,
                token: theme, windowSize: size,
                onCancel: {
                  guard let vm = readAction() else { return }
                  Self.consumeOwnedBotToast(vm, activation: activation)
                  rename.wrappedValue = false
                  actualActivation.wrappedValue = UUID()
                }, onSave: {
                  guard let vm = readAction() else { return }
                  Self.executeBotSubSessionRename(viewModel: vm, name: originalName,
                    operation: operation, presented: rename, windowUI: ui,
                    didDismissWindow: {
                      if actualActivation.wrappedValue == activation { actualActivation.wrappedValue = UUID() }
                    })
                }, onDismissToast: { [weak weakVM] value in
                  guard value.presentationTarget?.origin == origin else { return }
                  weakVM?.consumeToast(value)
                })
            }
      } else if isBotSubSessionDeletePresented {
        let readAction = makeOwnedBotDialogReader(activation: activation, kind: .delete)
        // Bool becomes false on commit; the original activation is the continuation.
        let readResult = makeOwnedBotDialogReader(activation: activation, requiresActiveAction: false)
        let ui = BotSubSessionWindowRequestUI(
          toastTarget: .sourceCenter(origin, endsRenameFocus: false), isCurrentSource: { readResult() != nil })
        let message = String(format: NEChatUIKitSwiftUIBundle.localized("bot_sub_session_delete_topic", value: "Delete topic \"%@\"?"), viewModel.title)
        Color.clear.allowsHitTesting(false)
          .neCommonWindowOverlay(identity: .init(presentationID: presentationID,
            pageID: owner.occurrenceID, activationID: activation, kind: "bot.delete"),
            withdraw: { [weak weakVM] in
              guard let vm = weakVM, vm.presentationOwner == owner,
                    actualActivation.wrappedValue == activation, delete.wrappedValue else { return }
              Self.consumeOwnedBotToast(vm, activation: activation)
              delete.wrappedValue = false
              actualActivation.wrappedValue = UUID()
            }) { size in
              BotSubSessionWindowDeleteDialog(
                title: NEChatUIKitSwiftUIBundle.localized("bot_sub_session_delete_title", value: "Topic deletion"),
                message: message, token: theme, windowSize: size,
                onCancel: {
                  guard let vm = readAction() else { return }
                  Self.consumeOwnedBotToast(vm, activation: activation)
                  delete.wrappedValue = false
                  actualActivation.wrappedValue = UUID()
                }, onDelete: {
                  guard let vm = readAction() else { return }
                  Self.executeBotSubSessionDelete(viewModel: vm, operation: operation,
                    presented: delete, windowUI: ui, withdrawWindow: { [weak weakVM] in
                      guard let vm = weakVM, actualActivation.wrappedValue == activation,
                            delete.wrappedValue else { return }
                      Self.consumeOwnedBotToast(vm, activation: activation)
                      delete.wrappedValue = false
                      // Commit retains activation for this result; a new request revokes it.
                    })
                })
            }
      }
    }
  }

  private var ownedBotSourceToastOverlay: some View {
    let vm = viewModel, owner = presentationOwner
    let actualActivation = $botDialogActivationID, input = $isInputFocused
    let readCurrent = makeOwnedBotDialogReader(activation: botDialogActivationID, requiresActiveAction: false)
    let toast: ChatToastState? = {
      guard usesOwnedBotWindow, let owner, let value = vm.state.toast,
            case let .sourceCenter(origin, _)? = value.presentationTarget,
            origin.sourceOccurrenceID == owner.occurrenceID,
            origin.continuationEpoch == botDialogActivationID,
            readCurrent() != nil else { return nil }
      return value
    }()
    return BotSubSessionOwnedToastCanvas(toast: toast, onDismiss: { [weak vm] in vm?.consumeToast($0) })
      .onChange(of: toast?.id) { [weak vm] id in
        guard let vm, let value = vm.state.toast, value.id == id,
              case let .sourceCenter(origin, _)? = value.presentationTarget,
              origin.sourceOccurrenceID == owner?.occurrenceID,
              actualActivation.wrappedValue == origin.continuationEpoch, readCurrent() != nil else { return }
        // Original source showToast ends source editing, without touching a new dialog.
        input.wrappedValue = false
      }
  }

  private static func consumeOwnedBotToast(_ viewModel: ChatSessionViewModel, activation: UUID) {
    guard let value = viewModel.state.toast,
          value.presentationTarget?.origin.continuationEpoch == activation else { return }
    viewModel.consumeToast(value)
  }

  /// Single UI execution helper. Only a committed action retains its VM to completion.
  private static func executeBotSubSessionDelete(viewModel: ChatSessionViewModel,
      operation: Binding<Bool>, presented: Binding<Bool>,
      windowUI: BotSubSessionWindowRequestUI? = nil,
      withdrawWindow: (@MainActor () -> Void)? = nil) {
    guard !operation.wrappedValue else { return }
    operation.wrappedValue = true
    if let windowUI, let withdrawWindow {
      let accepted = viewModel.removeWindowBotSubSession(ui: windowUI,
        withdraw: withdrawWindow, completion: { [viewModel] _ in
          withExtendedLifetime(viewModel) { operation.wrappedValue = false }
        })
      if !accepted { operation.wrappedValue = false }
    } else {
      viewModel.removeCurrentBotSubSession { [viewModel] error in
        withExtendedLifetime(viewModel) {
          operation.wrappedValue = false
          if error == nil { presented.wrappedValue = false }
        }
      }
    }
  }

  private static func executeBotSubSessionRename(viewModel: ChatSessionViewModel,
      name: Binding<String>, operation: Binding<Bool>, presented: Binding<Bool>,
      windowUI: BotSubSessionWindowRequestUI? = nil,
      didDismissWindow: (@MainActor () -> Void)? = nil) {
    let trimmedName = name.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedName.isEmpty else {
      if let windowUI { viewModel.showWindowBotRenameValidation(windowUI) }
      return
    }
    guard !operation.wrappedValue else { return }
    operation.wrappedValue = true
    let completion: (NSError?) -> Void = { [viewModel] error in
      withExtendedLifetime(viewModel) {
        operation.wrappedValue = false
        if let windowUI {
          guard windowUI.isCurrentSource() else { return }
          if error == nil {
            Self.consumeOwnedBotToast(viewModel, activation: windowUI.origin.continuationEpoch)
            presented.wrappedValue = false
            didDismissWindow?()
          }
        } else if error == nil { presented.wrappedValue = false }
      }
    }
    if let windowUI {
      let accepted = viewModel.updateWindowBotSubSessionName(trimmedName, ui: windowUI, completion: completion)
      if !accepted { operation.wrappedValue = false }
    } else {
      viewModel.updateCurrentBotSubSessionName(trimmedName, completion: completion)
    }
  }

  private func confirmTeamLifecycleAndDismiss() {
    guard let alert = viewModel.state.teamLifecycleAlert else {
      return
    }
    viewModel.confirmTeamLifecycleAlert()
    notifyTeamLifecycleExitIfNeeded(teamId: alert.teamId)
  }

  private struct PushedRoutePresentation: Identifiable, Hashable {
    let route: NEChatSwiftUIRoute
    let receiptSource: ChatReadReceiptPresentationSource?
    var settingLifetime: P2PSettingPageLifetime?

    init(route: NEChatSwiftUIRoute, receiptSource: ChatReadReceiptPresentationSource?) {
      self.route = route
      if case .readReceipt = route { self.receiptSource = receiptSource }
      else { self.receiptSource = nil }
    }

    var id: String {
      if let receiptSource { return "readReceipt:\(receiptSource.token.uuidString)" }
      if case let .mediaPreview(preview) = route {
        return "mediaPreview:\(preview.kind.rawValue):\(preview.uiID)"
      }
      return route.id
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
      lhs.route == rhs.route && lhs.receiptSource == rhs.receiptSource
    }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
  }

  private struct AwaitingKeyboardRoutePresentation {
    let presentation: PushedRoutePresentation
    let generation: Int
  }

  private var currentRoutePresentation: PushedRoutePresentation? {
    let state = viewModel.state.route
    return state.currentRoute.map {
      PushedRoutePresentation(route: $0, receiptSource: state.readReceiptPresentationSource)
    }
  }

  private var pushedRouteItemBinding: Binding<PushedRoutePresentation?> {
    let expectedID = pushedRoute?.id
    return Binding(
      // 自适应列内文本预览由覆盖页承担，不再进入导航栈。
      get: { adaptiveTextPreviewPresentation == nil ? pushedRoute : nil },
      set: { nextRoute in
        if let nextRoute {
          guard currentRoutePresentation?.id == nextRoute.id else { return }
          replacePushedRoute(nextRoute)
        } else if adaptiveTextPreviewPresentation != nil {
          // The column overlay never pushed a destination; the system's
          // withdrawal of the absent stack entry must not close the preview.
        } else if pushedRoute?.id == expectedID, currentRoutePresentation?.id == expectedID {
          handleSystemPushedRouteDismissal()
        }
      }
    )
  }

  private var adaptiveTextPreviewPresentation: PushedRoutePresentation? {
    guard columnOverlayCenter != nil, let pushedRoute,
          case .textPreview = pushedRoute.route else { return nil }
    return pushedRoute
  }

  private struct PresentedMediaPreviewItem: Identifiable {
    let preview: ChatMediaPreviewState
    var id: String { preview.uiID }
  }

  private var presentedMediaPreviewBinding: Binding<PresentedMediaPreviewItem?> {
    let expectedID = presentedMediaPreview?.uiID
    return Binding(
      get: { presentedMediaPreview.map(PresentedMediaPreviewItem.init(preview:)) },
      set: { next in
        if let next {
          presentedMediaPreview = next.preview
        } else if presentedMediaPreview?.uiID == expectedID {
          handlePresentedMediaPreviewDismissal()
        }
      }
    )
  }

  private func handlePresentedMediaPreviewDismissal() {
    guard isCurrentPresentation else { revokeOwnedPresentation(); return }
    guard presentedMediaPreview != nil else {
      return
    }
    viewModel.restoreTimelinePositionAfterRouteReturnIfNeeded()
    presentedMediaPreview = nil
    viewModel.clearRoute()
  }

  private func handleSystemPushedRouteDismissal() {
    guard isCurrentPresentation else { revokeOwnedPresentation(); return }
    guard let closingRoute = pushedRoute else {
      return
    }
    let shouldRestoreTimeline = shouldRestoreTimelinePosition(after: closingRoute.route)
    if shouldRestoreTimeline {
      viewModel.restoreTimelinePositionAfterRouteReturnIfNeeded()
    } else {
      viewModel.discardTimelinePositionRestore()
    }
    viewModel.refreshContactDisplayAfterUserProfileReturnIfNeeded(closingRoute.route)
    replacePushedRoute(nil)
    viewModel.clearRoute()
  }

  private func syncRoutePresentation() {
    guard isCurrentPresentation else { revokeOwnedPresentation(); return }
    routePresentationGeneration += 1
    let generation = routePresentationGeneration
    guard let route = currentRoutePresentation else {
      routeAwaitingKeyboardDismissal = nil
      let returningRoute = pushedRoute
      let shouldRestoreTimeline = returningRoute.map { shouldRestoreTimelinePosition(after: $0.route) } ?? false
      if returningRoute != nil {
        if shouldRestoreTimeline {
          viewModel.restoreTimelinePositionAfterRouteReturnIfNeeded()
        } else {
          viewModel.discardTimelinePositionRestore()
        }
        if let returningRoute {
          viewModel.refreshContactDisplayAfterUserProfileReturnIfNeeded(returningRoute.route)
        }
      }
      replacePushedRoute(nil)
      updatePageVisibility()
      return
    }
    if pushedRoute == nil && presentedMediaPreview == nil {
      viewModel.captureTimelinePositionBeforeRoute()
    }
    viewModel.setPageVisible(false)
    dismissInputBeforePresentingRoute(route, generation: generation)
  }

  private func dismissInputBeforePresentingRoute(_ route: PushedRoutePresentation,
                                                 generation: Int) {
    let shouldAwaitKeyboardDismissal = isInputFocused || isKeyboardVisible
    routeAwaitingKeyboardDismissal = shouldAwaitKeyboardDismissal
      ? AwaitingKeyboardRoutePresentation(presentation: route, generation: generation) : nil
    viewModel.dismissInputKeyboard()
    guard shouldAwaitKeyboardDismissal else {
      scheduleRoutePresentationAfterInputSettles(route, generation: generation)
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
      guard routeAwaitingKeyboardDismissal?.generation == generation,
            routeAwaitingKeyboardDismissal?.presentation.id == route.id else {
        return
      }
      resumeRoutePresentationAfterKeyboardDismissal()
    }
  }

  private func resumeRoutePresentationAfterKeyboardDismissal() {
    guard let awaiting = routeAwaitingKeyboardDismissal else {
      return
    }
    guard isCurrentRoutePresentation(awaiting.presentation, generation: awaiting.generation) else {
      routeAwaitingKeyboardDismissal = nil
      return
    }
    routeAwaitingKeyboardDismissal = nil
    scheduleRoutePresentationAfterInputSettles(awaiting.presentation, generation: awaiting.generation)
  }

  private func scheduleRoutePresentationAfterInputSettles(_ route: PushedRoutePresentation,
                                                          generation: Int) {
    DispatchQueue.main.async {
      guard isCurrentRoutePresentation(route, generation: generation) else {
        return
      }
      DispatchQueue.main.async {
        guard isCurrentRoutePresentation(route, generation: generation) else {
          return
        }
        presentRoute(route)
      }
    }
  }

  private func isCurrentRoutePresentation(_ route: PushedRoutePresentation,
                                          generation: Int) -> Bool {
    isCurrentPresentation && routePresentationGeneration == generation &&
      currentRoutePresentation?.id == route.id
  }

  private func presentRoute(_ route: PushedRoutePresentation) {
    guard isCurrentPresentation else { return }
    if case let .mediaPreview(preview) = route.route,
       preview.kind == .image {
      replacePushedRoute(nil)
      presentedMediaPreview = preview
      viewModel.clearRoute()
      return
    }
    replacePushedRoute(route)
  }

  private var childNavigationContext: NEAdaptiveNavigationContext? {
    guard var context = navigationContext else { return nil }
    context.depth += 1
    context.isPresented = true
    return context
  }

  private func replacePushedRoute(_ next: PushedRoutePresentation?) {
    var accepted = next
    if let old = pushedRoute, let next, old.id == next.id {
      accepted?.settingLifetime = old.settingLifetime
    } else {
      pushedRoute?.settingLifetime?.retire()
      if let next, case let .userSetting(context) = next.route,
         let owner = presentationOwner, let ownedActions, let sourceActions,
         ownedActions.isCurrentDetailPage != nil {
        let vm = viewModel, actualRoute = $pushedRoute
        let routeID = next.id
        accepted?.settingLifetime = P2PSettingPageLifetime(
          viewModel: P2PSettingViewModel(context: context, config: vm.config,
            networkOperationGuard: { vm.state.clientRuntime.shouldShowNetworkWarning == false },
            onOpenTeamChat: { _ in }),
          actions: ownedActions, sourceActions: sourceActions,
          isCurrentPage: { [weak vm, actualRoute] occurrence in
            guard let vm, vm.presentationOwner == owner, !vm.isPresentationEnded,
                  vm.state.route.currentRoute?.id == routeID,
                  actualRoute.wrappedValue?.id == routeID,
                  actualRoute.wrappedValue?.settingLifetime?.occurrenceID == occurrence else { return false }
            return ownedActions.isCurrentDetailPage?() == true
          })
      }
    }
    pushedRoute = accepted
  }

  private var isTimelineActive: Bool {
    isTimelineReady && isTimelinePresentationActive
  }

  private var isTimelinePresentationActive: Bool {
    pushedRoute == nil &&
      presentedMediaPreview == nil &&
      isApplicationActive &&
      (presentationOwner == nil || (ownedPresentationVisibility?.shellVisible == true))
  }

  private var ownedPresentationVisibility: ChatPresentationVisibility? {
    guard let presentationOwner else { return nil }
    return viewModel.presentationVisibility(owner: presentationOwner)
  }

  private var isManagedInteractionAllowed: Bool {
    guard presentationOwner != nil else { return true }
    guard let visibility = ownedPresentationVisibility else { return false }
    return visibility.shellVisible && visibility.isInteractive
  }

  private var isLocalTimelineContentVisible: Bool {
    isTimelineReady && pushedRoute == nil && presentedMediaPreview == nil && isApplicationActive
  }

  private var isCurrentPresentation: Bool {
    guard let presentationOwner else { return true }
    return viewModel.presentationOwner == presentationOwner && !viewModel.isPresentationEnded
  }

  private func revokeOwnedPresentation() {
    guard presentationOwner != nil else { return }
    botDialogActivationID = UUID()
    if isTimelineReady || isInputFocused || isKeyboardVisible {
      viewModel.dismissInputKeyboard()
    }
    routePresentationGeneration += 1
    routeAwaitingKeyboardDismissal = nil
    shouldPresentBotSubSessionActionSheetAfterKeyboardDismissal = false
    isBotSubSessionActionSheetPresented = false
    isBotSubSessionRenamePresented = false
    isBotSubSessionDeletePresented = false
    isInputFocused = false
    isKeyboardVisible = false
    replacePushedRoute(nil)
    presentedMediaPreview = nil
    isTimelineReady = false
    wasTimelinePresentationActive = false
  }

  private func updatePageVisibility() {
    let isVisible = isTimelineActive
    if let presentationOwner {
      // Delayed content callbacks intentionally carry no host fields. SwiftUI
      // may retain an older View value for an onChange/scene callback.
      viewModel.presentationVisibilityDidChange(.content(isLocalTimelineContentVisible),
                                                owner: presentationOwner)
    } else {
      viewModel.setPageVisible(isVisible)
    }
    guard isVisible != wasTimelinePresentationActive else {
      return
    }
    wasTimelinePresentationActive = isVisible
    guard isVisible else {
      return
    }
    requestFreshVisibleTimelineMeasurement()
  }

  private func requestFreshVisibleTimelineMeasurement() {
    timelineVisibilityMeasurementGeneration &+= 1
    let generation = timelineVisibilityMeasurementGeneration
    // The first pass reattaches the geometry probes. A second pass on the next
    // run loop guarantees that rows inserted while backgrounded are measured
    // after SwiftUI has committed the foreground layout.
    DispatchQueue.main.async {
      guard self.isTimelineActive,
            self.timelineVisibilityMeasurementGeneration == generation else {
        return
      }
      self.timelineVisibilityMeasurementGeneration &+= 1
    }
  }

  private func applicationDidBecomeInactive() {
    isApplicationActive = false
    updatePageVisibility()
  }

  private func notifyTeamLifecycleExitIfNeeded(teamId: String) {
    guard !handledTeamLifecycleExitIds.contains(teamId) else {
      return
    }
    handledTeamLifecycleExitIds = handledTeamLifecycleExitIds.union([teamId])
    guard let onTeamLifecycleExit else {
      return
    }
    // The view model clears the nested chat route first. A custom host callback
    // runs on the next navigation transaction and owns the outer pop.
    DispatchQueue.main.async {
      onTeamLifecycleExit(teamId)
    }
  }

  private func syncTimelineForKeyboardAppearance(_ notification: Notification) {
    guard isTimelinePresentationActive else {
      return
    }
    // UIKit scrolls in keyboardWillShow. Repeat after the keyboard animation so
    // the SwiftUI scroll view uses its final reduced viewport height.
    viewModel.inputAreaDidExpand()
    let duration = notification.userInfo?[Self.keyboardAnimationDurationUserInfoKey] as? TimeInterval ?? 0.25
    DispatchQueue.main.asyncAfter(deadline: .now() + max(0, duration)) {
      guard self.isInputFocused, self.isTimelinePresentationActive else {
        return
      }
      self.viewModel.inputAreaDidExpand()
    }
  }

  private func closePushedRoute() {
    guard isCurrentPresentation else { revokeOwnedPresentation(); return }
    // Mirror UIKit viewDidDisappear: stop any playing audio before
    // dismissing collection or other sub-routes.
    viewModel.stopActiveMedia()
    let shouldRestoreTimeline = shouldRestoreTimelinePosition(after: pushedRoute?.route)
    if let pushedRoute {
      viewModel.refreshContactDisplayAfterUserProfileReturnIfNeeded(pushedRoute.route)
    }
    if shouldRestoreTimeline {
      viewModel.restoreTimelinePositionAfterRouteReturnIfNeeded()
    } else {
      viewModel.discardTimelinePositionRestore()
    }
    replacePushedRoute(nil)
    presentedMediaPreview = nil
    viewModel.clearRoute()
  }

  private func childRouteBackAction(for route: PushedRoutePresentation) -> () -> Void {
    {
      guard self.isCurrentPresentation, self.pushedRoute?.id == route.id,
            self.currentRoutePresentation?.id == route.id else {
        return
      }
      self.closePushedRoute()
    }
  }

  private func openCreatedTeamChat(_ context: ChatSessionContext) {
    guard isCurrentPresentation else { return }
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction) {
      closePushedRoute()
      let route = NEChatSwiftUIRoute.teamChat(context)
      if let onReplaceChatRoute {
        onReplaceChatRoute(route)
      } else {
        NEChatUIKitSwiftUIClient.shared.router.enqueue(route)
      }
    }
  }

  private func openChatFromUserProfile(accountId: String,
                                       title: String,
                                       isRobot: Bool) {
    guard isCurrentPresentation, !accountId.isEmpty,
          let conversationId = V2NIMConversationIdUtil.p2pConversationId(accountId) else {
      return
    }
    let opensBotSubSessions = isRobot || viewModel.context.kind == .botSubSession
    let context = ChatSessionContext(
      kind: opensBotSubSessions ? .botSubSession : .p2p,
      conversationId: conversationId,
      title: title,
      sessionId: accountId,
      sessionName: title
    )
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction) {
      closePushedRoute()
      let route = opensBotSubSessions
        ? NEChatSwiftUIRoute.botSubSessionList(context)
        : NEChatSwiftUIRoute.p2pChat(context)
      if let onReplaceChatRoute {
        onReplaceChatRoute(route)
      } else {
        NEChatUIKitSwiftUIClient.shared.router.enqueue(route)
      }
    }
  }

  private func focusMessageAfterClosingRoute(_ row: MessageRowState) {
    guard isCurrentPresentation else { return }
    replacePushedRoute(nil)
    presentedMediaPreview = nil
    viewModel.focusMessage(row)
  }

  private func focusPinnedMessage(_ selection: PinMessageSelection) {
    guard isCurrentPresentation else { return }
    NEChatSwiftUILogger.log(
      "messageJump route prepare \(messageJumpSelectionDescription(selection)) route=\(pushedRoute?.id ?? "nil") timelineActive=\(isTimelineActive) scene=\(scenePhase)"
    )
    viewModel.discardTimelinePositionRestore()
    viewModel.focusMessage(selection)
    NEChatSwiftUILogger.log(
      "messageJump route prepared \(messageJumpSelectionDescription(selection)) target=\(viewModel.timelineScrollTarget?.id ?? "pendingHistory") rows=\(viewModel.state.rows.count)"
    )
    replacePushedRoute(nil)
    presentedMediaPreview = nil
    viewModel.clearRoute()
  }

  private func executePresentationCommand(_ envelope: ChatPresentationCommandEnvelope) -> ChatPresentationCommandResult {
    guard presentationOwner == envelope.owner,
          viewModel.presentationOwner == envelope.owner else { return .rejected(.wrongOwner) }
    guard !viewModel.isPresentationEnded else { return .rejected(.ownerEnded) }
    guard !viewModel.hasActiveNativeBoundaryPresentation else { return .rejected(.nativeBoundaryActive) }
    guard let status = presentationCommands?.viewStatus else { return .rejected(.notReady) }
    guard !status.hasLocalDialogOrSheet, !status.hasBlockingInteraction else { return .rejected(.busy) }
    switch envelope.command {
    case .returnToRoot:
      guard !status.isAtRoot else { return .accepted }
      cancelAwaitingRoutePresentation()
      closePushedRoute()
    case let .focus(selection):
      guard !selection.opensConversationOnly else { return .rejected(.unsupportedCommand) }
      cancelAwaitingRoutePresentation()
      focusPinnedMessage(selection)
    case .latestFromHistory, .restoreReadingPosition:
      return .rejected(.unsupportedCommand)
    }
    return .accepted
  }

  private func cancelAwaitingRoutePresentation() {
    routePresentationGeneration += 1
    routeAwaitingKeyboardDismissal = nil
  }

  private func messageJumpSelectionDescription(_ selection: PinMessageSelection) -> String {
    "rowId=\(selection.row.id) serverId=\(selection.row.serverId ?? "nil") anchorClientId=\(selection.anchorMessage?.messageClientId ?? "nil") anchorServerId=\(selection.anchorMessage?.messageServerId ?? "nil") opensConversationOnly=\(selection.opensConversationOnly)"
  }

  private func shouldRestoreTimelinePosition(after route: NEChatSwiftUIRoute?) -> Bool {
    // UIKit keeps the chat controller and its pre-route table position for all
    // child details. Restore before making the timeline visible so covered
    // incoming messages remain below that position with a jump prompt.
    route != nil
  }

  @ViewBuilder
  private func routeDestination(_ route: NEChatSwiftUIRoute,
                                receiptSource: ChatReadReceiptPresentationSource?,
                                settingLifetime: P2PSettingPageLifetime? = nil) -> some View {
    switch route {
    case let .pinMessages(conversationId):
      PinMessagesView(
        viewModel: PinMessagesViewModel(
          conversationId: conversationId,
          networkOperationGuard: chatNetworkOperationGuard
        ),
        token: token,
        onContentSelect: { row in
          viewModel.openUtilityMessageContent(row)
        },
        onSelectMessage: { selection in
          focusPinnedMessage(selection)
        },
        onCopy: { row in
          viewModel.copyUtilityMessage(row)
        },
        onForward: { row in
          viewModel.forwardUtilityMessage(row)
        },
        onForwardMessage: { row, sourceMessage in
          viewModel.forwardUtilityMessage(row, sourceMessage: sourceMessage)
        },
        onOpenURL: { url, displayText, source, row in
          viewModel.handleURLInteraction(
            url,
            displayText: displayText,
            source: source,
            message: row
          )
        },
        onBack: closePushedRoute,
        canCopy: { row in
          viewModel.canCopyUtilityMessage(row)
        },
        canForward: { row in
          viewModel.canForwardUtilityMessage(row)
        },
        playingAudioMessageId: viewModel.state.audioPlayback.messageId,
        onStopAudioPlayback: viewModel.stopActiveMedia
      )
    case let .historySearch(conversationId):
      HistorySearchView(
        viewModel: HistorySearchViewModel(
          conversationId: conversationId,
          fileInteractionHandler: viewModel.config.fileInteractionHandler,
          mediaPreviewHandler: viewModel.config.mediaPreviewHandler,
          networkOperationGuard: chatNetworkOperationGuard,
          sessionContextProvider: { viewModel.context },
          conversationNameProvider: { viewModel.title }
        ),
        token: token,
        onSelect: { row in
          focusMessageAfterClosingRoute(row)
        },
        onSelectMessage: { selection in
          focusPinnedMessage(selection)
        },
        onForward: { row in
          viewModel.forwardUtilityMessage(row)
        },
        onForwardMessage: { row, sourceMessage in
          viewModel.forwardUtilityMessage(row, sourceMessage: sourceMessage)
        },
        onForwardMessageWithToast: { row, sourceMessage, presentToast in
          viewModel.forwardUtilityMessage(
            row,
            sourceMessage: sourceMessage,
            resultToastHandler: presentToast
          )
        },
        onOpenURL: { url, displayText, source, row in
          viewModel.handleURLInteraction(
            url,
            displayText: displayText,
            source: source,
            message: row
          )
        },
        onSaveMedia: viewModel.config.mediaImageSaveHandler,
        onBack: closePushedRoute,
        canForward: { row in
          viewModel.canForwardUtilityMessage(row)
        }
      )
    case .collectionMessages:
      CollectionMessagesView(
        viewModel: CollectionMessagesViewModel(
          networkOperationGuard: chatNetworkOperationGuard
        ),
        token: token,
        onContentSelect: { row in
          viewModel.openCollectionMessage(row)
        },
        onSelectMessage: { selection in
          focusPinnedMessage(selection)
        },
        onCopy: { row in
          viewModel.copyCollectionMessage(row)
        },
        onForward: { row in
          viewModel.forwardUtilityMessage(row)
        },
        onForwardMessage: { row, sourceMessage in
          viewModel.forwardUtilityMessage(row, sourceMessage: sourceMessage)
        },
        onOpenURL: { url, displayText, source, row in
          if let messageRow = row.messageRow {
            viewModel.handleURLInteraction(
              url,
              displayText: displayText,
              source: source,
              message: messageRow
            )
          } else {
            viewModel.handleURLInteraction(
              url,
              displayText: displayText,
              source: source,
              preview: ChatTextPreviewState(
                messageId: row.id,
                body: row.previewText,
                source: .utility
              )
            )
          }
        },
        onBack: closePushedRoute,
        canCopy: { row in
          viewModel.canCopyUtilityMessage(row)
        },
        canForward: { row in
          viewModel.canForwardUtilityMessage(row)
        },
        playingAudioMessageId: viewModel.state.audioPlayback.messageId,
        onStopAudioPlayback: viewModel.stopActiveMedia
      )
    case let .readReceipt(messageId, _):
      ReadReceiptView(
        viewModel: receiptSource.map { source in
          ReadReceiptViewModel.makeForExactMessage(viewModel.readReceiptMessage(for: source),
                                                   networkOperationGuard: chatNetworkOperationGuard)
        } ?? ReadReceiptViewModel(messageId: messageId, networkOperationGuard: chatNetworkOperationGuard),
        token: token
      )
    case let .aiRobot(state):
      switch state.kind {
      case .list:
        AIRobotEntryView(token: token) { route in
          viewModel.openRoute(route)
        }
      default:
        AIRobotRouteView(
          state: state,
          token: token,
          avatarSelectionHandler: viewModel.config.avatarSelectionHandler,
          configClipboardHandler: viewModel.config.aiRobotConfigClipboardHandler,
          onRoute: { viewModel.openRoute($0) },
          onDismiss: { viewModel.clearRoute() }
        )
      }
    case let .botSubSessionList(context):
      BotSubSessionListView(
        viewModel: BotSubSessionListViewModel(
          context: context,
          config: viewModel.config,
          networkOperationGuard: {
            viewModel.state.clientRuntime.shouldShowNetworkWarning == false
          }
        ),
        token: token,
        onRoute: { route in
          viewModel.openRoute(route)
        }
      )
    case let .botSubSessionChat(context):
      embeddedChatView(context: context)
    case let .userSetting(context):
      P2PSettingView(
        context: context,
        config: viewModel.config,
        token: token,
        onPinMessageSelect: { selection in
          focusPinnedMessage(selection)
        },
        onOpenUtilityMessageContent: { row in
          viewModel.openUtilityMessageContent(row)
        },
        onCopy: { row in
          viewModel.copyUtilityMessage(row)
        },
        onForward: { row in
          viewModel.forwardUtilityMessage(row)
        },
        onForwardMessage: { row, sourceMessage in
          viewModel.forwardUtilityMessage(row, sourceMessage: sourceMessage)
        },
        canCopy: { row in
          viewModel.canCopyUtilityMessage(row)
        },
        canForward: { row in
          viewModel.canForwardUtilityMessage(row)
        },
        networkOperationGuard: {
          viewModel.state.clientRuntime.shouldShowNetworkWarning == false
        },
        onOpenTeamChat: { context in
          openCreatedTeamChat(context)
        },
        onBack: closePushedRoute,
        ownedLifetime: settingLifetime
      )
    case let .teamSetting(teamId, context):
      TeamSettingRouteHostView(
        teamId: teamId,
        context: context,
        provider: viewModel.config.teamSettingViewProvider,
        providerWithBackAction: viewModel.config.teamSettingViewProviderWithBackAction,
        providerWithActions: viewModel.config.teamSettingViewProviderWithActions,
        onBack: closePushedRoute,
        onSelectMessage: focusPinnedMessage,
        token: token
      )
    case let .userProfile(request):
      if let provider = viewModel.config.userProfilePushViewProviderWithChatRoute,
         let profileView = provider(request, token, { accountId, title in
           openChatFromUserProfile(
             accountId: accountId,
             title: title,
             isRobot: request.isRobot
           )
         }) {
        profileView
          .environment(\.neChatChildRouteBackAction, closePushedRoute)
      } else if let provider = viewModel.config.userProfilePushViewProvider,
         let profileView = provider(request, token) {
        profileView
          .environment(\.neChatChildRouteBackAction, closePushedRoute)
      } else {
        UnsupportedRouteView(
          title: request.displayName ?? request.accountId,
          reason: request.source == .selfAvatar
            ? NEChatUIKitSwiftUIBundle.localized("chat_user_profile_requires_mine_route", value: "User profile route should be handled by the SwiftUI Mine route host.")
            : NEChatUIKitSwiftUIBundle.localized("chat_user_profile_requires_contact_route", value: "User profile route should be handled by the SwiftUI Contact route host."),
          token: token
        )
      }
    case let .mediaPreview(preview):
      if let onSaveImage = viewModel.config.mediaImageSaveHandler {
        ChatMediaPreviewView(
          preview: preview,
          token: token,
          onSaveImage: onSaveImage,
          onClose: closePushedRoute
        )
      } else {
        ChatMediaPreviewView(preview: preview, token: token, onClose: closePushedRoute)
      }
    case let .filePreview(preview):
      ChatFilePreviewView(preview: preview, token: token)
    case let .textPreview(preview):
      ChatTextPreviewView(
        preview: preview,
        token: token,
        browserDestination: browserDestination
      ) { url, displayText, preview in
        viewModel.handleURLInteraction(
          url,
          displayText: displayText,
          source: .textPreview,
          preview: preview
        )
      }
    case let .multiForwardPreview(preview):
      MultiForwardMessagesView(
        viewModel: MultiForwardMessagesViewModel(
          preview: preview,
          networkOperationGuard: chatNetworkOperationGuard
        ),
        token: token,
        onSelect: { row in
          viewModel.openUtilityMessageContent(row)
        },
        onOpenURL: { url, displayText, source, row in
          viewModel.handleURLInteraction(
            url,
            displayText: displayText,
            source: source == .messageText ? .multiForwardPreview : source,
            message: row
          )
        },
        browserDestination: browserDestination,
        onSaveMedia: viewModel.config.mediaImageSaveHandler,
        onInitialLoadFailure: { error in
          viewModel.handleMultiForwardPreviewLoadFailure(error)
        },
        playingAudioMessageId: viewModel.state.audioPlayback.messageId
      )
      .environment(\.neChatChildRouteBackAction, closePushedRoute)
    case let .locationDetail(location):
      LocationDetailView(location: location, token: token)
    case let .forwardMessages(_, messageIds, merged):
      if let forwardSheet = viewModel.state.forwardSheet {
        ForwardSheetView(
          state: forwardSheet,
          token: token,
          onToggleTarget: { viewModel.toggleForwardTarget($0) },
          onCommentChange: { viewModel.updateForwardComment($0) },
          onConfirm: { viewModel.submitForwardSheet() },
          onCancel: { viewModel.dismissForwardSheet() }
        )
      } else {
        UnsupportedRouteView(
          title: merged
            ? NEChatUIKitSwiftUIBundle.localized("chat_forward_merged", value: "Merged Forward")
            : NEChatUIKitSwiftUIBundle.localized("chat_forward_one_by_one", value: "Forward One by One"),
          reason: String(format: NEChatUIKitSwiftUIBundle.localized("chat_forward_missing_state_format", value: "Forward state is missing for %d messages."), messageIds.count),
          token: token
        )
      }
    case let .moreAction(action, _):
      UnsupportedRouteView(
        title: action.rawValue,
        reason: NEChatUIKitSwiftUIBundle.localized("chat_more_action_requires_native_boundary", value: "This action requires a SwiftUI native boundary handler."),
        token: token
      )
    case let .unsupported(url, reason):
      UnsupportedRouteView(title: url, reason: reason, token: token)
    case .p2pChat, .teamChat:
      UnsupportedRouteView(
        title: NEChatUIKitSwiftUIBundle.localized("chat_route_nested_chat", value: "Chat route"),
        reason: NEChatUIKitSwiftUIBundle.localized("chat_route_nested_chat_desc", value: "Nested chat routes should be handled by the app route host."),
        token: token
      )
    }
  }

  @ViewBuilder
  private var bodyTopContent: some View {
    if let customView = viewModel.config.bodyTopContentProvider?(
      ChatBodyContentContext(
        session: viewModel.context,
        state: viewModel.state,
        placement: .top
      )
    ) {
      customView
    }
  }

  private func customMessageContext(for row: MessageRowState) -> ChatCustomMessageContext {
    ChatCustomMessageContext(row: row, session: viewModel.context)
  }

  private func defaultCustomMessageLayout(for row: MessageRowState) -> ChatCustomMessageLayout? {
    let context = customMessageContext(for: row)
    if let customLayout = viewModel.config.customMessageLayoutProvider?(context) {
      return customLayout
    }
    guard case .custom = row.content else {
      return nil
    }
    guard let customHeight = context.payload?.customHeight else {
      return nil
    }
    return ChatCustomMessageLayout(rowHeight: CGFloat(customHeight))
  }

  @ViewBuilder
  private var bodyBottomContent: some View {
    if let customView = viewModel.config.bodyBottomContentProvider?(
      ChatBodyContentContext(
        session: viewModel.context,
        state: viewModel.state,
        placement: .bottom
      )
    ) {
      customView
    }
  }

  @ViewBuilder
  private var chatStatusBanners: some View {
    securityWarning

    ChatNetworkBrokenBannerView(token: token)
      .frame(height: viewModel.state.clientRuntime.shouldShowNetworkWarning
        ? networkBrokenBannerHeight
        : 0)
      .opacity(viewModel.state.clientRuntime.shouldShowNetworkWarning ? 1 : 0)
      .clipped()
      .accessibilityHidden(!viewModel.state.clientRuntime.shouldShowNetworkWarning)
      .transaction { transaction in
        transaction.disablesAnimations = true
        transaction.animation = nil
      }

    if !viewModel.state.clientRuntime.shouldShowNetworkWarning {
      ChatRuntimeStatusBanner(
        runtime: viewModel.state.clientRuntime,
        readSync: viewModel.state.readSync,
        token: token
      )
    }
  }

  private var networkBrokenBannerHeight: CGFloat {
    token.styleMode == .fun ? 48 : 36
  }

  @ViewBuilder
  private var securityWarning: some View {
    if let customView = viewModel.config.securityWarningContentProvider?(
      ChatSecurityWarningContext(
        session: viewModel.context,
        isDismissed: isSecurityWarningDismissed,
        dismiss: {
          isSecurityWarningDismissed = true
        }
      )
    ) {
      if !isSecurityWarningDismissed {
        customView
      }
    } else if let customView = viewModel.config.securityWarningProvider?(viewModel.context) {
      customView
    }
  }

  @ViewBuilder
  private var inputAccessory: some View {
    VStack(spacing: 0) {
      if let customView = viewModel.config.inputAccessoryProvider?(
        ChatInputAccessoryContext(input: viewModel.state.input, session: viewModel.context)
      ) {
        customView
      }
    }
  }

  @ViewBuilder
  private var inputBar: some View {
    if let customView = viewModel.config.inputBarContentProvider?(
      ChatInputBarContentContext(
        input: viewModel.state.input,
        session: viewModel.context,
        layout: viewModel.config.inputBarLayout,
        actions: inputBarActions
      )
    ) {
      customView
    } else {
      defaultInputBar
    }
  }

  private var inputOverlay: some View {
    VStack(spacing: 0) {
      inputAccessory
      inputBar
    }
    .offset(y: -keyboardAdjustment)
    .frame(minHeight: inputOverlayMinimumHeight, alignment: .top)
    .fixedSize(horizontal: false, vertical: true)
    .background(
      GeometryReader { proxy in
        token.inputBackground
          .preference(
            key: ChatInputOverlayHeightPreferenceKey.self,
            value: proxy.size.height
          )
          .preference(
            key: ChatInputOverlayBottomPreferenceKey.self,
            value: proxy.frame(in: .global).maxY
          )
      }
    )
    .transaction { transaction in
      transaction.disablesAnimations = true
      transaction.animation = nil
    }
  }

  private var newMessageIndicatorBottomPadding: CGFloat {
    24
  }

  private var inputOverlayMinimumHeight: CGFloat {
    guard token.styleMode == .fun else {
      return Self.normalInputOverlayReservedHeight
    }
    return isKeyboardVisible
      ? Self.funKeyboardInputOverlayReservedHeight
      : Self.funInputOverlayReservedHeight
  }

  private var defaultInputBar: some View {
    ChatInputBarView(
      state: Binding(
        get: { viewModel.state.input },
        set: { _ in }
      ),
      token: token,
      layout: viewModel.config.inputBarLayout,
      defaultPlaceholder: defaultInputPlaceholder,
      isFocusSuppressed: isBotSubSessionDialogPresented ||
        !isManagedInteractionAllowed,
      onTextChange: { viewModel.updateInputText($0) },
      onSelectionChange: { viewModel.updateInputSelection($0) },
      onRichTextTitleChange: { viewModel.updateRichTextTitle($0) },
      onRichTextTitleLimitReached: { viewModel.richTextTitleLimitReached() },
      onRichTextExpandedChange: { viewModel.setRichTextInputExpanded($0) },
      onLineBreak: { viewModel.insertInputLineBreak() },
      onModeChange: { setInputModeWithoutShortcutAnimation($0) },
      onInputFocusChange: { focused in
        isInputFocused = focused
        viewModel.inputFocusDidChange(focused)
      },
      onCancelReply: { viewModel.cancelReply() },
      onEmojiSelect: { viewModel.appendEmoji($0) },
      onEmojiDelete: { viewModel.deleteBackward() },
      onMoreAction: { viewModel.handleMoreAction($0) },
      onVoiceRecordStart: { viewModel.beginVoiceRecording() },
      onVoiceRecordCancelChange: { viewModel.updateVoiceRecording(cancelled: $0) },
      onVoiceRecordEnd: { viewModel.endVoiceRecording(cancelled: $0) },
      onMentionTrigger: { viewModel.requestMentionSelection(trigger: .inputAt) },
      onSend: {
        viewModel.sendText()
      }
    )
  }

  private var isBotSubSessionDialogPresented: Bool {
    isBotSubSessionActionSheetPresented ||
      isBotSubSessionRenamePresented ||
      isBotSubSessionDeletePresented
  }

  private var chatNetworkOperationGuard: () -> Bool {
    {
      viewModel.state.clientRuntime.shouldShowNetworkWarning == false
    }
  }

  fileprivate static let normalInputOverlayReservedHeight: CGFloat = 100
  fileprivate static let funInputOverlayReservedHeight: CGFloat = 90
  fileprivate static let funKeyboardInputOverlayReservedHeight: CGFloat = 60

  private var defaultInputPlaceholder: String {
    if token.styleMode == .fun {
      return NEChatUIKitSwiftUIBundle.localized(
        "chat_input_placeholder_prompt",
        value: "Enter what you want to say..."
      )
    }

    return "\(NEChatUIKitSwiftUIBundle.localized("send_to", value: "Send to"))\(viewModel.title)"
  }

  private var inputBarActions: ChatInputBarActions {
    ChatInputBarActions(
      updateText: { viewModel.updateInputText($0) },
      setMode: { setInputModeWithoutShortcutAnimation($0) },
      cancelReply: { viewModel.cancelReply() },
      appendEmoji: { viewModel.appendEmoji($0) },
      deleteBackward: { viewModel.deleteBackward() },
      handleMoreAction: { viewModel.handleMoreAction($0) },
      beginVoiceRecording: { viewModel.beginVoiceRecording() },
      updateVoiceRecording: { viewModel.updateVoiceRecording(cancelled: $0) },
      endVoiceRecording: { viewModel.endVoiceRecording(cancelled: $0) },
      requestMentionSelection: { viewModel.requestMentionSelection(trigger: .inputAt) },
      send: { viewModel.sendText() }
    )
  }

  private func setInputModeWithoutShortcutAnimation(_ mode: ChatInputMode) {
    var transaction = Transaction(animation: nil)
    transaction.disablesAnimations = true
    withTransaction(transaction) {
      viewModel.setInputMode(mode)
    }
  }
}

private struct TeamSettingRouteHostView: View {
  let teamId: String
  let context: ChatSessionContext
  let provider: ((String, ChatSessionContext) -> AnyView?)?
  let providerWithBackAction: ((String, ChatSessionContext, @escaping () -> Void) -> AnyView?)?
  let providerWithActions: ((String, ChatSessionContext, ChatTeamSettingActions) -> AnyView?)?
  let onBack: () -> Void
  let onSelectMessage: (PinMessageSelection) -> Void
  let token: ChatThemeToken

  @State private var destination: AnyView?

  var body: some View {
    Group {
      if let destination {
        destination
      } else {
        NEChatCommonPresentation.loadingView(token: token)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(token.pageBackground)
      }
    }
    .onAppear {
      prepareDestinationIfNeeded()
    }
  }

  private func prepareDestinationIfNeeded() {
    guard destination == nil else {
      return
    }

    let actions = ChatTeamSettingActions(
      onBack: onBack,
      onSelectMessage: onSelectMessage
    )
    let teamSettingView = providerWithActions?(teamId, context, actions) ??
      providerWithBackAction?(teamId, context, onBack) ??
      provider?(teamId, context)
    guard let teamSettingView else {
      destination = AnyView(
        UnsupportedRouteView(
          title: NEChatUIKitSwiftUIBundle.localized("chat_setting", value: "Chat Setting"),
          reason: String(format: NEChatUIKitSwiftUIBundle.localized("chat_team_setting_requires_team_host_format", value: "Team setting for %@ should be handled by the Team SwiftUI module or the SwiftUI app route host."), teamId),
          token: token
        )
      )
      return
    }

    destination = AnyView(teamSettingView)
  }
}

private extension ChatView {
  @ViewBuilder
  private func embeddedChatView(context: ChatSessionContext) -> some View {
    ChatView(
      viewModel: ChatSessionViewModel(
        context: context,
        config: viewModel.config
      ),
      token: token,
      browserDestination: browserDestination,
      onReplaceChatRoute: onReplaceChatRoute
    )
  }
}

private struct FunVoiceRecordingOverlay: View {
  var state: ChatVoiceRecordingState
  var token: ChatThemeToken

  private let progressMinWidth: CGFloat = 165
  private let progressHorizontalMargin: CGFloat = 30
  private let progressHeight: CGFloat = 80
  private let progressBottomOffset: CGFloat = 354
  private let closeImageSize: CGFloat = 88
  private let closeCenterYOffsetFromGestureCenter: CGFloat = -152
  private let textSpacing: CGFloat = 16
  private let maxRecordDuration: TimeInterval = 59.6
  private let lastSecondsThreshold: TimeInterval = 10
  private let progressAnimationStartDelay: TimeInterval = 0.3

  var body: some View {
    GeometryReader { geometry in
      let gestureHeight = gestureAreaHeight(for: geometry.size.width)
      let progressWidth = progressWidth(for: geometry.size.width)
      let gestureCenterY = geometry.size.height - gestureHeight / 2
      let closeCenterY = gestureCenterY + closeCenterYOffsetFromGestureCenter
      let progressTop = max(0, geometry.size.height - progressBottomOffset - progressHeight)
      let progressCenterY = progressTop + progressHeight / 2

      ZStack(alignment: .bottom) {
        Color.black.opacity(0.7)

        NEChatCommonPresentation.iconView(
          imageName: isCancelling ? "fun_chat_record_gesture_outter" : "fun_chat_record_gesture_inner",
          token: token,
          renderingMode: .original,
          size: CGSize(width: geometry.size.width, height: gestureHeight),
          accessibilityLabel: NEChatUIKitSwiftUIBundle.localized("chat_hold_to_talk", value: "Hold to talk")
        )
        .frame(width: geometry.size.width, height: gestureHeight)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)

        NEChatCommonPresentation.iconView(
          imageName: isCancelling ? "fun_chat_record_close_light" : "fun_chat_record_close_dark",
          token: token,
          renderingMode: .original,
          size: CGSize(width: closeImageSize, height: closeImageSize),
          accessibilityLabel: cancelText
        )
        .frame(width: closeImageSize, height: closeImageSize)
        .position(x: geometry.size.width / 2, y: closeCenterY)

        Group {
          if isCancelling {
            Text(cancelText)
              .font(.system(size: 16))
              .foregroundColor(recordTextColor)
              .position(x: geometry.size.width / 2,
                        y: closeCenterY - closeImageSize / 2 - textSpacing - 10)
          } else {
            Text(sendText)
              .font(.system(size: 16))
              .foregroundColor(recordTextColor)
              .position(x: geometry.size.width / 2,
                        y: geometry.size.height - gestureHeight - textSpacing - 10)
          }
        }

        Rectangle()
          .fill(progressColor)
          .frame(width: 21, height: 21)
          .rotationEffect(.degrees(45))
          .position(x: geometry.size.width / 2, y: progressTop + 60 + 10.5)

        FunVoiceRecordProgressView(
          state: state,
          progressWidth: progressWidth,
          color: progressColor,
          textColor: lastTimeTextColor,
          showsCountdown: showsCountdown,
          countdownText: countdownText
        )
        .frame(width: progressWidth, height: progressHeight)
        .animation(.linear(duration: 0.1), value: progressWidth)
        .position(x: geometry.size.width / 2, y: progressCenterY)
      }
    }
  }

  private var isCancelling: Bool {
    state.phase == .cancelling
  }

  private var progressColor: Color {
    isCancelling ? Color(hex: 0xE75D58) : Color(hex: 0xA9EA7A)
  }

  private var recordTextColor: Color {
    Color(hex: 0xAAAAAA)
  }

  private var lastTimeTextColor: Color {
    Color.black.opacity(0.4)
  }

  private var sendText: String {
    NEChatUIKitSwiftUIBundle.localized("release_to_send", value: "release to send")
  }

  private var cancelText: String {
    NEChatUIKitSwiftUIBundle.localized("release_to_cancel", value: "release to cancel")
  }

  private var showsCountdown: Bool {
    guard let remainingTime = state.progress.remainingTime else {
      return false
    }
    return remainingTime > 0 && remainingTime <= lastSecondsThreshold
  }

  private var countdownText: String {
    guard let remainingTime = state.progress.remainingTime else {
      return ""
    }
    return ChatUnitFormatter.recordingStopText(remainingTime: remainingTime)
  }

  private func gestureAreaHeight(for width: CGFloat) -> CGFloat {
    width / 375 * 128
  }

  private func progressWidth(for width: CGFloat) -> CGFloat {
    let maxWidth = max(progressMinWidth, width - progressHorizontalMargin * 2)
    let animatedDuration = max(1, maxRecordDuration - lastSecondsThreshold)
    let elapsed = max(0, state.progress.duration - progressAnimationStartDelay)
    let ratio = min(1, elapsed / animatedDuration)
    return progressMinWidth + (maxWidth - progressMinWidth) * ratio
  }
}

private struct FunVoiceRecordProgressView: View {
  var state: ChatVoiceRecordingState
  var progressWidth: CGFloat
  var color: Color
  var textColor: Color
  var showsCountdown: Bool
  var countdownText: String

  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 16, style: .continuous)
        .fill(color)

      if showsCountdown {
        Text(countdownText)
          .font(.system(size: 18))
          .foregroundColor(textColor)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      } else {
        FunVoiceWaveformView(level: state.progress.level)
          .frame(width: 80, height: 40)
          .clipped()
      }
    }
  }
}

private struct FunVoiceWaveformView: View {
  var level: Double

  private let barCount = 18
  private let baseHeights: [CGFloat] = [
    8, 20, 28, 16, 34, 22, 12, 30, 38,
    18, 26, 10, 32, 20, 36, 16, 24, 12,
  ]

  var body: some View {
    TimelineView(.periodic(from: .now, by: 1.0 / 30.0)) { context in
      let frame = Int(context.date.timeIntervalSinceReferenceDate * 30)
      HStack(spacing: 2) {
        ForEach(0 ..< barCount, id: \.self) { index in
          RoundedRectangle(cornerRadius: 1.5, style: .continuous)
            .fill(Color.black.opacity(0.4))
            .frame(width: 2, height: barHeight(index: index, frame: frame))
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  private func barHeight(index: Int, frame: Int) -> CGFloat {
    let shifted = baseHeights[(index + frame / 4) % baseHeights.count]
    let levelBoost = CGFloat(max(0, min(1, level))) * 12
    return min(40, max(8, shifted + levelBoost))
  }
}

private struct TopPinnedMessageBanner: View {
  var state: TopMessageState
  var token: ChatThemeToken
  var onTap: () -> Void
  var onClose: () -> Void

  var body: some View {
    HStack(spacing: state.source.canClose ? 6 : 0) {
      Button(action: onTap) {
        HStack(spacing: 0) {
          NEChatCommonPresentation.iconView(
            imageName: "top_message_image",
            token: token,
            renderingMode: .original,
            size: CGSize(width: 18, height: 18),
            accessibilityLabel: NEChatUIKitSwiftUIBundle.localized("chat_pinned", value: "Pinned")
          )
          .frame(width: 18, height: 18)
          .padding(.leading, 8)

          topThumbnail
            .padding(.leading, 8)

          MessageEmoticonTextView(text: displayText, token: token, baseColor: token.incomingTextColor)
            .font(.system(size: 12))
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, hasTopThumbnail ? 4 : 8)

          if !state.source.canClose {
            Spacer(minLength: 30)
          }
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .frame(maxWidth: .infinity)

      if state.source.canClose {
        NEChatCommonPresentation.commonIconButton(
          imageName: "remove",
          accessibilityLabel: NEChatUIKitSwiftUIBundle.localized("operation_untop", value: "Untop"),
          token: token,
          renderingMode: .original,
          size: CGSize(width: 20, height: 20),
          action: onClose
        )
        .frame(width: 30, height: 30)
        .contentShape(Rectangle())
        .accessibilityIdentifier("id.topClose")
      }
    }
    .padding(.trailing, state.source.canClose ? 8 : 14)
    .frame(maxWidth: .infinity)
    .frame(height: 40)
    .background(token.floatingPanelBackground)
    .clipShape(RoundedRectangle(cornerRadius: token.floatingPanelCornerRadius, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: token.floatingPanelCornerRadius, style: .continuous)
        .stroke(borderColor, lineWidth: token.styleMode == .normal ? 1 : 0)
    )
    .padding(.horizontal, 8)
    .padding(.top, 8)
    .accessibilityLabel(
      String(format: NEChatUIKitSwiftUIBundle.localized("chat_top_message_accessibility_format", value: "Pinned message: %@"), state.title)
    )
  }

  @ViewBuilder
  private var topThumbnail: some View {
    if let media = topMedia,
       let url = topMediaURL(for: media) {
      ChatCachedAsyncImage(url: url, fallbackURL: topMediaFallbackURL(for: media)) { image in
        image
          .resizable()
          .scaledToFill()
      } placeholder: {
        Color.clear
      }
      .frame(width: 28, height: 28)
      .clipped()
      .overlay {
        if isVideoTopMessage {
          Image("video_play", bundle: NEBaseUIKitSwiftUIBundle.bundle)
            .resizable()
            .scaledToFit()
            .frame(width: 16, height: 16)
        }
      }
    }
  }

  private var borderColor: Color {
    Color(hex: 0xE8EAED)
  }

  private var hasTopThumbnail: Bool {
    guard let media = topMedia else {
      return false
    }
    return topMediaURL(for: media) != nil
  }

  private var displayText: String {
    guard let subtitle = state.subtitle, !subtitle.isEmpty else {
      return state.title
    }
    return "\(NEFriendUserCache.getCutName(subtitle))：\(state.title)"
  }

  private var topMedia: MessageMediaState? {
    guard let row = state.row else {
      return nil
    }
    switch row.content {
    case let .image(media), let .video(media):
      return media
    default:
      return nil
    }
  }

  private var isVideoTopMessage: Bool {
    guard let row = state.row else {
      return false
    }
    if case .video = row.content {
      return true
    }
    return false
  }

  private func topMediaURL(for media: MessageMediaState) -> URL? {
    if isVideoTopMessage {
      return media.thumbnailURL ?? media.url ?? localFileURL(for: media)
    }
    return media.thumbnailURL ?? media.url ?? localFileURL(for: media)
  }

  private func topMediaFallbackURL(for media: MessageMediaState) -> URL? {
    if isVideoTopMessage {
      return media.url ?? media.thumbnailURL ?? localFileURL(for: media)
    }
    return media.url ?? media.thumbnailURL ?? localFileURL(for: media)
  }

  private func localFileURL(for media: MessageMediaState) -> URL? {
    guard let localPath = media.localPath, !localPath.isEmpty else {
      return nil
    }
    return URL(fileURLWithPath: localPath)
  }
}

private struct ChatInputOverlayHeightPreferenceKey: PreferenceKey {
  static var defaultValue: CGFloat = ChatView.normalInputOverlayReservedHeight

  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
    value = max(value, nextValue())
  }
}

private struct ChatInputOverlayBottomPreferenceKey: PreferenceKey {
  static var defaultValue: CGFloat = 0

  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
    value = max(value, nextValue())
  }
}

private struct ChatRuntimeStatusBanner: View {
  var runtime: ChatClientRuntimeState
  var readSync: ChatReadSyncState
  var token: ChatThemeToken

  var body: some View {
    if let status = status {
      HStack(spacing: 8) {
        NEChatCommonPresentation.iconView(
          systemImageName: status.systemImageName,
          token: token,
          size: CGSize(width: 14, height: 14),
          font: .system(size: 13, weight: .semibold),
          foregroundColor: status.foregroundColor(token: token),
          accessibilityLabel: status.message
        )
        Text(status.message)
          .font(.system(size: 13, weight: .medium))
          .lineLimit(2)
          .frame(maxWidth: .infinity, alignment: .leading)
        if status.showsProgress {
          NEChatCommonPresentation.inlineLoadingView(token: token)
        }
      }
      .foregroundColor(status.foregroundColor(token: token))
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
      .background(status.backgroundColor(token: token))
      .accessibilityLabel(status.message)
    }
  }

  private var status: ChatRuntimeStatusPresentation? {
    if runtime.loginPhase == .kickedOffline {
      return ChatRuntimeStatusPresentation(
        message: NEChatUIKitSwiftUIBundle.localized("chat_kicked_offline", value: "You were kicked offline"),
        systemImageName: "exclamationmark.triangle",
        severity: .error
      )
    }

    if runtime.loginPhase == .failed {
      return ChatRuntimeStatusPresentation(
        message: NEChatUIKitSwiftUIBundle.localized("chat_login_failed", value: "Login failed"),
        systemImageName: "exclamationmark.triangle",
        severity: .error
      )
    }

    if case let .failed(message) = readSync.phase {
      return ChatRuntimeStatusPresentation(
        message: message,
        systemImageName: "exclamationmark.triangle",
        severity: .warning
      )
    }

    switch runtime.dataSync.phase {
    case .waiting, .syncing:
      return ChatRuntimeStatusPresentation(
        message: NEChatUIKitSwiftUIBundle.localized("chat_data_syncing", value: "Syncing chat data"),
        systemImageName: "arrow.triangle.2.circlepath",
        severity: .info,
        showsProgress: true
      )
    case .failed:
      return ChatRuntimeStatusPresentation(
        message: NEChatUIKitSwiftUIBundle.localized("chat_data_sync_failed", value: "Chat data sync failed"),
        systemImageName: "exclamationmark.triangle",
        severity: .warning
      )
    case .idle, .completed:
      return nil
    }
  }
}

private struct ChatRuntimeStatusPresentation: Equatable {
  enum Severity: Equatable {
    case info
    case warning
    case error
  }

  var message: String
  var systemImageName: String
  var severity: Severity
  var showsProgress: Bool

  init(message: String,
       systemImageName: String,
       severity: Severity,
       showsProgress: Bool = false) {
    self.message = message
    self.systemImageName = systemImageName
    self.severity = severity
    self.showsProgress = showsProgress
  }

  func foregroundColor(token: ChatThemeToken) -> Color {
    switch severity {
    case .info:
      return token.secondaryTextColor
    case .warning, .error:
      return token.warningColor
    }
  }

  func backgroundColor(token: ChatThemeToken) -> Color {
    switch severity {
    case .info:
      return token.inputBackground
    case .warning, .error:
      return token.warningColor.opacity(0.10)
    }
  }
}

private struct NewMessageIndicatorView: View {
  var state: NewMessageIndicatorState
  var token: ChatThemeToken
  var onTap: () -> Void

  var body: some View {
    Button(action: onTap) {
      HStack(spacing: 0) {
        NEChatCommonPresentation.iconView(
          imageName: iconName,
          token: token,
          size: CGSize(width: 16, height: 16),
          foregroundColor: token.accentColor,
          accessibilityLabel: NEChatUIKitSwiftUIBundle.localized("chat_new_message", value: "New message")
        )
        if state.count > 0 {
          Text(String(format: NEChatUIKitSwiftUIBundle.localized("chat_new_message_count_format", value: " %d new message"), state.count))
            .font(.system(size: 14))
            .lineLimit(1)
        }
      }
      .padding(.leading, 12)
      .padding(.trailing, state.count > 0 ? 30 : 12)
      .frame(minWidth: 40)
      .frame(height: 40)
      .background(token.floatingPanelBackground)
      .foregroundColor(token.accentColor)
      .overlay(
        RoundedRectangle(cornerRadius: token.floatingPillCornerRadius, style: .continuous)
          .stroke(Color.black.opacity(0.08), lineWidth: 1)
      )
      .clipShape(RoundedRectangle(cornerRadius: token.floatingPillCornerRadius, style: .continuous))
    }
    .buttonStyle(.plain)
  }

  private var iconName: String {
    // Keep both UIKit asset names here: NormalUI uses chat_jump_to_new, FunUI uses fun_chat_jump_to_new.
    token.styleMode == .fun ? "fun_chat_jump_to_new" : "chat_jump_to_new"
  }
}

struct UnsupportedRouteView: View {
  var title: String
  var reason: String
  var token: ChatThemeToken

  var body: some View {
    VStack(spacing: 12) {
      NEChatCommonPresentation.iconView(
        imageName: "sendMessage_failed",
        token: token,
        size: CGSize(width: 30, height: 30),
        font: .system(size: 30),
        foregroundColor: token.warningColor,
        accessibilityLabel: title
      )
      Text(title)
        .font(.system(size: 16, weight: .semibold))
        .foregroundColor(token.incomingTextColor)
        .multilineTextAlignment(.center)
      Text(reason)
        .font(.system(size: 14))
        .foregroundColor(token.secondaryTextColor)
        .multilineTextAlignment(.center)
    }
    .padding(24)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(token.pageBackground)
  }
}

private struct ChatCompatibleNavigationDestinationModifier<Item: Hashable, Destination: View>: ViewModifier {
  @Binding var item: Item?
  let destination: (Item) -> Destination

  @ViewBuilder
  func body(content: Content) -> some View {
    #if compiler(>=5.9)
    if #available(iOS 17.0, *) {
      content.navigationDestination(item: $item, destination: destination)
    } else {
      legacyContent(content)
    }
    #else
    legacyContent(content)
    #endif
  }

  @ViewBuilder
  private func legacyContent(_ content: Content) -> some View {
    content.background {
      NavigationLink(isActive: Binding(
        get: { item != nil },
        set: { isPresented in
          if !isPresented {
            item = nil
          }
        }
      )) {
        if let item {
          destination(item)
            .id(item)
        } else {
          EmptyView()
        }
      } label: {
        EmptyView()
      }
      .hidden()
    }
  }
}

private struct BotSubSessionChatGuideView: View {
  var title: String
  var token: ChatThemeToken

  var body: some View {
    VStack(spacing: 24) {
      Image("bot_sub_session_guide", bundle: NEChatUIKitSwiftUIBundle.bundle)
        .resizable()
        .scaledToFit()
        .frame(width: 64, height: 64)
        .accessibilityHidden(true)
      Text(
        String(
          format: NEChatUIKitSwiftUIBundle.localized("bot_sub_session_guide", value: "Start chatting with %@"),
          title
        )
      )
      .font(.system(size: 24, weight: .semibold))
      .foregroundColor(token.secondaryTextColor)
      .multilineTextAlignment(.center)
      .lineLimit(2)
      .minimumScaleFactor(0.8)
    }
    .padding(.horizontal, 24)
  }
}

private struct BotSubSessionChatActionSheet: View {
  var title: String
  var token: ChatThemeToken
  var onCancel: () -> Void
  var onRename: () -> Void
  var onDelete: () -> Void

  var body: some View {
    ZStack(alignment: .bottom) {
      Color.black.opacity(0.4)
        .contentShape(Rectangle())
        .onTapGesture(perform: onCancel)

      VStack(spacing: 0) {
        Text(title)
          .font(.system(size: 14))
          .foregroundColor(token.secondaryTextColor)
          .lineLimit(1)
          .frame(maxWidth: .infinity, minHeight: 56)
          .padding(.horizontal, 24)

        Divider().foregroundColor(Color(hex: 0xF2F4F5))
        actionButton(
          title: NEChatUIKitSwiftUIBundle.localized("bot_sub_session_rename_action", value: "Rename"),
          color: token.incomingTextColor,
          action: onRename
        )
        Divider().foregroundColor(Color(hex: 0xF2F4F5))
        actionButton(
          title: NEChatUIKitSwiftUIBundle.localized("operation_delete", value: "Delete"),
          color: Color(hex: 0xFC596A),
          action: onDelete
        )

        Color(hex: 0xF2F4F5)
          .frame(height: 10)

        Button(action: onCancel) {
          Text(NEChatUIKitSwiftUIBundle.localized("cancel", value: "Cancel"))
            .font(.system(size: 16))
            .foregroundColor(token.incomingTextColor)
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.bottom, safeAreaBottom)
      }
      .background(Color.white)
      .clipShape(BotSubSessionTopRoundedShape(radius: 28))
    }
    .onAppear { NECommonModalLayer.shared.activate(dismiss: onCancel) }
    .onDisappear { NECommonModalLayer.shared.deactivate() }
  }

  private var safeAreaBottom: CGFloat {
    UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows)
      .first(where: \.isKeyWindow)?
      .safeAreaInsets.bottom ?? 0
  }

  private func actionButton(title: String,
                            color: Color,
                            action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title)
        .font(.system(size: 16))
        .foregroundColor(color)
        .frame(maxWidth: .infinity, minHeight: 56)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}

private struct BotSubSessionTopRoundedShape: Shape {
  var radius: CGFloat

  func path(in rect: CGRect) -> Path {
    Path(
      UIBezierPath(
        roundedRect: rect,
        byRoundingCorners: [.topLeft, .topRight],
        cornerRadii: CGSize(width: radius, height: radius)
      ).cgPath
    )
  }
}

private struct BotSubSessionChatRenameDialog: View {
  @Binding var name: String
  var isSaving: Bool
  var token: ChatThemeToken
  var onCancel: () -> Void
  var onSave: () -> Void
  @State private var isFocused = false

  private var trimmedName: String {
    name.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  var body: some View {
    ZStack {
      Color.black.opacity(0.4)

      VStack(spacing: 0) {
        Text(NEChatUIKitSwiftUIBundle.localized("bot_sub_session_rename_conversation", value: "Rename conversation"))
          .font(.system(size: 20, weight: .semibold))
          .foregroundColor(token.incomingTextColor)
          .multilineTextAlignment(.center)

        NEChatLimitedTextField(
          text: $name,
          isFocused: $isFocused,
          characterLimit: 20,
          fontSize: 16,
          textColor: token.incomingTextColor,
          tintColor: token.accentColor,
          returnKeyType: .done,
          accessibilityIdentifier: "botSubSession.rename.input",
          isEnabled: !isSaving,
          onSubmit: {
            guard !trimmedName.isEmpty, !isSaving else {
              return
            }
            onSave()
          }
        )
          .padding(.horizontal, 12)
          .frame(height: 48)
          .background(Color.white)
          .overlay {
            RoundedRectangle(cornerRadius: 8)
              .stroke(Color(hex: 0x337EFF), lineWidth: 1)
          }
          .clipShape(RoundedRectangle(cornerRadius: 8))
          .padding(.top, 24)

        HStack(spacing: 24) {
          dialogButton(
            title: NEChatUIKitSwiftUIBundle.localized("cancel", value: "Cancel"),
            foreground: token.incomingTextColor,
            background: Color(hex: 0xF2F4F5),
            action: onCancel
          )
          dialogButton(
            title: NEChatUIKitSwiftUIBundle.localized("bot_sub_session_save", value: "Save"),
            foreground: .white,
            background: token.accentColor,
            action: onSave
          )
          .disabled(trimmedName.isEmpty || isSaving)
          .opacity(trimmedName.isEmpty || isSaving ? 0.5 : 1)
        }
        .padding(.top, 16)
      }
      .padding(.horizontal, 24)
      .padding(.vertical, 16)
      .frame(width: UIScreen.main.bounds.width * 0.7)
      .background(Color.white)
      .clipShape(RoundedRectangle(cornerRadius: 16))
      .offset(y: -40)
    }
    .onAppear {
      resignCurrentFirstResponder()
      isFocused = true
    }
    .onDisappear {
      isFocused = false
    }
    .onChange(of: name) { value in
      if value.count > 20 {
        name = String(value.prefix(20))
      }
    }
  }

  private func dialogButton(title: String,
                            foreground: Color,
                            background: Color,
                            action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title)
        .font(.system(size: 16))
        .foregroundColor(foreground)
        .frame(maxWidth: .infinity)
        .frame(height: 42)
        .background(background)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
    .buttonStyle(.plain)
  }
}

private func resignCurrentFirstResponder() {
  UIApplication.shared.sendAction(
    #selector(UIResponder.resignFirstResponder),
    to: nil,
    from: nil,
    for: nil
  )
}

private struct BotSubSessionChatDeleteDialog: View {
  var title: String
  var message: String
  var isDeleting: Bool
  var token: ChatThemeToken
  var onCancel: () -> Void
  var onDelete: () -> Void

  var body: some View {
    ZStack {
      Color.black.opacity(0.4)

      VStack(spacing: 0) {
        Text(title)
          .font(.system(size: 20, weight: .semibold))
          .foregroundColor(token.incomingTextColor)
          .multilineTextAlignment(.center)

        Text(message)
          .font(.system(size: 16))
          .foregroundColor(token.secondaryTextColor)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.top, 16)

        HStack(spacing: 24) {
          dialogButton(
            title: NEChatUIKitSwiftUIBundle.localized("cancel", value: "Cancel"),
            foreground: token.incomingTextColor,
            background: Color(hex: 0xF2F4F5),
            action: onCancel
          )
          dialogButton(
            title: NEChatUIKitSwiftUIBundle.localized("operation_delete", value: "Delete"),
            foreground: .white,
            background: token.accentColor,
            action: onDelete
          )
          .disabled(isDeleting)
          .opacity(isDeleting ? 0.5 : 1)
        }
        .padding(.top, 16)
      }
      .padding(.horizontal, 24)
      .padding(.vertical, 16)
      .frame(width: UIScreen.main.bounds.width * 0.7)
      .background(Color.white)
      .clipShape(RoundedRectangle(cornerRadius: 16))
      .offset(y: -40)
    }
  }

  private func dialogButton(title: String,
                            foreground: Color,
                            background: Color,
                            action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title)
        .font(.system(size: 16))
        .foregroundColor(foreground)
        .frame(maxWidth: .infinity)
        .frame(height: 48)
        .background(background)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
    .buttonStyle(.plain)
  }
}

/// This wrapper stays above the chat's own pushed destination/preview. A
/// covered page retains its occurrence; readiness is not its current visibility.
private struct ChatPresentationCommandConsumer<Content: View>: View {
  let owner: ChatPresentationOwner
  @ObservedObject var channel: ChatPresentationCommandChannel
  let readStatus: @MainActor () -> ChatPresentationViewStatus?
  let statusChangeToken: ChatPresentationViewStatus?
  let nativeStatusInvalidations: AnyPublisher<Void, Never>
  let execute: (ChatPresentationCommandEnvelope) -> ChatPresentationCommandResult
  @State private var consumerID = UUID()
  let content: Content

  init(owner: ChatPresentationOwner, channel: ChatPresentationCommandChannel,
       readStatus: @escaping @MainActor () -> ChatPresentationViewStatus?,
       statusChangeToken: ChatPresentationViewStatus?,
       nativeStatusInvalidations: AnyPublisher<Void, Never>,
       execute: @escaping (ChatPresentationCommandEnvelope) -> ChatPresentationCommandResult,
       @ViewBuilder content: () -> Content) {
    self.owner = owner
    self.channel = channel
    self.readStatus = readStatus
    self.statusChangeToken = statusChangeToken
    self.nativeStatusInvalidations = nativeStatusInvalidations
    self.execute = execute
    self.content = content()
  }

  var body: some View {
    content
      .onAppear {
        guard channel.attachConsumer(id: consumerID, owner: owner, readViewStatus: readStatus) else { return }
        if let id = channel.deliveryID { consume(id) }
      }
      .onChange(of: statusChangeToken) { _ in
        channel.viewStatusDidChange(consumerID: consumerID, owner: owner)
      }
      .onReceive(nativeStatusInvalidations) { _ in
        channel.viewStatusDidChange(consumerID: consumerID, owner: owner)
      }
      .onChange(of: channel.deliveryID) { id in
        guard let id else { return }
        consume(id)
      }
  }

  private func consume(_ id: UUID) {
    guard let envelope = channel.claim(id: id, owner: owner, consumerID: consumerID) else { return }
    let result = execute(envelope)
    channel.acknowledge(id: id, owner: owner, consumerID: consumerID, result: result)
  }
}

public struct ChatEmptyView: View {
  public var token: ChatThemeToken

  public init(token: ChatThemeToken) {
    self.token = token
  }

  public var body: some View {
    Color.clear
  }
}

public struct ChatErrorView: View {
  public var message: String
  public var token: ChatThemeToken

  public init(message: String, token: ChatThemeToken) {
    self.message = message
    self.token = token
  }

  public var body: some View {
    NEChatCommonPresentation.errorView(message: message, token: token)
  }
}

public struct ChatToastView: View {
  public var toast: ChatToastState
  public var token: ChatThemeToken

  public init(toast: ChatToastState, token: ChatThemeToken) {
    self.toast = toast
    self.token = token
  }

  public var body: some View {
    Text(toast.message)
      .font(.system(size: 14, weight: .medium))
      .foregroundColor(token.primaryButtonTextColor)
      .lineLimit(2)
      .multilineTextAlignment(.center)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, 14)
      .padding(.vertical, 9)
      .frame(maxWidth: 260)
      .background(backgroundColor)
      .clipShape(RoundedRectangle(cornerRadius: token.controlCornerRadius, style: .continuous))
      .padding(.horizontal, 16)
  }

  private var backgroundColor: Color {
    Color.black.opacity(0.82)
  }
}
