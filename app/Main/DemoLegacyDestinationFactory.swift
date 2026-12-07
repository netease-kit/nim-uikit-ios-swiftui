// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import NEChatKit
import NEChatUIKitSwiftUI
import NEBaseUIKitSwiftUI
import NEContactUIKitSwiftUI
import NEConversationUIKitSwiftUI
import NETeamUIKitSwiftUI
import NIMSDK
import SwiftUI

@MainActor
struct DemoLegacyDestinationFactory {
    let environment: AppEnvironment
    let aiRobotRouteStore: @MainActor () -> AIRobotRouteStore
    let actions: DemoLegacyDestinationActions
    let browser: (URL, String) -> AnyView
    let searchPresentationActions: ConversationSearchPresentationActions?

    init(environment: AppEnvironment, aiRobotRouteStore: @escaping @MainActor () -> AIRobotRouteStore,
         actions: DemoLegacyDestinationActions, browser: @escaping (URL, String) -> AnyView) {
        self.init(environment: environment, aiRobotRouteStore: aiRobotRouteStore,
                  actions: actions, browser: browser, searchPresentationActions: nil)
    }

    init(environment: AppEnvironment, aiRobotRouteStore: @escaping @MainActor () -> AIRobotRouteStore,
         actions: DemoLegacyDestinationActions, browser: @escaping (URL, String) -> AnyView,
         searchPresentationActions: ConversationSearchPresentationActions?) {
        self.environment = environment
        self.aiRobotRouteStore = aiRobotRouteStore
        self.actions = actions
        self.browser = browser
        self.searchPresentationActions = searchPresentationActions
    }

    func makeConversationAction(_ action: ConversationAction) -> some View {
        ConversationActionRouteHostView<EmptyView>(ownedAction: action)
    }

    func makeContactDestination(_ request: ContactRouteRequest) -> some View {
        ContactRouteDestinationView(request: request, token: contactToken, onRouteRequest: nil)
    }

    func makeMineDestination(_ destination: DemoMineDestination) -> some View {
        DemoMineDestinationContent(destination: destination)
    }

    func makeAIRobot(_ state: AIRobotRouteState, onClose: @escaping () -> Void,
                     ownedNavigation: AIRobotOwnedNavigation? = nil) -> some View {
        let config = ChatSwiftUIConfigCenter.shared.current()
        return AIRobotRouteContainerView(initialState: state, routeStore: aiRobotRouteStore(),
            token: chatToken, avatarSelectionHandler: config.avatarSelectionHandler,
            configClipboardHandler: config.aiRobotConfigClipboardHandler,
            onRoute: actions.openChatRoute, onExit: onClose, ownedNavigation: ownedNavigation)
    }

    func makeBotSubSessionList(_ context: ChatSessionContext) -> some View {
        var config = ChatSwiftUIConfigCenter.shared.current()
        config.styleMode = environment.themeMode == .fun ? .fun : .normal
        return BotSubSessionListView(viewModel: BotSubSessionListViewModel(context: context, config: config,
            networkOperationGuard: { DemoNetworkPresentation.allowsNetworkOperation }),
            token: chatToken, onRoute: actions.openChatRoute)
    }

