// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import NEChatKit
import NEBaseUIKitSwiftUI
import SwiftUI

public struct BotSubSessionListView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.neChatChildRouteBackAction) private var chatRouteBackAction
  @Environment(\.neCommonLocalBackAction) private var localBackAction
  @Environment(\.neAdaptiveNavigationContext) private var inheritedNavigationContext
  @Environment(\.neAdaptivePageSourceActions) private var sourceActions
  @Environment(\.neChatOwnedPresentationActions) private var ownedActions
  @StateObject private var viewModel: BotSubSessionListViewModel
  @State private var presentedChatContext: ChatSessionContext?
  @State private var presentedSettingContext: ChatSessionContext?
  @State private var sourceHostID = UUID()
  @State private var sourceLifecycleID = UUID()
  private let token: ChatThemeToken
  private let navigationContext: NEAdaptiveNavigationContext?
  private let onRoute: (NEChatSwiftUIRoute) -> Void

  @MainActor
  public init(viewModel: BotSubSessionListViewModel,
              token: ChatThemeToken = .normal,
              onRoute: @escaping (NEChatSwiftUIRoute) -> Void = { _ in }) {
    self.init(viewModel: viewModel, token: token, navigationContext: nil, onRoute: onRoute)
  }

  @MainActor
  public init(viewModel: BotSubSessionListViewModel,
              token: ChatThemeToken = .normal,
              navigationContext: NEAdaptiveNavigationContext?,
              onRoute: @escaping (NEChatSwiftUIRoute) -> Void = { _ in }) {
    _viewModel = StateObject(wrappedValue: viewModel)
    self.token = token
    self.navigationContext = navigationContext
    self.onRoute = onRoute
  }

  public var body: some View {
    VStack(spacing: 0) {
      NEChatCommonPresentation.navigationBar(
        title: viewModel.title,
        token: token,
        backAction: {
          if let localBackAction {
            localBackAction()
          } else if let chatRouteBackAction {
            chatRouteBackAction()
          } else {
            dismiss()
          }
        },
        trailingWidth: 88,
        showsSeparator: token.styleMode == .fun,
        adaptiveActions: ownedActions == nil ? nil : navigationActions
      ) {
        HStack(spacing: 0) {
          Button {
            createConversation()
          } label: {
            NEChatCommonPresentation.iconView(
              imageName: "add_black",
              token: token,
              renderingMode: .original,
              size: CGSize(width: 18, height: 18),
              accessibilityLabel: NEChatUIKitSwiftUIBundle.localized("bot_sub_session_create_conversation", value: "Create conversation")
            )
          }
          .buttonStyle(.plain)
          .frame(width: 44, height: 44)
          .contentShape(Rectangle())

          Button {
            openRoute(viewModel.routeForSetting())
          } label: {
            NEChatCommonPresentation.commonIconView(
              imageName: "three_point",
              token: token,
              renderingMode: .original,
              size: CGSize(width: 17, height: 3),
              accessibilityLabel: NEChatUIKitSwiftUIBundle.localized("chat_setting", value: "Chat Setting")
            )
          }
          .buttonStyle(.plain)
          .frame(width: 44, height: 44)
          .contentShape(Rectangle())
        }
      }

      NEChatCommonPresentation.searchField(
        text: Binding(
          get: { viewModel.query },
          set: { viewModel.updateQuery($0) }
        ),
        placeholder: NEChatUIKitSwiftUIBundle.localized("bot_sub_session_search_hint", value: "Search sub-sessions"),
        token: token,
        height: 40
      )
      .padding(.top, 8)
      .padding(.horizontal, 16)

      Spacer()
        .frame(height: 12)

      ZStack {
        List {
          ForEach(viewModel.rows) { row in
            Button {
              openRoute(viewModel.routeForTopic(row))
            } label: {
              BotSubSessionRowView(row: row, token: token, query: viewModel.query)
            }
            .buttonStyle(.plain)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.white)
            .swipeActions {
              Button(role: .destructive) {
                beginWindowOrLegacyDelete(row: row)
              } label: {
                NEChatLocalIconLabel(
                  title: NEChatUIKitSwiftUIBundle.localized("operation_delete", value: "Delete"),
                  imageName: "op_delete",
                  token: token
                )
              }
              .tint(token.styleMode == .fun ? Color(hex: 0xE75E58) : Color(hex: 0xA8ABB6))

              Button {
                beginWindowOrLegacyRename(row: row)
              } label: {
                NEChatLocalIconLabel(
                  title: NEChatUIKitSwiftUIBundle.localized("bot_sub_session_rename_action", value: "Rename"),
                  imageName: "ai_edit",
                  token: token,
                  renderingMode: .original
                )
              }
              .tint(Color(hex: 0x337EFF))
            }
          }
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.immediately)
        .scrollContentBackground(.hidden)
        .background(pageBackground)

        contentOverlay
      }
    }
    .background(pageBackground.ignoresSafeArea())
    .navigationBarBackButtonHidden(true)
    .toolbar(.hidden, for: .navigationBar)
    .sheet(item: Binding(
      get: { ownedActions == nil ? viewModel.renameState : nil },
      set: { state in
        if ownedActions == nil, state == nil {
          viewModel.cancelRename()
        }
      }
    )) { _ in
      BotSubSessionRenameView(viewModel: viewModel, token: token)
        .neAdaptiveNavigationPage(nil)
        .presentationDetents([.height(220)])
        .presentationDragIndicator(.visible)
    }
    .neCommonConfirmationDialog(
      ownedActions == nil ? deleteDialogState : nil,
      onAction: handleDeleteDialogAction,
      onDismiss: {
        if ownedActions == nil { viewModel.cancelDelete() }
      }
    )
    .neCommonTransientOverlay(
      viewModel.toast?.presentationTarget == nil ? viewModel.toast : nil,
      placement: .top,
      topPadding: 12,
      onDismiss: { viewModel.consumeToast($0) }
    ) { toast in
      ChatToastView(toast: toast, token: token)
    }
    .overlay {
      if ownedActions != nil {
        BotSubSessionListSourceToast(viewModel: viewModel, sourceHostID: sourceHostID)
      }
    }
    .neAdaptivePageLifecycle(onAppear: {
      viewModel.onAppear()
      sourceHostID = UUID()
      sourceActions?.appear(sourceHostID)
    }, onDisappear: {
      if ownedActions != nil { viewModel.withdrawWindowDialogRequests() }
      sourceActions?.hide(sourceHostID)
      viewModel.onDisappear()
    })
    .neAdaptivePageLifecycleScope(sourceActions == nil ? nil : activeNavigationContext.map {
      .init(occurrenceID: sourceLifecycleID, isPresented: $0.isPresented)
    })
    .background {
      ZStack {
        NavigationLink(
          isActive: Binding(
            get: { presentedChatContext != nil },
            set: { isPresented in
              if !isPresented {
                presentedChatContext = nil
              }
            }
          )
        ) {
          if let context = presentedChatContext {
            ChatView(
              viewModel: ChatSessionViewModel(context: context, config: viewModel.config),
              token: token,
              onReplaceChatRoute: onRoute,
              onBotSubSessionRemoved: {
                viewModel.showCurrentTopicRemovedToast()
              }
            )
            .id(context.id)
            .environment(\.neCommonLocalBackAction, nil)
            .neAdaptiveNavigationPage(childNavigationContext)
          } else {
            EmptyView()
          }
        } label: {
          EmptyView()
        }

        NavigationLink(
          isActive: Binding(
            get: { presentedSettingContext != nil },
            set: { isPresented in
              if !isPresented {
                presentedSettingContext = nil
              }
            }
          )
        ) {
          if let context = presentedSettingContext {
            P2PSettingView(
              context: context,
              config: viewModel.config,
              token: token,
              networkOperationGuard: {
                viewModel.allowsNetworkOperation()
              },
              onBack: {
                presentedSettingContext = nil
              }
            )
            .id("botSubSessionSetting:\(context.id)")
            .environment(\.neCommonLocalBackAction, nil)
            .neAdaptiveNavigationPage(childNavigationContext)
          } else {
            EmptyView()
          }
        } label: {
          EmptyView()
        }
      }
      .hidden()
    }
    .background {
      if ownedActions != nil {
        BotSubSessionListWindowOverlay(viewModel: viewModel, token: token,
          pageID: sourceLifecycleID, sourceHostID: sourceHostID, sourceActions: sourceActions)
      }
    }
    .environment(\.neChatChildRouteBackAction, nil)
    .neAdaptiveNavigationPage(activeNavigationContext)
  }

  private var baseNavigationContext: NEAdaptiveNavigationContext? {
    navigationContext ?? inheritedNavigationContext
  }

  private var activeNavigationContext: NEAdaptiveNavigationContext? {
    var context = baseNavigationContext
    context?.isPresented = baseNavigationContext?.isPresented == true &&
      presentedChatContext == nil && presentedSettingContext == nil
    return context
  }

  private var childNavigationContext: NEAdaptiveNavigationContext? {
    var context = baseNavigationContext
    context?.depth += 1
    // 子页由自己的 mounted 决定可见性；父页被 push 覆盖后 mounted 会变 false。
    context?.isPresented = true
    return context
  }

  private var navigationActions: [NEAdaptiveNavigationAction] {
    [
      .init(label: NEChatCommonPresentation.imageNavigationAction(id: "botSubSession.create",
        title: NEChatUIKitSwiftUIBundle.localized("bot_sub_session_create_conversation", value: "Create conversation"),
        imageName: "add_black", imageSize: CGSize(width: 18, height: 18)), perform: createConversation),
      .init(label: NEChatCommonPresentation.imageNavigationAction(id: "botSubSession.setting",
        title: NEChatUIKitSwiftUIBundle.localized("chat_setting", value: "Chat Setting"),
        imageName: "three_point", imageSize: CGSize(width: 17, height: 3)),
        perform: { openRoute(viewModel.routeForSetting()) })
    ]
  }

  private func createConversation() {
    if let route = viewModel.routeForCreate() { openRoute(route) }
  }

  @ViewBuilder
  private var contentOverlay: some View {
    switch viewModel.phase {
    case .loading, .refreshing:
      NEChatCommonPresentation.loadingView(token: token)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(pageBackground)
    case .empty:
      emptyView
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(pageBackground)
    case .failed(let error):
      NEChatCommonPresentation.errorView(error, token: token) {
        viewModel.load(reset: true)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(pageBackground)
    default:
      EmptyView()
    }
  }

  private var emptyView: some View {
    VStack(spacing: 0) {
      Image(emptyImageName, bundle: NEBaseUIKitSwiftUIBundle.bundle)
        .renderingMode(.original)
        .resizable()
        .scaledToFit()
        .frame(width: 122, height: 91)

      Text(emptyTitle)
        .font(.system(size: 14))
        .foregroundColor(NEUIKitSwiftUIStyle.ColorToken.emptyTitle)
        .multilineTextAlignment(.center)
        .padding(.top, 8)

      if !viewModel.shouldShowSearchEmpty {
        Button {
            if let route = viewModel.routeForCreate() {
              openRoute(route)
          }
        } label: {
          Text(NEChatUIKitSwiftUIBundle.localized("bot_sub_session_create_conversation", value: "Create conversation"))
            .font(.system(size: 14))
            .foregroundColor(token.styleMode == .fun ? token.accentColor : .white)
            .frame(width: 96, height: 32)
            .background(token.styleMode == .fun ? Color.white : token.accentColor)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .padding(.top, 15)
      }
    }
    .padding(.top, 176)
    .padding(.horizontal, 24)
  }

  private var emptyImageName: String {
    if viewModel.shouldShowSearchEmpty {
      return token.styleMode == .fun ? "fun_emptyView" : "user_empty"
    }
    return token.styleMode == .fun ? "fun_user_empty" : "user_empty"
  }

  private var emptyTitle: String {
    viewModel.shouldShowSearchEmpty
      ? NEChatUIKitSwiftUIBundle.localized("bot_sub_session_search_empty", value: "No related sub-sessions found")
      : NEChatUIKitSwiftUIBundle.localized("bot_sub_session_empty", value: "No topics yet. Send a message to start one.")
  }

  private var pageBackground: Color {
    token.styleMode == .fun ? token.pageBackground : .white
  }

  private var deleteDialogState: NECommonDialogState? {
    guard let deleteState = viewModel.deleteState else {
      return nil
    }

    return NECommonDialogState(
      id: "botSubSessionDelete:\(deleteState.row.id)",
      title: NEChatUIKitSwiftUIBundle.localized("bot_sub_session_delete_title", value: "Topic deletion"),
      message: String(
        format: NEChatUIKitSwiftUIBundle.localized("bot_sub_session_delete_topic", value: "Delete topic \"%@\"?"),
        deleteState.row.title
      ),
      presentationStyle: .alert,
      actions: [
        NECommonDialogAction(
          id: "cancel",
          title: NEChatUIKitSwiftUIBundle.localized("cancel", value: "Cancel"),
          role: .cancel,
          isEnabled: !deleteState.isDeleting
        ),
        NECommonDialogAction(
          id: "delete",
          title: deleteState.isDeleting
            ? NEChatUIKitSwiftUIBundle.localized("deleting", value: "Deleting")
            : NEChatUIKitSwiftUIBundle.localized("operation_delete", value: "Delete"),
          imageName: "op_delete",
          imageBundle: NEChatUIKitSwiftUIBundle.bundle,
          role: .destructive,
          isEnabled: !deleteState.isDeleting
        ),
      ]
    )
  }

  private func beginWindowOrLegacyRename(row: BotSubSessionRowState) {
    guard ownedActions != nil else { viewModel.beginRename(row: row); return }
    withWindowDialogSource { vm, source in
      vm.beginWindowRename(row: row, actionIsCurrent: source.isCurrent)
    }
  }

  private func beginWindowOrLegacyDelete(row: BotSubSessionRowState) {
    guard ownedActions != nil else { viewModel.beginDelete(row: row); return }
    withWindowDialogSource { vm, source in
      vm.beginWindowDelete(row: row, actionIsCurrent: source.isCurrent)
    }
  }

  private func withWindowDialogSource(_ action: (BotSubSessionListViewModel, NEAdaptivePresentationSource) -> Void) {
    guard viewModel.config.isApplicationActiveProvider(),
          let source = sourceActions?.capture(sourceHostID) else { return }
    defer { source.finish() }
    action(viewModel, source)
  }

  private func handleDeleteDialogAction(_ action: NECommonDialogAction) {
    switch action.id {
    case "delete":
      viewModel.confirmDelete()
    default:
      viewModel.cancelDelete()
    }
  }

  private func openRoute(_ route: NEChatSwiftUIRoute) {
    switch route {
    case let .botSubSessionChat(context):
      if let ownedActions {
        guard let source = sourceActions?.capture(sourceHostID) else { return }
        defer { source.finish() }
        guard source.isCurrent() else { return }
        _ = ownedActions.open(source, route)
        return
      }
      presentedChatContext = context
    case let .userSetting(context):
      presentedSettingContext = context
    default:
      onRoute(route)
    }
  }
}

private struct BotSubSessionRowView: View {
  var row: BotSubSessionRowState
  var token: ChatThemeToken
  var query: String

  var body: some View {
    HStack(spacing: 12) {
      botSubSessionIcon

      VStack(alignment: .leading, spacing: 6) {
        titleView

        if !row.summary.isEmpty {
          MessageEmoticonTextView(
            text: row.summary,
            token: token,
            baseColor: token.secondaryTextColor
          )
            .font(.system(size: 14))
            .lineLimit(1)
            .truncationMode(.tail)
        }
      }

      Spacer(minLength: 12)

      if row.updateTime > 0 {
        Text(Self.dateText(row.updateTime))
          .font(.system(size: 12))
          .lineLimit(1)
          .fixedSize()
          .hidden()
      }
    }
    .padding(.horizontal, 16)
    .frame(height: rowHeight)
    .background(Color.white)
    .overlay(alignment: .topTrailing) {
      if row.updateTime > 0 {
        Text(Self.dateText(row.updateTime))
          .font(.system(size: 12))
          .foregroundColor(token.secondaryTextColor)
          .lineLimit(1)
          .fixedSize()
          .padding(.top, 17)
          .padding(.trailing, 16)
      }
    }
    .overlay(alignment: .bottomLeading) {
      if token.styleMode == .fun {
        Rectangle()
          .fill(Color(hex: 0xD8D8D8))
          .frame(height: 0.5)
          .padding(.leading, 70)
      }
    }
  }

  @ViewBuilder
  private var titleView: some View {
    let highlights = ChatMessageMapper.keywordHighlights(in: row.title, keyword: query)
    if highlights.isEmpty {
      Text(row.title)
        .font(.system(size: 16, weight: .semibold))
        .foregroundColor(token.incomingTextColor)
        .lineLimit(1)
        .truncationMode(.tail)
    } else {
      MessageHighlightedTextView(
        text: row.title,
        highlights: highlights,
        token: token,
        baseColor: token.incomingTextColor,
        keywordColor: token.accentColor
      )
      .font(.system(size: 16, weight: .semibold))
      .lineLimit(1)
      .truncationMode(.tail)
    }
  }

  @ViewBuilder
  private var botSubSessionIcon: some View {
    Image("bot_sub_session_icon", bundle: NEChatUIKitSwiftUIBundle.bundle)
      .resizable()
      .scaledToFit()
      .frame(width: 42, height: 42)
      .overlay(alignment: .topTrailing) {
        if row.hasUnread {
          Circle()
            .fill(token.warningColor)
            .frame(width: 8, height: 8)
            .padding(.top, 2)
            .padding(.trailing, 2)
            .accessibilityLabel(NEChatUIKitSwiftUIBundle.localized("chat_message_unread", value: "Unread"))
        }
      }
      .accessibilityHidden(true)
  }

  private var rowHeight: CGFloat {
    token.styleMode == .fun ? 64 : 68
  }

  private static func dateText(_ time: TimeInterval) -> String {
    ChatUnitFormatter.conversationTimeText(time)
  }
}

private struct BotSubSessionRenameView: View {
  @ObservedObject var viewModel: BotSubSessionListViewModel
  var token: ChatThemeToken

  var body: some View {
    VStack(spacing: 16) {
      Text(NEChatUIKitSwiftUIBundle.localized("bot_sub_session_rename", value: "Rename"))
        .font(.system(size: 16, weight: .semibold))
        .foregroundColor(token.incomingTextColor)
        .frame(maxWidth: .infinity, alignment: .leading)

      NEChatCommonPresentation.formTextField(
        title: nil,
        text: Binding(
          get: { viewModel.renameState?.name ?? "" },
          set: { viewModel.updateRenameName($0) }
        ),
        placeholder: NEChatUIKitSwiftUIBundle.localized("bot_sub_session_input_name", value: "Please enter a name"),
        token: token,
        error: viewModel.renameState?.error,
        isEnabled: viewModel.renameState?.isSaving != true,
        submitLabel: .done,
        backgroundCornerRadius: token.controlCornerRadius,
        characterLimit: 20
      ) {
        viewModel.submitRename()
      }

      HStack(spacing: 12) {
        NEChatCommonPresentation.actionButton(
          title: NEChatUIKitSwiftUIBundle.localized("cancel", value: "Cancel"),
          token: token,
          style: .secondary,
          isEnabled: viewModel.renameState?.isSaving != true,
          minHeight: 40
        ) {
          viewModel.cancelRename()
        }

        NEChatCommonPresentation.actionButton(
          title: NEChatUIKitSwiftUIBundle.localized("confirm", value: "Confirm"),
          token: token,
          isEnabled: viewModel.renameState?.isSaving != true,
          isLoading: viewModel.renameState?.isSaving == true,
          minHeight: 40
        ) {
          viewModel.submitRename()
        }
      }
    }
    .padding(20)
    .background(token.panelItemBackground)
  }
}

/// Reads the effective mounted page context after the List's navigation modifier.
private struct BotSubSessionListWindowOverlay: View {
  @Environment(\.neCommonWindowOverlayPresentationID) private var presentationID
  @ObservedObject var viewModel: BotSubSessionListViewModel
  let token: ChatThemeToken
  let pageID: UUID
  let sourceHostID: UUID
  let sourceActions: NEAdaptivePageSourceActions?

  var body: some View {
    let vm = viewModel, actions = sourceActions, host = sourceHostID, theme = token
    let isCurrentSource: @MainActor () -> Bool = { [weak vm] in
      guard vm != nil, let source = actions?.capture(host) else { return false }
      defer { source.finish() }
      return source.isCurrent()
    }
    if let presentationID, let state = vm.renameState,
       let origin = vm.windowDialogOrigin(occurrenceID: state.presentationOccurrenceID, sourceOccurrenceID: host) {
      let isExpected: @MainActor (BotSubSessionListViewModel) -> Bool = {
        $0.windowDialogOrigin(occurrenceID: origin.dialogOccurrenceID, sourceOccurrenceID: host) == origin &&
          $0.renameState?.presentationOccurrenceID == origin.dialogOccurrenceID
      }
      let perform: (@MainActor (BotSubSessionListViewModel, NEAdaptivePresentationSource) -> Void) -> Void = { [weak vm] action in
        guard let vm, isExpected(vm), vm.config.isApplicationActiveProvider(),
              let source = actions?.capture(host) else { return }
        defer { source.finish() }
        guard source.isCurrent() else { return }
        action(vm, source)
      }
      let target: ChatToastPresentationTarget = theme.styleMode == .fun
        ? .sourceCenter(origin, endsRenameFocus: true) : .window(origin)
      let ui = BotSubSessionWindowRequestUI(toastTarget: target, isCurrentSource: isCurrentSource)
      let name = Binding<String>(get: { [weak vm] in
        guard let vm, isExpected(vm) else { return "" }
        return vm.renameState?.name ?? ""
      }, set: { value in perform { vm, _ in vm.updateWindowRenameName(value, origin: origin) } })
      let toast = vm.toast.flatMap { vm.isCurrentWindowToast($0, sourceOccurrenceID: host) ? $0 : nil }
      Color.clear.allowsHitTesting(false)
        .neCommonWindowOverlay(identity: .init(presentationID: presentationID,
          pageID: pageID, activationID: origin.dialogOccurrenceID, kind: "bot.rename"), withdraw: { [weak vm] in
            vm?.cancelWindowRename(origin: origin)
          }) { size in
            BotSubSessionWindowRenameDialog(name: name, origin: origin, toast: toast,
              token: theme, windowSize: size,
              onCancel: { perform { vm, _ in vm.cancelWindowRename(origin: origin) } },
              onSave: { perform { vm, source in vm.submitWindowRename(ui, actionIsCurrent: source.isCurrent) } },
              onDismissToast: { [weak vm] value in
                guard value.presentationTarget?.origin == origin else { return }
                vm?.consumeToast(value)
              })
          }
    } else if let presentationID, let state = vm.deleteState,
              let origin = vm.windowDialogOrigin(occurrenceID: state.presentationOccurrenceID, sourceOccurrenceID: host) {
      let title = state.row.title
      let isExpected: @MainActor (BotSubSessionListViewModel) -> Bool = {
        $0.windowDialogOrigin(occurrenceID: origin.dialogOccurrenceID, sourceOccurrenceID: host) == origin &&
          $0.deleteState?.presentationOccurrenceID == origin.dialogOccurrenceID
      }
      let perform: (@MainActor (BotSubSessionListViewModel, NEAdaptivePresentationSource) -> Void) -> Void = { [weak vm] action in
        guard let vm, isExpected(vm), vm.config.isApplicationActiveProvider(),
              let source = actions?.capture(host) else { return }
        defer { source.finish() }
        guard source.isCurrent() else { return }
        action(vm, source)
      }
      let ui = BotSubSessionWindowRequestUI(
        toastTarget: .sourceCenter(origin, endsRenameFocus: false), isCurrentSource: isCurrentSource)
      Color.clear.allowsHitTesting(false)
        .neCommonWindowOverlay(identity: .init(presentationID: presentationID,
          pageID: pageID, activationID: origin.dialogOccurrenceID, kind: "bot.delete"), withdraw: { [weak vm] in
            vm?.cancelWindowDelete(origin: origin)
          }) { size in
            BotSubSessionWindowDeleteDialog(
              title: NEChatUIKitSwiftUIBundle.localized("bot_sub_session_delete_title", value: "Topic deletion"),
              message: String(format: NEChatUIKitSwiftUIBundle.localized("bot_sub_session_delete_topic", value: "Delete topic \"%@\"?"), title),
              token: theme, windowSize: size,
              onCancel: { perform { vm, _ in vm.cancelWindowDelete(origin: origin) } },
              onDelete: { perform { vm, source in vm.confirmWindowDelete(ui, actionIsCurrent: source.isCurrent) } })
          }
    }
  }
}

/// Source-center toasts stay below the full-window scrim, on the original page root.
private struct BotSubSessionListSourceToast: View {
  @Environment(\.neAdaptiveNavigationContext) private var context
  @Environment(\.neAdaptiveViewport) private var viewport
  @ObservedObject var viewModel: BotSubSessionListViewModel
  let sourceHostID: UUID

  var body: some View {
    let vm = viewModel
    let toast: ChatToastState? = {
      guard context?.isEnabled == true, context?.isPresented == true,
            viewport?.isPresented == true, let value = vm.toast,
            case .sourceCenter? = value.presentationTarget,
            vm.isCurrentWindowToast(value, sourceOccurrenceID: sourceHostID) else { return nil }
      return value
    }()
    BotSubSessionOwnedToastCanvas(toast: toast, onDismiss: { [weak vm] in vm?.consumeToast($0) })
  }
}
