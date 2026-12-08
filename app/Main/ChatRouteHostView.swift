// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import Combine
import NEChatKit
import NEBaseUIKitSwiftUI
import NEChatUIKitSwiftUI
import NEContactUIKitSwiftUI
import NETeamUIKitSwiftUI
import NIMSDK
import SwiftUI

struct ExampleWebRoute: Identifiable, Equatable, Hashable {
    let id: String
    let title: String
    let url: URL

    init(title: String, url: URL) {
        id = UUID().uuidString
        self.title = title
        self.url = url
    }
}

@MainActor
final class ExampleWebRouteCenter: ObservableObject {
    static let shared = ExampleWebRouteCenter()

    @Published var route: ExampleWebRoute?

    private init() {}

    func open(title: String, url: URL) {
        route = ExampleWebRoute(title: title, url: url)
    }
}

struct ExampleCompatibleNavigationDestinationModifier<Item: Hashable, Destination: View>: ViewModifier {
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

extension View {
    func exampleCompatibleNavigationDestination<Item: Hashable, Destination: View>(
        item: Binding<Item?>,
        @ViewBuilder destination: @escaping (Item) -> Destination
    ) -> some View {
        modifier(ExampleCompatibleNavigationDestinationModifier(item: item, destination: destination))
    }
}

struct ChatRouteHostView<Content: View>: View {
    @EnvironmentObject private var environment: AppEnvironment
    @Environment(\.neAdaptiveColumnOverlayCenter) private var columnOverlayCenter
    @StateObject private var chatSelectionService = ExampleChatSelectionBoundaryService.shared
    @StateObject private var webRouteCenter = ExampleWebRouteCenter.shared
    @StateObject private var collectionInteractionViewModel = MineCollectionInteractionViewModel(usesForwardSelectionHandler: false)
    @StateObject private var aiRobotRouteStore = AIRobotRouteStore()
    @State private var hostID = UUID()
    @State private var pushedRoute: PushedRoute?
    @State private var presentedMediaPreview: ChatMediaPreviewState?
    private let tab: AppTab
    private let isActive: Bool
    private let sessionOwnerID: UUID?
    private let onOpenChatRoute: (() -> Void)?
    private let content: Content

    init(tab: AppTab,
         isActive: Bool = true,
         sessionOwnerID: UUID? = nil,
         onOpenChatRoute: (() -> Void)? = nil,
         @ViewBuilder content: () -> Content) {
        self.tab = tab
        self.isActive = isActive
        self.sessionOwnerID = sessionOwnerID
        self.onOpenChatRoute = onOpenChatRoute
        self.content = content()
    }

    var body: some View {
        routePresentationContent
            .modifier(MentionSelectionPresenter(isPresented: mentionSelectionRouteIsPresentedBinding) {
                selectionDestination
            })
            // 对齐 Swift：讨论组/邀请成员选择页在列内整页呈现，不盖住侧栏。
            .modifier(AdaptiveFullPagePresenter(isPresented: discussSelectionRouteIsPresentedBinding) {
                selectionDestination
            })
            .modifier(AdaptiveFullPagePresenter(isPresented: teamInviteSelectionRouteIsPresentedBinding) {
                selectionDestination
            })
            // 对齐 Swift：转发选择页是整页，不是半屏 sheet（自适应下列内整页覆盖）。
            .modifier(ForwardSelectionPresenter(
                isPresented: forwardSelectionRouteIsPresentedBinding,
                columnOverlayCenter: columnOverlayCenter,
                page: { selectionDestination }
            ))
            // 历史聊天记录的转发与其他页面一致：列内整页覆盖，而不是半屏 sheet。
            .modifier(CollectionForwardSelectionPresenter(
                selection: $collectionInteractionViewModel.forwardSelection,
                token: ChatSwiftUIConfigCenter.shared.current().themeToken,
                onComplete: collectionInteractionViewModel.completeForwardSelection
            ))
            .neCommonTransientOverlay(
                collectionInteractionViewModel.toast,
                placement: .top,
                topPadding: 52,
                onDismiss: { collectionInteractionViewModel.consumeToast($0) }
            ) { toast in
                ChatToastView(toast: toast, token: ChatSwiftUIConfigCenter.shared.current().themeToken)
            }
            .fullScreenCover(item: $presentedMediaPreview) { preview in
                let config = ChatSwiftUIConfigCenter.shared.current()
                ChatMediaPreviewView(
                    preview: preview,
                    token: config.themeToken,
                    onSaveImage: config.mediaImageSaveHandler
                )
                .ignoresSafeArea()
                .demoHidesTabBar()
            }
            .navigationDestination(isPresented: rootWebRouteIsPresentedBinding) {
                webDestination
            }
            .exampleCompatibleNavigationDestination(item: $collectionInteractionViewModel.route) { route in
                collectionInteractionDestination(
                    route: route,
                    token: ChatSwiftUIConfigCenter.shared.current().themeToken
                )
            }
            .fullScreenCover(item: $collectionInteractionViewModel.presentedPreview) { preview in
                collectionInteractionPresentedPreview(preview, token: ChatSwiftUIConfigCenter.shared.current().themeToken)
                    .demoHidesTabBar()
            }
            .onAppear {
                registerRouteHandler()
            }
            .onChange(of: isActive) { _ in
                registerRouteHandler()
            }
            .onReceive(NotificationCenter.default.publisher(for: NENotificationName.popGroupChatVC)) { notification in
                closeTeamChatRouteIfNeeded(notification)
            }
    }

