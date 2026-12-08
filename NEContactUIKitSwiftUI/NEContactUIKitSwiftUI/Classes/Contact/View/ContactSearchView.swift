// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import NEChatUIKitSwiftUI
import NEBaseUIKitSwiftUI
import NETeamUIKitSwiftUI
import NIMSDK
import SwiftUI

public struct ContactSearchView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.neCommonLocalBackAction) private var localBackAction
  @Environment(\.neAdaptiveNavigationContext) private var navigationContext
  @Environment(\.neAdaptivePageSourceActions) private var sourceActions
  @Environment(\.neChatOwnedPresentationActions) private var ownedActions
  @StateObject private var viewModel: ContactSearchViewModel
  private enum Destination {
    case request(ContactRouteRequest)
    case botSubSessions(ChatSessionContext)
  }
  @State private var route: Destination?
  @State private var sourceHostID = UUID()
  @State private var sourceLifecycleID = UUID()
  private let token: ContactThemeToken
  private let onOpenChat: ((String, String) -> Void)?

  @MainActor
  public init(token: ContactThemeToken) {
    _viewModel = StateObject(wrappedValue: ContactSearchViewModel())
    self.token = token
    self.onOpenChat = nil
  }

  public init(viewModel: ContactSearchViewModel,
              token: ContactThemeToken,
              onOpenChat: ((String, String) -> Void)? = nil) {
    _viewModel = StateObject(wrappedValue: viewModel)
    self.token = token
    self.onOpenChat = onOpenChat
  }

  public var body: some View {
    VStack(spacing: 0) {
      ContactSubpageHeaderView(
        title: NEContactUIKitSwiftUIBundle.localized("search", value: "Search"),
        token: token,
        onBack: { if let localBackAction { localBackAction() } else { dismiss() } }
      )

      searchField

      content
    }
    .background(token.pageBackground)
    .navigationBarBackButtonHidden(true)
    .toolbar(.hidden, for: .navigationBar)
    .neAdaptivePageLifecycle(onAppear: {
      viewModel.onAppear()
      sourceHostID = UUID()
      sourceActions?.appear(sourceHostID)
    }, onDisappear: { sourceActions?.hide(sourceHostID) })
    .neAdaptivePageLifecycleScope(sourceActions == nil ? nil : activeNavigationContext.map {
      .init(occurrenceID: sourceLifecycleID, isPresented: $0.isPresented)
    })
    .navigationDestination(isPresented: routeIsPresentedBinding) {
      if case .userInfo(let accountId, let isCurrentUser) = contactRoute?.kind {
        ContactUserInfoView(
          viewModel: ContactUserInfoViewModel(accountId: accountId, isCurrentUser: isCurrentUser),
          token: token,
          clipboardService: NECommonClipboardServiceCenter.shared.current(),
          onOpenChat: onOpenChat, navigationContext: childNavigationContext,
          onOpenBotSubSessionList: { route = .botSubSessions($0) }
        )
        .toolbar(.hidden, for: .tabBar)
        .environment(\.neCommonLocalBackAction, nil)
      } else if case .chat(let accountId, let title) = contactRoute?.kind {
        let conversationId = V2NIMConversationIdUtil.p2pConversationId(accountId) ?? accountId
        let chatConfig = currentChatConfig()
        ChatView(
          viewModel: ChatSessionViewModel(
            context: ChatSessionContext(
              kind: .p2p,
              conversationId: conversationId,
              title: title,
              sessionId: accountId,
              sessionName: title
            ),
            config: chatConfig
          ),
          token: chatConfig.themeToken
        )
        .toolbar(.hidden, for: .tabBar)
        .environment(\.neCommonLocalBackAction, nil)
        .neAdaptiveNavigationPage(childNavigationContext)
      } else if case .teamChat(let teamId, let title) = contactRoute?.kind {
        let conversationId = V2NIMConversationIdUtil.teamConversationId(teamId) ?? teamId
        let chatConfig = currentChatConfig()
        ChatView(
          viewModel: ChatSessionViewModel(
            context: ChatSessionContext(
              kind: .team,
              conversationId: conversationId,
              title: title,
              sessionId: teamId,
              sessionName: title
            ),
            config: chatConfig
          ),
          token: chatConfig.themeToken
        )
        .toolbar(.hidden, for: .tabBar)
        .environment(\.neCommonLocalBackAction, nil)
        .neAdaptiveNavigationPage(childNavigationContext)
      } else if case .team(let teamId) = contactRoute?.kind {
        let teamConfig = currentTeamConfig()
        TeamSettingView(
          teamId: teamId,
          style: teamConfig.styleMode,
          token: teamConfig.themeToken,
          config: teamConfig
        )
        .toolbar(.hidden, for: .tabBar)
        .environment(\.neCommonLocalBackAction, nil)
        .neAdaptiveNavigationPage(childNavigationContext)
      } else if case let .botSubSessions(context) = route {
        BotSubSessionListView(viewModel: BotSubSessionListViewModel(context: context,
          config: currentChatConfig(), networkOperationGuard: { NEContactNetworkGuard.allowsNetworkOperation }),
          token: currentChatConfig().themeToken, navigationContext: childNavigationContext,
          onRoute: { _ in })
          .environment(\.neCommonLocalBackAction, { route = nil })
      }
    }
    .neCommonTransientOverlay(viewModel.toast, placement: .top, topPadding: 52, onDismiss: { viewModel.consumeToast($0) }) { toast in
      Text(toast.message)
        .font(.system(size: 14))
        .foregroundColor(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
    .neAdaptiveNavigationPage(activeNavigationContext)
  }

  private var contactRoute: ContactRouteRequest? {
    if case let .request(request) = route { return request }
    return nil
  }

  private var activeNavigationContext: NEAdaptiveNavigationContext? {
    var context = navigationContext
    context?.isPresented = navigationContext?.isPresented == true && route == nil
    return context
  }

  private var childNavigationContext: NEAdaptiveNavigationContext? {
    var context = navigationContext
    context?.depth += 1
    // 子页由自己的 mounted 决定可见性；父页被 push 覆盖后 mounted 会变 false。
    context?.isPresented = true
    return context
  }

  private func select(_ row: ContactSearchRowState) {
    guard let ownedActions else {
      viewModel.select(row) { route = .request($0) }
      return
    }
    guard let source = sourceActions?.capture(sourceHostID) else { return }
    viewModel.select(row, mayHandleResult: { source.isCurrent() }, didFinish: { source.finish() }) { request in
      guard source.isCurrent() else { return }
      switch request.kind {
      case let .chat(accountID, title):
        guard let conversationID = V2NIMConversationIdUtil.p2pConversationId(accountID) else { return }
        _ = ownedActions.open(source, .p2pChat(.init(kind: .p2p,
          conversationId: conversationID, title: title, sessionId: accountID, sessionName: title)))
      case let .teamChat(teamID, title):
        guard let conversationID = V2NIMConversationIdUtil.teamConversationId(teamID) else { return }
        _ = ownedActions.open(source, .teamChat(.init(kind: .team,
          conversationId: conversationID, title: title, sessionId: teamID, sessionName: title)))
      default:
        route = .request(request)
      }
    }
  }

  private var searchField: some View {
    NECommonSearchFieldView(
      text: Binding(
        get: { viewModel.query },
        set: { viewModel.updateQuery($0) }
      ),
      placeholder: NEContactUIKitSwiftUIBundle.localized("search_keyword", value: "Enter and search..."),
      height: token.styleMode == .fun ? 36 : 32,
      horizontalPadding: 12,
      onClear: { viewModel.clearQuery() }
    )
    .padding(.horizontal, token.styleMode == .fun ? 8 : 20)
    .padding(.top, token.styleMode == .fun ? 12 : 20)
    .padding(.bottom, token.styleMode == .fun ? 12 : 20)
    .neCommonTheme(NEContactCommonPresentation.searchTheme(for: token))
  }

  @ViewBuilder
  private var content: some View {
    switch viewModel.phase {
    case .idle, .loading:
      NECommonLoadingView(title: NEChatUIKitSwiftUIBundle.localized("loading", value: "Loading"))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .neCommonTheme(NEContactCommonPresentation.commonTheme(for: token))
    case .failed(let message):
      NECommonErrorStateView(
        state: NECommonErrorState(textKey: "network_error", fallbackText: message, severity: .warning, retryable: true),
        retry: { viewModel.load() }
      )
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .neCommonTheme(NEContactCommonPresentation.commonTheme(for: token))
    case .loaded:
      if viewModel.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        Spacer()
      } else if viewModel.sections.isEmpty {
        NECommonEmptyStateView(
          state: NECommonEmptyState(
            titleKey: "contact_user_not_exist",
            fallbackTitle: NEContactUIKitSwiftUIBundle.localized("user_not_exist", value: "User not found"),
            imageKind: .user
          )
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .neCommonTheme(NEContactCommonPresentation.commonTheme(for: token))
      } else {
        ScrollView {
          LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
            ForEach(viewModel.sections) { section in
              Section {
                ForEach(section.rows) { row in
                  ContactSearchRowView(row: row, token: token)
                    .onTapGesture {
                      select(row)
                    }
                    .overlay(alignment: .bottom) {
                      Rectangle()
                        .fill(token.rowSeparatorColor)
                        .frame(height: token.styleMode == .fun ? 0.5 : 1)
                        .padding(.leading, token.rowHorizontalPadding + token.avatarSize + 12)
                    }
                }
              } header: {
                ContactSearchSectionHeaderView(title: section.title, token: token)
              }
            }
          }
        }
        .id(viewModel.query.trimmingCharacters(in: .whitespacesAndNewlines))
        .scrollDismissesKeyboard(.immediately)
        .background(token.pageBackground)
      }
    }
  }

  private var routeIsPresentedBinding: Binding<Bool> {
    Binding(
      get: { route != nil },
      set: { isPresented in
        if !isPresented {
          route = nil
        }
      }
    )
  }

  private func currentChatConfig() -> ChatSwiftUIConfig {
    var config = ChatSwiftUIConfigCenter.shared.current()
    config.styleMode = token.styleMode == .fun ? .fun : .normal
    return config
  }

  private func currentTeamConfig() -> NETeamSwiftUIConfig {
    var config = NETeamSwiftUIConfigCenter.shared.current()
    config.styleMode = token.styleMode == .fun ? .fun : .normal
    return config
  }
}

