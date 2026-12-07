// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import NEChatKit
import NEChatUIKitSwiftUI
import NEBaseUIKitSwiftUI
import NETeamUIKitSwiftUI
import NIMSDK
import SwiftUI

public struct ContactListView: View {
  @Environment(\.contactPresentationActions) private var presentationActions
  @Environment(\.neAdaptiveViewport) private var adaptiveViewport
  @Environment(\.neAdaptiveSectionID) private var adaptiveSectionID
  @StateObject private var viewModel: ContactListViewModel
  @State private var searchText = ""
  @State private var fallbackRoute: ContactRouteRequest?
  @State private var lastIndexScrollTitle: String?
  @State private var chatPushAccountId: String?
  @State private var chatPushTitle: String?
  @State private var teamChatPushTeamId: String?
  @State private var teamChatPushTitle: String?
  private let token: ContactThemeToken


  @MainActor
  public init(viewModel: ContactListViewModel,
              token: ContactThemeToken? = nil) {
    _viewModel = StateObject(wrappedValue: viewModel)
    self.token = token ?? viewModel.config.themeToken
  }

  /// 折叠屏展开竖屏：通讯录顶部按钮落进系统侧边状态区，按 Swift 的做法改由侧栏承载。
  @ObservedObject private var railActionCenter = NEAdaptiveRailHeaderActionCenter.shared

  /// 侧栏动作真的挂上了才隐藏页内按钮；注册失败时保留页内按钮，避免“按钮消失”。
  private var railHeaderActionsAttached: Bool {
    usesRailHeaderActions && !railActionCenter.actions(forSection: adaptiveSectionID).isEmpty
  }

  private var usesRailHeaderActions: Bool {
    adaptiveViewport?.migratesHeaderActionsToRail == true
  }

  private var railHeaderActionsKey: String {
    let config = viewModel.config
    return "\(usesRailHeaderActions)|\(token.styleMode)|\(config.showTitleBar)|\(config.showSearchEntry)|\(config.showAddEntry)"
  }

  private func syncRailHeaderActions() {
    guard usesRailHeaderActions, viewModel.config.showTitleBar else {
      NEAdaptiveRailHeaderActionCenter.shared.clear(owner: "contactHeader")
      return
    }
    var actions = [NEAdaptiveRailHeaderAction]()
    if token.styleMode == .normal, viewModel.config.showSearchEntry {
      actions.append(NEAdaptiveRailHeaderAction(
        id: "contact.search",
        title: NEContactUIKitSwiftUIBundle.localized("search", value: "Search"),
        systemImage: "magnifyingglass",
        isRootPageAction: true
      ) {
        viewModel.openSearchContact()
      })
    }
    if viewModel.config.showAddEntry {
      actions.append(NEAdaptiveRailHeaderAction(
        id: "contact.add",
        title: NEContactUIKitSwiftUIBundle.localized("add_friend", value: "Add Contacts"),
        systemImage: "plus",
        isRootPageAction: true
      ) {
        viewModel.openAddFriend()
      })
    }
    NEAdaptiveRailHeaderActionCenter.shared.set(actions, owner: "contactHeader", sectionID: adaptiveSectionID)
  }