    @ViewBuilder
    private var routePresentationContent: some View {
        content.exampleCompatibleNavigationDestination(item: $pushedRoute) { pushedRoute in
            destination(for: pushedRoute.route)
                .id(pushedRoute.uuid)
        }
    }

    @ViewBuilder
    private func destination(for route: NEChatSwiftUIRoute) -> some View {
        DemoChatDestinationFactory(
            dependencies: DemoChatFactoryDependencies(
                collection: collectionInteractionViewModel, aiRoutes: { aiRobotRouteStore }
            ),
            actions: DemoChatDestinationActions(
                openRoute: openNestedRoute, replaceChat: openChatRoute,
                openCreatedTeam: openCreatedTeamChat,
                selectMessage: { selection, fallback in
                    openPinnedMessage(selection, fallbackConversationId: fallback)
                },
                openP2P: { accountId, title in openP2PChat(accountId: accountId, title: title) },
                close: closePushedRoute,
                presentMedia: { presentedMediaPreview = $0 },
                teamLifecycleExit: { requestTeamChatRouteClosure(teamId: $0) },
                browser: demoBrowserDestination
            ),
            chatIdentity: chatViewIdentity
        )
        .make(route)
            .navigationDestination(isPresented: nestedWebRouteIsPresentedBinding) {
                webDestination
            }
            .exampleCompatibleNavigationDestination(item: $collectionInteractionViewModel.webRoute) { route in
                DemoWebPageView(title: route.title, url: route.url)
                    .demoHidesTabBar()
            }
            .demoHidesTabBar()
    }

    @ViewBuilder
    private var webDestination: some View {
        if let route = webRouteCenter.route {
            DemoWebPageView(title: route.title, url: route.url)
                .demoHidesTabBar()
        } else {
            EmptyView()
        }
    }

    @ViewBuilder
    private var selectionDestination: some View {
        if let route = chatSelectionService.route {
            ExampleChatSelectionDestinationView(
                route: route,
                chatToken: ChatSwiftUIConfigCenter.shared.current().themeToken,
                service: chatSelectionService
            )
            .demoHidesTabBar()
        } else {
            EmptyView()
        }
    }

    private var mentionSelectionRouteIsPresentedBinding: Binding<Bool> {
        Binding(
            get: {
                guard isCurrentSelectionPresenter else {
                    return false
                }
                guard let route = chatSelectionService.route else {
                    return false
                }
                if case .mention = route {
                    return true
                }
                return false
            },
            set: { isPresented in
                if !isPresented, isCurrentSelectionPresenter {
                    chatSelectionService.cancelCurrentRoute()
                }
            }
        )
    }

    private var discussSelectionRouteIsPresentedBinding: Binding<Bool> {
        Binding(
            get: {
                guard isCurrentSelectionPresenter else {
                    return false
                }
                guard let route = chatSelectionService.route else {
                    return false
                }
                if case .p2pDiscuss = route {
                    return true
                }
                return false
            },
            set: { isPresented in
                if !isPresented, isCurrentSelectionPresenter {
                    chatSelectionService.cancelCurrentRoute()
                }
            }
        )
    }