    @ViewBuilder
    func make(_ route: LegacyRoute) -> some View {
        switch route {
        case .conversationSearch:
            ConversationSearchView(token: conversationToken) { route in
                actions.openConversation(route)
            }
            .conversationSearchPresentationActions(searchPresentationActions)
        case let .conversationChat(route):
            DemoLegacyChatLeaf.make(
                context: route.context, config: ChatSwiftUIConfigCenter.shared.current(),
                options: .legacyTyped(identity: route.id, browser: browser)
            )
        case let .conversationList(mode):
            ConversationListView(viewModel: ConversationListViewModel(mode: mode ?? currentConversationMode), token: conversationToken)
        case .forwardSelection:
            ConversationSearchView(
                viewModel: ConversationSearchViewModel(showsAllWhenQueryEmpty: true),
                token: conversationToken
            ) { route in
                actions.completeForwardSelection(route)
            }
        case .contactList:
            ContactListView(viewModel: ContactListViewModel(config: currentContactConfig), token: contactToken)
        case let .contactSelection(context):
            ContactSelectionView(
                viewModel: ContactSelectionViewModel(context: context.selectionContext),
                token: contactToken
            ) { result in
                actions.completeContactSelection(result, context.extraAccountId)
            }
        case .contactAddFriend:
            ContactFindFriendView(token: contactToken)
        case .contactValidation:
            ValidationListView(viewModel: ValidationListViewModel(), token: contactToken)
        case .contactBlackList:
            BlackListView(viewModel: BlackListViewModel(), token: contactToken)
        case .contactTeamList:
            ContactTeamListView(
                viewModel: ContactTeamListViewModel(),
                token: contactToken,
                onOpenTeamChat: { teamId, title in
                    let conversationId = V2NIMConversationIdUtil.teamConversationId(teamId) ?? teamId
                    let chatRoute = LegacyConversationChatRoute(
                        teamId: teamId,
                        conversationId: conversationId,
                        title: title
                    )
                    let destination = LegacyRoute.conversationChat(chatRoute)
                    actions.appendRoute(destination)
                }
            )
        case .contactAIUserList:
            AIUserListView(viewModel: AIUserListViewModel(), token: contactToken)
        case let .contactUserInfo(accountId, isRobot):
            ContactUserInfoView(
                viewModel: ContactUserInfoViewModel(
                    accountId: accountId,
                    isCurrentUser: accountId == IMKitClient.instance.account(),
                    isRobot: isRobot
                ),
                token: contactToken
            )
        case .aiRobotList:
            let config = ChatSwiftUIConfigCenter.shared.current()
            AIRobotRouteContainerView(
                initialState: .init(kind: .list, sourceURL: ContactAIRobotListRouter),
                routeStore: aiRobotRouteStore(),
                token: chatToken,
                avatarSelectionHandler: config.avatarSelectionHandler,
                configClipboardHandler: config.aiRobotConfigClipboardHandler,
                onRoute: { route in
                    actions.openChatRoute(route)
                },
                onExit: {
                    actions.closeAIRobot()
                }
            )
        case .mineProfile:
            MineView()
                .environmentObject(environment)
        case let .teamJoin(teamId):
            TeamJoinView(
                teamId: teamId,
                style: teamStyle,
                token: teamToken,
                onOpenTeamChat: actions.openTeamConversation
            )
        case let .teamDetail(teamId):
            TeamDetailView(
                teamId: teamId,
                style: teamStyle,
                token: teamToken,
                onOpenTeamChat: actions.openTeamConversation
            )
        case let .teamSetting(teamId):
            TeamSettingView(
                teamId: teamId,
                style: teamStyle,
                token: teamToken,
                config: NETeamSwiftUIConfigCenter.shared.current()
            )
        case let .teamMemberSelect(teamId):
            TeamMemberSelectView(
                teamId: teamId,
                style: teamStyle,
                token: teamToken,
                config: NETeamSwiftUIConfigCenter.shared.current()
            )
        }
    }

    private var currentConversationMode: ConversationMode {
        IMKitClient.instance.isV2CloudConversationEnabled ? .cloud : .local
    }

    private var currentContactConfig: ContactSwiftUIConfig {
        var config = ContactSwiftUIConfigCenter.shared.config
        config.styleMode = environment.themeMode == .fun ? .fun : .normal
        return config
    }

    private var chatToken: ChatThemeToken {
        environment.themeMode == .fun ? .fun : .normal
    }

    private var contactToken: ContactThemeToken {
        environment.themeMode == .fun ? .fun : .normal
    }

    private var conversationToken: ConversationThemeToken {
        environment.themeMode == .fun ? .fun : .normal
    }

    private var teamStyle: NETeamSwiftUIStyleMode {
        environment.themeMode == .fun ? .fun : .normal
    }

    private var teamToken: NETeamThemeToken {
        teamStyle == .fun ? FunTeamThemeToken.default : NormalTeamThemeToken.default
    }
}