private struct ContactSearchRowView: View {
  var row: ContactSearchRowState
  var token: ContactThemeToken

  var body: some View {
    HStack(spacing: 12) {
      NECommonAvatarView(
        imageURL: row.avatar.imageURL,
        initials: row.avatar.initials,
        size: token.avatarSize,
        cornerRadius: token.avatarCornerRadius,
        hashID: row.avatar.hashID
      )
      .neCommonTheme(NEContactCommonPresentation.commonTheme(for: token))

      VStack(alignment: .leading, spacing: 4) {
        NETextSearchHighlightView(
          text: row.title,
          matchRange: row.highlightedTitleRange.map { NSRange($0, in: row.title) },
          font: .system(size: token.styleMode == .fun ? 17 : 14),
          baseColor: token.primaryTextColor
        )
        if let subtitle = row.subtitle, !subtitle.isEmpty {
          NETextSearchHighlightView(
            text: subtitle,
            matchRange: row.highlightedSubtitleRange.map { NSRange($0, in: subtitle) },
            font: .system(size: 12),
            baseColor: token.secondaryTextColor
          )
        }
      }

      Spacer(minLength: 8)
    }
    .frame(height: token.styleMode == .fun ? 74 : 60)
    .padding(.leading, token.rowHorizontalPadding)
    .padding(.trailing, 16)
    .background(token.rowBackground)
    .contentShape(Rectangle())
  }

}

private struct ContactSearchSectionHeaderView: View {
  var title: String
  var token: ContactThemeToken

  var body: some View {
    Text(title)
      .font(.system(size: token.styleMode == .fun ? 14 : 13))
      .foregroundColor(token.tertiaryTextColor)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.leading, token.styleMode == .fun ? 16 : 20)
      .frame(height: token.styleMode == .fun ? 38 : 30)
      .background(token.rowBackground)
  }
}