    private var teamInviteSelectionRouteIsPresentedBinding: Binding<Bool> {
        Binding(
            get: {
                guard isCurrentSelectionPresenter else {
                    return false
                }
                guard let route = chatSelectionService.route else {
                    return false
                }
                if case .teamInvite = route {
                    return true
                }
                return false
            },
            set: { isPresented in
                if !isPresented, isCurrentSelectionPresenter {
                    chatSelectionService.cancelCurrentRoute()
                }
            }
        )
    }

    private var forwardSelectionRouteIsPresentedBinding: Binding<Bool> {
        Binding(
            get: {
                guard isCurrentSelectionPresenter else {
                    return false
                }
                guard let route = chatSelectionService.route else {
                    return false
                }
                if case .forward = route {
                    return true
                }
                return false
            },
            set: { isPresented in
                if !isPresented, isCurrentSelectionPresenter {
                    chatSelectionService.cancelCurrentRoute()
                }
            }
        )
    }

    private var isCurrentSelectionPresenter: Bool {
        isActive && ExampleChatRouteHostActivation.activeHostID == hostID
    }

    private var rootWebRouteIsPresentedBinding: Binding<Bool> {
        Binding(
            get: { isCurrentWebRoutePresenter && webRouteCenter.route != nil && pushedRoute == nil },
            set: { isPresented in
                if !isPresented {
                    webRouteCenter.route = nil
                }
            }
        )
    }

    private var nestedWebRouteIsPresentedBinding: Binding<Bool> {
        Binding(
            get: { isCurrentWebRoutePresenter && webRouteCenter.route != nil && pushedRoute != nil },
            set: { isPresented in
                if !isPresented {
                    webRouteCenter.route = nil
                }
            }
        )
    }

    private var isCurrentWebRoutePresenter: Bool {
        isActive && ExampleChatRouteHostActivation.activeHostID == hostID
    }

    private func demoBrowserDestination(url: URL, title: String) -> AnyView {
        AnyView(
            DemoWebPageView(title: title, url: url)
                .demoHidesTabBar()
        )
    }

    @ViewBuilder
    private func collectionInteractionDestination(route: NEChatSwiftUIRoute,
                                                  token: ChatThemeToken) -> some View {
        switch route {
        case let .mediaPreview(preview):
            ChatMediaPreviewView(
                preview: preview,
                token: token,
                onSaveImage: ChatSwiftUIConfigCenter.shared.current().mediaImageSaveHandler
            )
        case let .filePreview(preview):
            ChatFilePreviewView(preview: preview, token: token)
        case let .textPreview(preview):
            ChatTextPreviewView(
                preview: preview,
                token: token,
                browserDestination: demoBrowserDestination
            ) { url, displayText, preview in
                collectionInteractionViewModel.openURL(
                    url,
                    displayText: displayText,
                    source: .textPreview,
                    preview: preview
                )
            }
        case let .multiForwardPreview(preview):
            MultiForwardMessagesView(
                viewModel: MultiForwardMessagesViewModel(preview: preview),
                token: token,
                onSelect: { row in
                    collectionInteractionViewModel.open(row)
                },
                onOpenURL: { url, displayText, source, row in
                    collectionInteractionViewModel.openURL(url, displayText: displayText, source: source, message: row)
                },
                browserDestination: demoBrowserDestination,
                onSaveMedia: ChatSwiftUIConfigCenter.shared.current().mediaImageSaveHandler
            )
        case let .locationDetail(location):
            LocationDetailView(location: location, token: token)
        case let .forwardMessages(_, messageIds, merged):
            ChatRouteUnsupportedView(
                title: merged
                    ? NEChatUIKitSwiftUIBundle.localized("chat_forward_merged", value: "Merged Forward")
                    : NEChatUIKitSwiftUIBundle.localized("chat_forward_one_by_one", value: "Forward One by One"),
                reason: String(format: NEChatUIKitSwiftUIBundle.localized("chat_forward_missing_state_format", value: "Forward state is missing for %d messages."), messageIds.count),
                token: token
            )
        default:
            ChatRouteUnsupportedView(
                title: route.id,
                reason: NEChatUIKitSwiftUIBundle.localized("operation_unavailable", value: "Operation unavailable"),
                token: token
            )
        }
    }