  public var body: some View {
    VStack(spacing: 0) {
      if viewModel.config.showTitleBar {
        ContactHeaderView(
          title: viewModel.config.title ?? NEContactUIKitSwiftUIBundle.localized("contact", value: "Contacts"),
          config: viewModel.config,
          token: token,
          onSearch: viewModel.openSearchContact,
          onAdd: viewModel.openAddFriend,
          hidesNavigationActions: railHeaderActionsAttached
        )
      }

      if shouldShowInlineSearchEntry {
        searchField
      }

      content
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(token.pageBackground)
    .navigationBarBackButtonHidden(true)
    .toolbar(.hidden, for: .navigationBar)
    .navigationDestination(isPresented: fallbackRouteIsPresentedBinding) {
      if let route = fallbackRoute {
        ContactRouteDestinationView(request: route, token: token,
                                   onRouteRequest: { kind in
          switch kind {
          case .chat(let accountId, let title):
            chatPushAccountId = accountId
            chatPushTitle = title
          case .teamChat(let teamId, let title):
            teamChatPushTeamId = teamId
            teamChatPushTitle = title
            return
          default:
            break
          }
          fallbackRoute = nil
        },
                                   searchPageProvider: viewModel.config.searchPageProvider)
          .contactPresentationActions(nil)
          .neAdaptivePageLifecycleScope(nil)
          .neContactHideTabBarOnSubpage()
      }
    }
    .navigationDestination(isPresented: chatPushIsPresentedBinding) {
      if let accountId = chatPushAccountId {
        let conversationId = V2NIMConversationIdUtil.p2pConversationId(accountId) ?? accountId
        let chatConfig = makeChatConfig()
        ChatView(
          viewModel: ChatSessionViewModel(
            context: ChatSessionContext(kind: .p2p, conversationId: conversationId, title: chatPushTitle ?? accountId, sessionId: accountId, sessionName: chatPushTitle ?? accountId),
            config: chatConfig
          ),
          token: chatConfig.themeToken
        )
          .contactPresentationActions(nil)
          .neAdaptivePageLifecycleScope(nil)
          .neContactHideTabBarOnSubpage()
      }
    }
    .navigationDestination(isPresented: teamChatPushIsPresentedBinding) {
      if let teamId = teamChatPushTeamId {
        let conversationId = V2NIMConversationIdUtil.teamConversationId(teamId) ?? teamId
        let chatConfig = makeChatConfig()
        ChatView(
          viewModel: ChatSessionViewModel(
            context: ChatSessionContext(kind: .team, conversationId: conversationId, title: teamChatPushTitle, sessionId: teamId, sessionName: teamChatPushTitle),
            config: chatConfig
          ),
          token: chatConfig.themeToken
        )
          .contactPresentationActions(nil)
          .neAdaptivePageLifecycleScope(nil)
          .neContactHideTabBarOnSubpage()
      }
    }
    .neAdaptivePageLifecycle(onAppear: {
      viewModel.onAppear()
      syncRailHeaderActions()
    }, onDisappear: {
      viewModel.onDisappear()
      NEAdaptiveRailHeaderActionCenter.shared.clear(owner: "contactHeader")
    })
    .onChange(of: railHeaderActionsKey) { _ in
      syncRailHeaderActions()
    }
    .onChange(of: adaptiveViewport?.revision) { _ in
      // 旋转/分栏几何变化后重新同步侧栏动作，不能等下一次 tab 切换。
      syncRailHeaderActions()
    }
    .onChange(of: usesRailHeaderActions) { _ in
      // 旋转导致是否迁移翻转时立即同步；横屏回去要清掉侧栏动作，避免页内/侧栏重复。
      syncRailHeaderActions()
    }
    .onAppear {
      // 首次布局的 viewport 可能晚于 onAppear 就绪，下一轮 runloop 再兜一次。
      DispatchQueue.main.async { syncRailHeaderActions() }
    }

    .onChange(of: searchText) { text in
      viewModel.setSearchText(text)
    }
    .onChange(of: viewModel.state.pendingRoute) { route in
      guard let route else {
        return
      }
      if let presentationActions {
        presentationActions.open(route)
      } else {
        fallbackRoute = route
      }
      viewModel.consumePendingRoute()
    }
    .neCommonTransientOverlay(
      viewModel.state.toast,
      placement: .top,
      topPadding: 52,
      onDismiss: { viewModel.consumeToast($0) }
    ) { toast in
      Text(toast.message)
        .font(.system(size: 14))
        .foregroundColor(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
  }

  private func makeChatConfig() -> ChatSwiftUIConfig {
    var config = ChatSwiftUIConfigCenter.shared.current()
    config.styleMode = token.styleMode == .fun ? .fun : .normal
    return config
  }

  private var fallbackRouteIsPresentedBinding: Binding<Bool> {
    Binding(
      get: { presentationActions == nil && fallbackRoute != nil },
      set: { isPresented in
        if !isPresented {
          fallbackRoute = nil
        }
      }
    )
  }

  private var chatPushIsPresentedBinding: Binding<Bool> {
    Binding(
      get: { presentationActions == nil && chatPushAccountId != nil },
      set: { isPresented in
        if !isPresented {
          chatPushAccountId = nil
          chatPushTitle = nil
        }
      }
    )
  }

  private var teamChatPushIsPresentedBinding: Binding<Bool> {
    Binding(
      get: { presentationActions == nil && teamChatPushTeamId != nil },
      set: { isPresented in
        if !isPresented {
          teamChatPushTeamId = nil
          teamChatPushTitle = nil
        }
      }
    )
  }

  @ViewBuilder
  private var content: some View {
    switch viewModel.state.phase {
    case .idle, .loading:
      NECommonLoadingView(title: NEChatUIKitSwiftUIBundle.localized("loading", value: "Loading"))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .neCommonTheme(NEContactCommonPresentation.commonTheme(for: token))
    case .failed(let message):
      NECommonErrorStateView(
        state: NECommonErrorState(
          textKey: "network_error",
          fallbackText: message,
          severity: .warning,
          retryable: true
        ),
        retry: {
          viewModel.loadInitial()
        }
      )
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .neCommonTheme(NEContactCommonPresentation.commonTheme(for: token))
    case .loaded:
      list
    }
  }

  private var list: some View {
    let visibleSections = viewModel.state.visibleSections
    let showsFriendEmptyOverlay = !visibleSections.contains { section in
      section.entries.contains { $0.kind == .friend }
    }
    let isSearchEmpty = searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

    return ScrollViewReader { proxy in
      ZStack(alignment: .trailing) {
        ScrollView {
          LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
            ForEach(visibleSections) { section in
              Section {
                ForEach(section.entries, id: \.contactListRenderID) { entry in
                  ContactRowView(
                    entry: entry,
                    token: token,
                    showsOnlineStatus: viewModel.showsOnlineStatus
                  )
                    .onTapGesture {
                      viewModel.select(entry)
                    }
                    .overlay(alignment: .bottom) {
                      Rectangle()
                        .fill(token.rowSeparatorColor)
                        .frame(height: 1)
                        .padding(.leading, token.rowHorizontalPadding + token.avatarSize + 12)
                    }
                }
              } header: {
                if !section.title.isEmpty {
                  ContactSectionHeaderView(title: section.title, token: token)
                    .id(section.title)
                }
              }
            }

            Color.clear
              .frame(height: 12)
          }
          // 让出右侧索引轨道，避免行尾箭头与字母索引贴在一起（对齐 Swift 原生 section index）。
          .padding(.trailing, ContactIndexBarView.laneWidth)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(token.pageBackground)

        if showsFriendEmptyOverlay {
          NECommonEmptyStateView(
            state: NECommonEmptyState(
              titleKey: "no_friend",
              fallbackTitle: NEContactUIKitSwiftUIBundle.localized("no_friend", value: "No Contact"),
              imageKind: .user
            )
          )
          .allowsHitTesting(false)
          .padding(.top, emptyFriendOverlayTopPadding)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
          .neCommonTheme(NEContactCommonPresentation.commonTheme(for: token))
        }

        if !viewModel.state.indexTitles.isEmpty && isSearchEmpty {
          ContactIndexBarView(titles: viewModel.state.indexTitles, token: token) { title in
            if let scrollTitle = ContactSectionBuilder.scrollTitle(
              for: title,
              sections: visibleSections,
              previousTitle: lastIndexScrollTitle
            ) {
              lastIndexScrollTitle = scrollTitle
              withAnimation(.easeInOut(duration: 0.18)) {
                proxy.scrollTo(scrollTitle, anchor: .top)
              }
            }
          }
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var emptyFriendOverlayTopPadding: CGFloat {
    UIScreen.main.bounds.width / 2
  }

  private var shouldShowInlineSearchEntry: Bool {
    token.styleMode == .fun && viewModel.config.showSearchEntry
  }

  private var searchField: some View {
    Button {
      viewModel.openSearchContact()
    } label: {
      HStack(spacing: 8) {
        Image("fun_search", bundle: NEBaseUIKitSwiftUIBundle.bundle)
          .renderingMode(.original)
          .resizable()
          .scaledToFit()
          .frame(width: 16, height: 16)

        Text(NEContactUIKitSwiftUIBundle.localized("search", value: "Search"))
          .font(.system(size: 16))
          .foregroundColor(token.secondaryTextColor)
          .lineLimit(1)
      }
      .frame(maxWidth: .infinity, minHeight: 36)
      .padding(.horizontal, 12)
      .background(Color.white, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
    .buttonStyle(.plain)
    .padding(.horizontal, 8)
    .padding(.top, 12)
    .padding(.bottom, 12)
    .neCommonTheme(NEContactCommonPresentation.searchTheme(for: token))
  }
}

private extension View {
  func neContactHideTabBarOnSubpage() -> some View {
    self.neCommonRequestsTabBarHidden()
  }
}

public struct ContactRouteDestinationView: View {
  var request: ContactRouteRequest
  var token: ContactThemeToken
  var onRouteRequest: ((ContactRouteRequest.Kind) -> Void)?
  var searchPageProvider: ((ContactThemeToken, @escaping (ContactRouteRequest.Kind) -> Void) -> AnyView)?

  public init(request: ContactRouteRequest, token: ContactThemeToken,
              onRouteRequest: ((ContactRouteRequest.Kind) -> Void)? = nil,
              searchPageProvider: ((ContactThemeToken, @escaping (ContactRouteRequest.Kind) -> Void) -> AnyView)? = nil) {
    self.request = request; self.token = token
    self.onRouteRequest = onRouteRequest
    self.searchPageProvider = searchPageProvider
  }

  public var body: some View {
    switch request.kind {
    case .addFriend:
      ContactFindFriendView(token: token, onOpenChat: { chatAccountId, chatTitle in
        onRouteRequest?(.chat(accountId: chatAccountId, title: chatTitle))
      })
    case .searchContact:
      // 对齐 Swift：通讯录搜索复用会话搜索（好友/讨论组/群）；宿主未注入时退回用户搜索。
      if let searchPageProvider {
        searchPageProvider(token) { kind in onRouteRequest?(kind) }
      } else {
        ContactSearchView(viewModel: ContactSearchViewModel(), token: token, onOpenChat: { chatAccountId, chatTitle in
          onRouteRequest?(.chat(accountId: chatAccountId, title: chatTitle))
        })
      }
    case .validation:
      ValidationListView(viewModel: ValidationListViewModel(), token: token)
    case .blackList:
      BlackListView(viewModel: BlackListViewModel(), token: token)
    case .teamList:
      ContactTeamListChatHostView(token: token)
    case .aiUserList:
      AIUserListView(viewModel: AIUserListViewModel(), token: token, onOpenChat: { chatAccountId, chatTitle in
        onRouteRequest?(.chat(accountId: chatAccountId, title: chatTitle))
      })
    case .aiRobotList:
      ContactAIRobotListHostView(token: token)
    case .userInfo(let accountId, let isCurrentUser):
      ContactUserInfoView(
        viewModel: ContactUserInfoViewModel(accountId: accountId, isCurrentUser: isCurrentUser),
        token: token,
        onOpenChat: { chatAccountId, chatTitle in
          onRouteRequest?(.chat(accountId: chatAccountId, title: chatTitle))
        }
      )
    case .team(let teamId):
      let teamConfig = currentTeamConfig()
      TeamSettingView(
        teamId: teamId,
        style: teamConfig.styleMode,
        token: teamConfig.themeToken,
        config: teamConfig
      )
    case .teamChat(let teamId, let title):
      let conversationId = V2NIMConversationIdUtil.teamConversationId(teamId) ?? teamId
      let chatConfig = currentChatConfig()
      ChatView(
        viewModel: ChatSessionViewModel(
          context: ChatSessionContext(kind: .team, conversationId: conversationId, title: title, sessionId: teamId, sessionName: title),
          config: chatConfig
        ),
        token: chatConfig.themeToken
      )
    case .chat(let accountId, let title):
      let conversationId = V2NIMConversationIdUtil.p2pConversationId(accountId) ?? accountId
      let chatConfig = currentChatConfig()
      ChatView(
        viewModel: ChatSessionViewModel(
          context: ChatSessionContext(kind: .p2p, conversationId: conversationId, title: title, sessionId: accountId, sessionName: title),
          config: chatConfig
        ),
        token: chatConfig.themeToken
      )
    }
  }

  private func currentTeamConfig() -> NETeamSwiftUIConfig {
    var config = NETeamSwiftUIConfigCenter.shared.current()
    config.styleMode = token.styleMode == .fun ? .fun : .normal
    return config
  }

  private func currentChatConfig() -> ChatSwiftUIConfig {
    var config = ChatSwiftUIConfigCenter.shared.current()
    config.styleMode = token.styleMode == .fun ? .fun : .normal
    return config
  }
}

private struct ContactTeamListChatHostView: View {
  var token: ContactThemeToken
  @State private var chatTeamId: String?
  @State private var chatTitle: String?

  var body: some View {
    ContactTeamListView(
      viewModel: ContactTeamListViewModel(),
      token: token,
      onOpenTeamChat: { teamId, title in
        chatTeamId = teamId
        chatTitle = title
      }
    )
    .navigationDestination(isPresented: chatIsPresentedBinding) {
      if let teamId = chatTeamId {
        let conversationId = V2NIMConversationIdUtil.teamConversationId(teamId) ?? teamId
        let config = currentChatConfig()
        ChatView(
          viewModel: ChatSessionViewModel(
            context: ChatSessionContext(
              kind: .team,
              conversationId: conversationId,
              title: chatTitle,
              sessionId: teamId,
              sessionName: chatTitle
            ),
            config: config
          ),
          token: config.themeToken
        )
        .contactPresentationActions(nil)
          .neAdaptivePageLifecycleScope(nil)
        .neContactHideTabBarOnSubpage()
      }
    }
  }

  private var chatIsPresentedBinding: Binding<Bool> {
    Binding(
      get: { chatTeamId != nil },
      set: { isPresented in
        if !isPresented {
          chatTeamId = nil
          chatTitle = nil
        }
      }
    )
  }

  private func currentChatConfig() -> ChatSwiftUIConfig {
    var config = ChatSwiftUIConfigCenter.shared.current()
    config.styleMode = token.styleMode == .fun ? .fun : .normal
    return config
  }
}

private extension ContactEntryState {
  var contactListRenderID: String {
    "\(id)|\(title)"
  }
}

private struct ContactAIRobotListHostView: View {
  var token: ContactThemeToken
  @State private var robotStack: [AIRobotRouteState] = [
    AIRobotRouteState(kind: .list, sourceURL: ContactAIRobotListRouter)
  ]
  @State private var pushedRoute: ContactAIRobotPushedRoute?

  var body: some View {
    let chatToken: ChatThemeToken = token.styleMode == .fun ? .fun : .normal
    ZStack {
      if let state = robotStack.last {
        if state.kind == .list {
          AIRobotEntryView(token: chatToken, onRoute: openRoute)
        } else {
          AIRobotRouteView(
            state: state,
            token: chatToken,
            avatarSelectionHandler: ChatSwiftUIConfigCenter.shared.current().avatarSelectionHandler,
            configClipboardHandler: ChatSwiftUIConfigCenter.shared.current().aiRobotConfigClipboardHandler,
            onRoute: openRoute,
            onDismiss: popRobotRoute
          )
          .id(state.id)
        }
      }
    }
    .navigationDestination(isPresented: pushedRouteIsPresentedBinding) {
      if let pushedRoute {
        destination(for: pushedRoute.route, token: chatToken)
          .id(pushedRoute.id)
          .contactPresentationActions(nil)
          .neAdaptivePageLifecycleScope(nil)
      }
    }
  }

  private var pushedRouteIsPresentedBinding: Binding<Bool> {
    Binding(
      get: { pushedRoute != nil },
      set: { isPresented in
        if !isPresented {
          pushedRoute = nil
        }
      }
    )
  }

  @MainActor
  @ViewBuilder
  private func destination(for route: NEChatSwiftUIRoute, token: ChatThemeToken) -> some View {
    switch route {
    case let .aiRobot(state):
      let config = ChatSwiftUIConfigCenter.shared.current()
      ContactAIRobotRouteStackView(
        state: state,
        token: token,
        avatarSelectionHandler: config.avatarSelectionHandler,
        configClipboardHandler: config.aiRobotConfigClipboardHandler,
        onRoute: openRoute,
        onDismiss: {
          pushedRoute = nil
        }
      )
      .neCommonRequestsTabBarHidden()
    case let .botSubSessionList(context):
      BotSubSessionListView(
        viewModel: BotSubSessionListViewModel(
          context: context,
          config: currentChatConfig(),
          networkOperationGuard: { NEContactNetworkGuard.allowsNetworkOperation }
        ),
        token: token,
        onRoute: openRoute
      )
      .neCommonRequestsTabBarHidden()
    case let .botSubSessionChat(context):
      ChatView(
        viewModel: ChatSessionViewModel(context: context, config: currentChatConfig()),
        token: token
      )
      .neCommonRequestsTabBarHidden()
    case .p2pChat, .teamChat:
      EmptyView()
        .onAppear {
          NEChatUIKitSwiftUIClient.shared.router.enqueue(route)
          pushedRoute = nil
        }
    default:
      EmptyView()
    }
  }

  private func openRoute(_ route: NEChatSwiftUIRoute) {
    if case let .aiRobot(state) = route {
      robotStack.append(state)
    } else {
      pushedRoute = ContactAIRobotPushedRoute(route: route)
    }
  }

  private func popRobotRoute() {
    guard robotStack.count > 1 else {
      return
    }
    robotStack.removeLast()
  }

  private func currentChatConfig() -> ChatSwiftUIConfig {
    var config = ChatSwiftUIConfigCenter.shared.current()
    config.styleMode = token.styleMode == .fun ? .fun : .normal
    return config
  }
}

private struct ContactAIRobotRouteStackView: View {
  var state: AIRobotRouteState
  var token: ChatThemeToken
  var avatarSelectionHandler: ChatAvatarSelectionHandling?
  var configClipboardHandler: AIRobotConfigClipboardHandling?
  var onRoute: (NEChatSwiftUIRoute) -> Void
  var onDismiss: () -> Void
  @State private var childRoute: ContactAIRobotPushedRoute?

  var body: some View {
    AIRobotRouteView(
      state: state,
      token: token,
      avatarSelectionHandler: avatarSelectionHandler,
      configClipboardHandler: configClipboardHandler,
      onRoute: openRoute,
      onDismiss: onDismiss
    )
    .navigationDestination(isPresented: childRouteIsPresentedBinding) {
      if let childRoute {
        destination(for: childRoute.route)
          .id(childRoute.id)
          .contactPresentationActions(nil)
          .neAdaptivePageLifecycleScope(nil)
      }
    }
  }

  private var childRouteIsPresentedBinding: Binding<Bool> {
    Binding(
      get: { childRoute != nil },
      set: { isPresented in
        if !isPresented {
          childRoute = nil
        }
      }
    )
  }

  @ViewBuilder
  private func destination(for route: NEChatSwiftUIRoute) -> some View {
    switch route {
    case let .aiRobot(state):
      ContactAIRobotRouteStackView(
        state: state,
        token: token,
        avatarSelectionHandler: avatarSelectionHandler,
        configClipboardHandler: configClipboardHandler,
        onRoute: onRoute,
        onDismiss: {
          childRoute = nil
        }
      )
      .neCommonRequestsTabBarHidden()
    default:
      EmptyView()
        .onAppear {
          onRoute(route)
          childRoute = nil
        }
    }
  }

  private func openRoute(_ route: NEChatSwiftUIRoute) {
    if case .aiRobot = route {
      childRoute = ContactAIRobotPushedRoute(route: route)
    } else {
      onRoute(route)
    }
  }
}

private struct ContactAIRobotPushedRoute: Identifiable, Equatable {
  let id = UUID()
  var route: NEChatSwiftUIRoute
}