    @ViewBuilder
    private func collectionInteractionPresentedPreview(_ preview: CollectionPresentedPreview, token: ChatThemeToken) -> some View {
        switch preview {
        case let .text(previewState):
            NavigationStack {
                ChatTextPreviewView(
                    preview: previewState,
                    token: token,
                    browserDestination: demoBrowserDestination
                ) { url, displayText, textPreview in
                    collectionInteractionViewModel.openURL(
                        url,
                        displayText: displayText,
                        source: .textPreview,
                        preview: textPreview
                    )
                }
            }
        case let .media(previewState):
            ChatMediaPreviewView(
                preview: previewState,
                token: token,
                onSaveImage: ChatSwiftUIConfigCenter.shared.current().mediaImageSaveHandler
            )
            .ignoresSafeArea()
        case let .file(previewState):
            ChatFilePreviewView(preview: previewState, token: token)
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

    private func registerRouteHandler() {
        let ownerID = sessionOwnerID ?? environment.loginSessionID
        guard ownerID == environment.loginSessionID else {
            return
        }
        let registeredHostID = hostID
        ExampleChatRouteHostActivation.register(
            hostID: registeredHostID,
            for: tab,
            ownerID: ownerID
        ) { route in
            guard ExampleChatRouteHostActivation.activeHostID == registeredHostID else {
                return
            }
            openRoute(route)
        }
    }

    private func openNestedRoute(_ route: NEChatSwiftUIRoute) {
        openRoute(route)
    }

    private func openP2PChat(accountId: String, title: String) {
        guard let conversationId = V2NIMConversationIdUtil.p2pConversationId(accountId) else {
            return
        }
        openRoute(.p2pChat(ChatSessionContext(
            kind: .p2p,
            conversationId: conversationId,
            title: title,
            sessionId: accountId,
            sessionName: title
        )))
    }

    private func closePushedRoute() {
        pushedRoute = nil
    }

    private func openCreatedTeamChat(_ context: ChatSessionContext) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            closePushedRoute()
            onOpenChatRoute?()
            clearTransientRoutesBeforeOpeningChat()
            replacePushedRouteWithChatRoute(PushedRoute(.teamChat(context)))
        }
    }

    private func closeTeamChatRouteIfNeeded(_ notification: Notification) {
        guard let teamId = notification.userInfo?["teamId"] as? String else {
            return
        }
        requestTeamChatRouteClosure(teamId: teamId)
    }

    private func requestTeamChatRouteClosure(teamId: String) {
        guard let route = pushedRoute?.route,
              route.matchesTeamChat(teamId: teamId) else {
            return
        }
        closeTeamChatRoute(teamId: teamId)
    }

    private func closeTeamChatRoute(teamId: String) {
        guard let route = pushedRoute?.route,
              route.matchesTeamChat(teamId: teamId) else {
            return
        }
        presentedMediaPreview = nil
        pushedRoute = nil
    }

    private func openPinnedMessage(_ selection: PinMessageSelection, fallbackConversationId: String) {
        guard let route = chatRoute(for: selection, fallbackConversationId: fallbackConversationId) else {
            return
        }
        openRoute(route)
    }

    private func openRoute(_ route: NEChatSwiftUIRoute) {
        if case let .mediaPreview(preview) = route,
           preview.kind == .image {
            presentedMediaPreview = preview
            return
        }
        if route.isChatRoute {
            openChatRoute(route)
            return
        }
        // Non-chat utility routes can replace in place because they are already on
        // a pushed destination. Chat routes decide below whether they are a fresh
        // root push or an in-place replacement from an existing utility page.
        pushedRoute = PushedRoute(route)
    }

    private func openChatRoute(_ route: NEChatSwiftUIRoute) {
        onOpenChatRoute?()
        clearTransientRoutesBeforeOpeningChat()
        if shouldDeferFreshChatPush(for: route) {
            pushFreshChatRoute(PushedRoute(route))
            return
        }
        replacePushedRouteWithChatRoute(PushedRoute(route))
    }

    private func clearTransientRoutesBeforeOpeningChat() {
        collectionInteractionViewModel.clearRoute()
        collectionInteractionViewModel.clearPresentedPreview()
        collectionInteractionViewModel.forwardSelection = nil
        webRouteCenter.route = nil
        chatSelectionService.cancelCurrentRoute()
        NETeamUIKitSwiftUIClient.shared.dismissRoute()
        presentedMediaPreview = nil
    }

    private func replacePushedRouteWithChatRoute(_ nextRoute: PushedRoute) {
        // Keep the app-level destination mounted while replacing its route. Clearing
        // it first tears down the current ChatView before its nested contact-card
        // navigation finishes dismissing, which can leave the first replacement chat
        // without a navigation host or timeline.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            pushedRoute = nextRoute
        }
    }

    private func shouldDeferFreshChatPush(for route: NEChatSwiftUIRoute) -> Bool {
        pushedRoute == nil && !route.hasAnchorMessage
    }

    private func pushFreshChatRoute(_ nextRoute: PushedRoute) {
        DispatchQueue.main.async {
            pushedRoute = nextRoute
        }
    }

    private func chatRoute(for selection: PinMessageSelection, fallbackConversationId: String) -> NEChatSwiftUIRoute? {
        let anchorMessage = selection.anchorMessage
        let conversationId = anchorMessage?.conversationId ?? selection.row.conversationId ?? fallbackConversationId
        guard !conversationId.isEmpty else {
            return nil
        }
        let targetId = V2NIMConversationIdUtil.conversationTargetId(conversationId)
        let context = ChatSessionContext(
            kind: chatKind(for: anchorMessage, conversationId: conversationId),
            conversationId: conversationId,
            sessionId: targetId,
            anchorMessage: anchorMessage,
            pendingMessages: selection.pendingMessages
        )
        switch context.kind {
        case .p2p:
            return .p2pChat(context)
        case .team:
            return .teamChat(context)
        default:
            return nil
        }
    }

    private func chatKind(for message: V2NIMMessage?, conversationId: String) -> ChatSessionKind {
        switch message?.conversationType ?? V2NIMConversationIdUtil.conversationType(conversationId) {
        case .CONVERSATION_TYPE_P2P:
            return .p2p
        case .CONVERSATION_TYPE_TEAM, .CONVERSATION_TYPE_SUPER_TEAM:
            return .team
        default:
            return .history
        }
    }

    private func chatViewIdentity(for context: ChatSessionContext) -> String {
        [
            context.id,
            context.anchorMessage?.messageClientId,
            context.anchorMessage?.messageServerId
        ]
        .compactMap { value in
            guard let value, !value.isEmpty else {
                return nil
            }
            return value
        }
        .joined(separator: ":")
    }

}

@MainActor
struct AIRobotOwnedNavigation {
    let isCurrent: () -> Bool
}

@MainActor
final class AIRobotRouteStore: ObservableObject {
    struct Page: Identifiable {
        let id: UUID
        let state: AIRobotRouteState
    }

    @Published private(set) var pages: [Page]
    var stack: [AIRobotRouteState] { pages.map(\.state) }
    var path: [UUID] { Array(pages.dropFirst().map(\.id)) }

    init(initialState: AIRobotRouteState = .init(kind: .list, sourceURL: ContactAIRobotListRouter)) {
        pages = [.init(id: UUID(), state: initialState)]
    }

    func reset(to state: AIRobotRouteState) {
        pages = [.init(id: UUID(), state: state)]
    }

    func append(_ state: AIRobotRouteState) {
        pages.append(.init(id: UUID(), state: state))
    }

    func pop() {
        guard pages.count > 1 else { return }
        pages.removeLast()
    }

    @discardableResult
    func pop(to proposed: [UUID], expected: [UUID]) -> Bool {
        guard path == expected, proposed.count <= expected.count,
              Array(expected.prefix(proposed.count)) == proposed else { return false }
        pages.removeLast(expected.count - proposed.count)
        return true
    }

    func myRobotsAdmission() -> DemoMyRobotsRouteAdmission? {
        guard pages.count == 2, let root = pages.first, let detail = pages.last,
              root.state.kind == .list, root.state.sourceURL == ContactAIRobotListRouter,
              detail.state.kind == .detail, detail.state.sourceURL == ContactAIRobotDetailRouter else { return nil }
        return .init(rootID: root.id, detailID: detail.id, botAccountID: detail.state.bot?.accid ?? "")
    }

    @discardableResult
    func removeAdmittedDetail(_ admission: DemoMyRobotsRouteAdmission) -> Bool {
        guard pages.count == 2, pages.first?.id == admission.rootID,
              pages.last?.id == admission.detailID,
              pages.last?.state.bot?.accid == admission.botAccountID else { return false }
        pages.removeLast()
        return true
    }
}

/// The exact owned MyRobots subtree keeps its native root. Other callers retain
/// the original branch renderer and local route semantics.
@MainActor
struct AIRobotRouteContainerView: View {
    @Environment(\.neAdaptiveNavigationContext) private var navigationContext
    @Environment(\.neCommonLocalBackAction) private var localBackAction
    @Environment(\.neChatOwnedPresentationActions) private var ownedActions
    @ObservedObject private var routeStore: AIRobotRouteStore
    private let initialState: AIRobotRouteState
    private let token: ChatThemeToken
    private let avatarSelectionHandler: ChatAvatarSelectionHandling?
    private let configClipboardHandler: AIRobotConfigClipboardHandling?
    private let onRoute: (NEChatSwiftUIRoute) -> Void
    private let onExit: () -> Void
    private let ownedNavigation: AIRobotOwnedNavigation?

    init(initialState: AIRobotRouteState,
         routeStore: AIRobotRouteStore,
         token: ChatThemeToken,
         avatarSelectionHandler: ChatAvatarSelectionHandling?,
         configClipboardHandler: AIRobotConfigClipboardHandling?,
         onRoute: @escaping (NEChatSwiftUIRoute) -> Void,
         onExit: @escaping () -> Void,
         ownedNavigation: AIRobotOwnedNavigation? = nil) {
        self.initialState = initialState
        self.routeStore = routeStore
        self.token = token
        self.avatarSelectionHandler = avatarSelectionHandler
        self.configClipboardHandler = configClipboardHandler
        self.onRoute = onRoute
        self.onExit = onExit
        self.ownedNavigation = ownedNavigation
    }

    var body: some View {
        Group {
            if ownedNavigation != nil {
                nativeContent
            } else {
                legacyContent
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .toolbar(.hidden, for: .tabBar)
        .navigationBarBackButtonHidden(true)
        .onAppear {
            if routeStore.stack.isEmpty || routeStore.stack[0].id != initialState.id {
                routeStore.reset(to: initialState)
            }
        }
    }

    private var legacyContent: some View {
        ZStack {
            let state = routeStore.stack.last ?? initialState
            if state.kind == .list {
                AIRobotEntryView(token: token, onRoute: openRoute)
                    .environment(\.neCommonLocalBackAction, ownedActions == nil ? localBackAction : popRoute)
            } else {
                AIRobotRouteView(
                    state: state,
                    token: token,
                    avatarSelectionHandler: avatarSelectionHandler,
                    configClipboardHandler: configClipboardHandler,
                    onRoute: openRoute,
                    onDismiss: popRoute
                )
                .id(state.id)
            }
        }
        .neAdaptiveNavigationPage(currentNavigationContext)
    }

    private var nativeContent: some View {
        NavigationStack(path: nativePath) {
            if let root = routeStore.pages.first {
                AIRobotEntryView(token: token, onRoute: { openOwnedRoute($0, pageID: root.id) })
                    .id(root.id)
                    .environment(\.neCommonLocalBackAction, { popOwnedRoute(pageID: root.id) })
                    .neAdaptiveNavigationPage(pageContext(index: 0, pageID: root.id))
                    .neAdaptivePageLifecycleScope(.init(occurrenceID: root.id,
                        isPresented: pageContext(index: 0, pageID: root.id)?.isPresented == true))
                    .navigationDestination(for: UUID.self) { pageID in
                        if let index = routeStore.pages.firstIndex(where: { $0.id == pageID }), index > 0 {
                            let page = routeStore.pages[index]
                            AIRobotRouteView(state: page.state, token: token,
                                avatarSelectionHandler: avatarSelectionHandler,
                                configClipboardHandler: configClipboardHandler,
                                onRoute: { openOwnedRoute($0, pageID: pageID) },
                                onDismiss: { popOwnedRoute(pageID: pageID) })
                                .id(pageID)
                                .neAdaptiveNavigationPage(pageContext(index: index, pageID: pageID))
                        } else {
                            EmptyView().allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
            }
        }
    }

    private var nativePath: Binding<[UUID]> {
        let expected = routeStore.path
        return .init(get: { routeStore.path }, set: { proposed in
            guard ownedNavigation?.isCurrent() == true else { return }
            _ = routeStore.pop(to: proposed, expected: expected)
        })
    }

    private func pageContext(index: Int, pageID: UUID) -> NEAdaptiveNavigationContext? {
        var context = navigationContext
        context?.depth += index
        context?.isPresented = navigationContext?.isPresented == true &&
            ownedNavigation?.isCurrent() == true && routeStore.pages.last?.id == pageID
        return context
    }

    private func openOwnedRoute(_ route: NEChatSwiftUIRoute, pageID: UUID) {
        guard ownedNavigation?.isCurrent() == true, routeStore.pages.last?.id == pageID else { return }
        if case .aiRobot = route {
            // The Swift adaptive navigation disables only pushes, not Back.
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) { openRoute(route) }
        } else { openRoute(route) }
    }

    private func popOwnedRoute(pageID: UUID) {
        guard ownedNavigation?.isCurrent() == true, routeStore.pages.last?.id == pageID else { return }
        popRoute()
    }

    private var currentNavigationContext: NEAdaptiveNavigationContext? {
        var context = navigationContext
        context?.depth += max(0, routeStore.stack.count - 1)
        return context
    }

    private func openRoute(_ route: NEChatSwiftUIRoute) {
        if case let .aiRobot(state) = route {
            routeStore.append(state)
        } else {
            onExit()
            onRoute(route)
        }
    }

    private func popRoute() {
        guard routeStore.stack.count > 1 else {
            onExit()
            return
        }
        routeStore.pop()
    }
}

@MainActor
enum ExampleChatRouteHostActivation {
    private struct Host {
        let id: UUID
        let ownerID: UUID
        let openRoute: (NEChatSwiftUIRoute) -> Void
    }

    private static var activeTab: AppTab = .conversation
    private static var hosts = [AppTab: Host]()
    private static var activeOwnerID: UUID?

    static var activeHostID: UUID? {
        hosts[activeTab]?.id
    }

    static func register(hostID: UUID,
                         for tab: AppTab,
                         ownerID: UUID,
                         openRoute: @escaping (NEChatSwiftUIRoute) -> Void) {
        adoptOwnerIfNeeded(ownerID)
        hosts[tab] = Host(id: hostID, ownerID: ownerID, openRoute: openRoute)
        installRouterCallbacks()
        if tab == activeTab {
            consumeLatestPendingRequestIfPossible()
        }
    }

    static func activate(_ tab: AppTab) {
        activeTab = tab
        installRouterCallbacks()
        consumeLatestPendingRequestIfPossible()
    }

    static func activate(_ tab: AppTab, ownerID: UUID) {
        guard activeOwnerID == ownerID else {
            return
        }
        activate(tab)
    }

    static func begin(ownerID: UUID) {
        adoptOwnerIfNeeded(ownerID)
    }

    static func reset(ownerID: UUID) {
        guard activeOwnerID == ownerID else {
            return
        }
        hosts.removeAll()
        activeTab = .conversation
        activeOwnerID = nil
        let router = NEChatUIKitSwiftUIClient.shared.router
        router.onRoute = nil
        router.onRouteRequest = nil
        router.clearPending()
    }

    private static func adoptOwnerIfNeeded(_ ownerID: UUID) {
        guard activeOwnerID != ownerID else {
            return
        }
        hosts.removeAll()
        activeOwnerID = ownerID
        activeTab = .conversation
    }

    private static var activeHost: Host? {
        hosts[activeTab]
    }

    private static func installRouterCallbacks() {
        let router = NEChatUIKitSwiftUIClient.shared.router
        router.onRoute = { route in
            Task { @MainActor in
                let router = NEChatUIKitSwiftUIClient.shared.router
                guard !router.pendingRequests.contains(where: { $0.route == route }) else {
                    return
                }
                activeHost?.openRoute(route)
            }
        }
        router.onRouteRequest = { request in
            Task { @MainActor in
                guard let host = activeHost else {
                    return
                }
                host.openRoute(request.route)
                NEChatUIKitSwiftUIClient.shared.router.complete(request.id)
            }
        }
    }

    private static func consumeLatestPendingRequestIfPossible() {
        guard let host = activeHost,
              let request = NEChatUIKitSwiftUIClient.shared.router.pendingRequests.last else {
            return
        }
        host.openRoute(request.route)
        NEChatUIKitSwiftUIClient.shared.router.complete(request.id)
    }
}


private extension NEChatSwiftUIRoute {
    func matchesTeamChat(teamId: String) -> Bool {
        guard case let .teamChat(context) = self else {
            return false
        }
        if context.sessionId == teamId {
            return true
        }
        return V2NIMConversationIdUtil.teamConversationId(teamId) == context.conversationId
    }

    var isChatRoute: Bool {
        switch self {
        case .p2pChat, .teamChat, .botSubSessionChat:
            return true
        default:
            return false
        }
    }

    var hasAnchorMessage: Bool {
        switch self {
        case let .p2pChat(context), let .teamChat(context), let .botSubSessionChat(context):
            return context.anchorMessage != nil
        default:
            return false
        }
    }
}

/// Hashable wrapper that gives each app-level chat route its own navigation identity.
private struct PushedRoute: Hashable {
    let route: NEChatSwiftUIRoute
    let uuid = UUID()

    init(_ route: NEChatSwiftUIRoute) {
        self.route = route
    }

    static func == (lhs: PushedRoute, rhs: PushedRoute) -> Bool {
        lhs.uuid == rhs.uuid
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(uuid)
    }
}


struct CollectionForwardSelectionPresenter: ViewModifier {
    @Binding var selection: MineCollectionForwardSelectionState?
    let token: ChatThemeToken
    let onComplete: (ChatForwardSelectionResult?) -> Void
    @Environment(\.neAdaptiveColumnOverlayCenter) private var columnOverlayCenter

    @ViewBuilder
    func body(content: Content) -> some View {
        if columnOverlayCenter != nil {
            content.neAdaptiveColumnOverlay(
                isPresented: Binding(
                    get: { selection != nil },
                    set: { if !$0 { selection = nil } }
                ),
                detent: .fill,
                dimOpacity: 0,
                dismissOnDimTap: false
            ) {
                if let selection {
                    MineCollectionForwardSelectionView(
                        token: token,
                        request: selection.request,
                        onComplete: onComplete
                    )
                }
            }
        } else {
            content.fullScreenCover(item: $selection) { selection in
                MineCollectionForwardSelectionView(
                    token: token,
                    request: selection.request,
                    onComplete: onComplete
                )
            }
        }
    }
}


private struct ForwardSelectionPresenter<Page: View>: ViewModifier {
    @Binding var isPresented: Bool
    let columnOverlayCenter: NEAdaptiveColumnOverlayCenter?
    @ViewBuilder var page: () -> Page
    @Environment(\.neAdaptiveViewport) private var viewport

    @ViewBuilder
    func body(content: Content) -> some View {
        if columnOverlayCenter != nil {
            content.neAdaptiveColumnOverlay(
                isPresented: $isPresented,
                detent: .fill,
                dimOpacity: 0,
                dismissOnDimTap: false
            ) {
                page().neAdaptiveNavigationPage(nil)
            }
        } else {
            // 与 Swift 一致：转发选择是整页，任何情况下都不退回半屏 sheet。
            content.fullScreenCover(isPresented: $isPresented) {
                page().neAdaptiveNavigationPage(nil)
            }
        }
    }
}


/// @ 成员选择：折叠屏列内用底部列覆盖呈现（与 Swift 的列内面板一致），非自适应仍用半屏 sheet。
struct MentionSelectionPresenter<Page: View>: ViewModifier {
    @Binding var isPresented: Bool
    @ViewBuilder var page: () -> Page
    @Environment(\.neAdaptiveColumnOverlayCenter) private var columnOverlayCenter

    @ViewBuilder
    func body(content: Content) -> some View {
        if columnOverlayCenter != nil {
            content.neAdaptiveColumnOverlay(
                isPresented: $isPresented,
                detent: .bottom(maxHeight: 460),
                dimOpacity: 0.25,
                dismissOnDimTap: true
            ) {
                page()
            }
        } else {
            content.sheet(isPresented: $isPresented) {
                page()
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
            }
        }
    }
}


/// 整页选择类页面：折叠屏列内整页覆盖（保留侧栏），无列容器时才全屏。
struct AdaptiveFullPagePresenter<Page: View>: ViewModifier {
    @Binding var isPresented: Bool
    @ViewBuilder var page: () -> Page
    @Environment(\.neAdaptiveColumnOverlayCenter) private var columnOverlayCenter

    @ViewBuilder
    func body(content: Content) -> some View {
        if columnOverlayCenter != nil {
            content.neAdaptiveColumnOverlay(
                isPresented: $isPresented,
                detent: .fill,
                dimOpacity: 0,
                dismissOnDimTap: false
            ) {
                // 覆盖页不是导航页：清掉继承的上下文，页内保留自己的返回/确定。
                page().neAdaptiveNavigationPage(nil)
            }
        } else {
            content.fullScreenCover(isPresented: $isPresented) {
                page().neAdaptiveNavigationPage(nil)
            }
        }
    }
}
