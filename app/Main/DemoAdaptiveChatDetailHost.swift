// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import NEBaseUIKitSwiftUI
import NEChatUIKitSwiftUI
import NEAISearchKitSwiftUI
import SwiftUI

/// Mounts the adapter's accepted endpoint without creating a chat or another route path.
@MainActor
struct DemoAdaptiveChatDetailHost: View {
    @ObservedObject var adapter: DemoAdaptivePresentationAdapter
    let acceptedLogin: DemoLoginScope
    let options: @MainActor (ChatPresentationOwner) -> DemoOwnedChatLeafOptions

    var body: some View {
        if let ticket = adapter.mountedPresentation,
           let endpoint = ticket.endpoint as? DemoChatPresentationEndpoint,
           ticket.owner == endpoint.owner,
           adapter.state.login == acceptedLogin,
           endpoint.key.login == acceptedLogin,
           ticket.owner.loginGeneration == acceptedLogin.generation {
            DemoAdaptiveChatDetailOccurrence(
                adapter: adapter, endpoint: endpoint, transitionID: ticket.transitionID,
                acceptedLogin: acceptedLogin, options: options(ticket.owner)
            )
            .neCommonWindowOverlayPresentation(ticket.owner.occurrenceID)
            .id(ticket.owner.occurrenceID)
        }
    }
}

@MainActor
private struct DemoAdaptiveChatDetailOccurrence: View {
    @Environment(\.neAdaptiveViewport) private var viewport
    @ObservedObject private var adapter: DemoAdaptivePresentationAdapter
    @ObservedObject private var commands: ChatPresentationCommandChannel
    // The selection service is observed, not merely referenced: forward, mention
    // and team-invite selection routes are published here and nothing would
    // present them in the adaptive detail otherwise.
    @StateObject private var selectionService = ExampleChatSelectionBoundaryService.shared
    // The adaptive detail owns the AI word-search column panel; the root
    // window-level presenter steps aside while this host is mounted.
    @ObservedObject private var viewModel: ChatSessionViewModel
    @ObservedObject private var aiSearchClient = NEAISearchSwiftUIClient.shared
    @Environment(\.neAdaptiveColumnOverlayCenter) private var columnOverlayCenter
    @Environment(\.neAdaptiveNavigationContext) private var navigationContext
    @State private var aiSearchOverlayID = UUID()
    @State private var aiSearchHoldsFocusGate = false
    private let endpoint: DemoChatPresentationEndpoint
    private let transitionID: UUID
    private let acceptedLogin: DemoLoginScope
    private let options: DemoOwnedChatLeafOptions

    init(adapter: DemoAdaptivePresentationAdapter, endpoint: DemoChatPresentationEndpoint,
         transitionID: UUID, acceptedLogin: DemoLoginScope, options: DemoOwnedChatLeafOptions) {
        self.adapter = adapter
        self.endpoint = endpoint
        self.viewModel = endpoint.viewModel
        self.commands = endpoint.commands
        self.transitionID = transitionID
        self.acceptedLogin = acceptedLogin
        self.options = options
    }

    var body: some View {
        NavigationStack {
            if let leaf = try? DemoOwnedChatLeaf(
                endpoint: endpoint, acceptedLogin: acceptedLogin,
                shellPresented: viewport?.isPresented ?? false,
                isInteractive: viewport?.isInteractive ?? false, options: options
            ) {
                leaf
                    .environment(\.neChatChildRouteBackAction, returnFromChat)
                    .neAdaptivePageViewport()
                    .neAdaptivePageSourceActions(pageSourceActions)
                    .neChatOwnedPresentationActions(ownedActions)
            }
        }
        // 列内 AI 划词搜：遮罩/面板只覆盖当前列，侧栏返回先关面板。
        .aiWordSearchColumnPresenter()
        // 文本预览：自适应下必须是列内覆盖页，并挂在整列之上——它可能由 push
        // 进来的标记/历史记录页触发，放在 ChatView 内部会被上层页面盖住。
        .neAdaptiveColumnOverlay(
            isPresented: textPreviewColumnBinding,
            detent: .fill,
            dimOpacity: 0,
            dismissOnDimTap: false
        ) {
            if let preview = textPreviewState {
                ChatTextPreviewView(
                    preview: preview,
                    token: endpoint.viewModel.config.themeToken,
                    browserDestination: options.browser
                ) { url, displayText, preview in
                    endpoint.viewModel.handleURLInteraction(
                        url, displayText: displayText, source: .textPreview, preview: preview
                    )
                }
                .environment(\.neChatChildRouteBackAction, {
                    endpoint.viewModel.clearRoute()
                })
                .id(preview.messageId)
            }
        }
        // Mirrors the legacy ChatRouteHostView presenters: the adaptive detail
        // owns the same selection routes (discuss uses the chat-owned child).
        .modifier(MentionSelectionPresenter(isPresented: mentionSelectionIsPresented) {
            selectionDestination
        })
        .modifier(AdaptiveFullPagePresenter(isPresented: teamInviteSelectionIsPresented) {
            selectionDestination
        })
        // 对齐 Swift：转发选择是整页推入（详情列内覆盖），不是半屏 sheet。
        .neAdaptiveColumnOverlay(
            isPresented: forwardSelectionIsPresented,
            detent: .fill,
            dimOpacity: 0,
            dismissOnDimTap: false
        ) {
            // 页内保留返回，侧栏只接管「多选」。
            selectionDestination.neAdaptiveNavigationPage(nil)
        }
        .onAppear {
            acknowledgeCurrentMount()
            syncAISearchOverlay()
        }
        .onChange(of: aiSearchClient.activeRoute?.id) { routeID in
            syncAISearchOverlay()
            if routeID != nil {
                if !aiSearchHoldsFocusGate {
                    aiSearchHoldsFocusGate = true
                    NECommonChatFocusGate.shared.acquire()
                }
            } else if aiSearchHoldsFocusGate {
                aiSearchHoldsFocusGate = false
                NECommonChatFocusGate.shared.release()
            }
        }
        .onDisappear {
            if aiSearchHoldsFocusGate {
                aiSearchHoldsFocusGate = false
                NECommonChatFocusGate.shared.release()
            }
            if isCurrentTicket {
                selectionService.cancelCurrentRoute()
            }
            selectionService.cancelDiscuss(ticket: selectionTicket)
            columnOverlayCenter?.unregister(id: aiSearchOverlayID)
            // The panel belongs to this column; leaving it must not leave the
            // route mounted for the window-level presenter to pick up.
            aiSearchClient.dismissActiveRoute()
        }
        .onChange(of: commands.isReadyForCommands) { _ in acknowledgeCurrentMount() }
        .onChange(of: commands.viewStatus) { _ in acknowledgeCurrentMount() }
    }

    private var selectionDestination: some View {
        Group {
            if let route = selectionService.route {
                ExampleChatSelectionDestinationView(
                    route: route,
                    chatToken: endpoint.viewModel.config.themeToken,
                    service: selectionService
                )
            }
        }
    }

    private var mentionSelectionIsPresented: Binding<Bool> {
        selectionRouteBinding { if case .mention = $0 { return true } else { return false } }
    }

    private var teamInviteSelectionIsPresented: Binding<Bool> {
        selectionRouteBinding { if case .teamInvite = $0 { return true } else { return false } }
    }

    private var overlayPageContext: NEAdaptiveNavigationContext? {
        guard var context = navigationContext else { return nil }
        context.depth += 1
        context.isEnabled = true
        context.migratesControls = true
        context.isPresented = true
        return context
    }

    private var forwardSelectionIsPresented: Binding<Bool> {
        selectionRouteBinding { if case .forward = $0 { return true } else { return false } }
    }

    private func selectionRouteBinding(
        matching: @escaping (ExampleChatSelectionRoute) -> Bool
    ) -> Binding<Bool> {
        Binding(
            get: { isCurrentTicket && selectionService.route.map(matching) == true },
            set: { presented in
                guard !presented, isCurrentTicket else { return }
                selectionService.cancelCurrentRoute()
            }
        )
    }

    private var selectionTicket: ExampleOwnedDiscussSelectionTicket {
        .init(owner: endpoint.owner, transitionID: transitionID,
              endpointIdentity: ObjectIdentifier(endpoint))
    }

    private var pageSourceActions: NEAdaptivePageSourceActions {
        .init(appear: { host in
            guard isCurrentTicket else { return }
            adapter.detailPageSourceAppeared(hostID: host,
                page: .init(id: host, routeID: "chat.child"), owner: endpoint.owner)
        }, hide: { host in adapter.pageSourceHidden(hostID: host) }, capture: { host in
            guard isCurrentTicket else { return nil }
            return adapter.captureDetailPageSource(hostID: host, owner: endpoint.owner)
        })
    }

    private var ownedActions: NEChatOwnedPresentationActions {
        let currentAdapter = adapter, currentEndpoint = endpoint, currentCommands = commands
        let expectedTransition = transitionID, expectedLogin = acceptedLogin
        let currentDetail: () -> Bool = { [weak currentAdapter, weak currentEndpoint, weak currentCommands] in
            guard let adapter = currentAdapter, let endpoint = currentEndpoint, let commands = currentCommands,
                  Self.isCurrentTicket(adapter: adapter, endpoint: endpoint, commands: commands,
                    transitionID: expectedTransition, acceptedLogin: expectedLogin),
                  case let .ready(detail) = adapter.state.phase else { return false }
            return detail.owner == endpoint.owner
        }
        let child: (UUID) -> NEChatOwnedDiscussSelectionChild? = { page in
            guard isCurrentTicket else { return nil }
            return selectionService.ownedDiscussChild(ticket: selectionTicket,
                pageOccurrenceID: page, chatToken: endpoint.viewModel.config.themeToken)
        }
        let source = NEChatOwnedDiscussSelectionSource(
            objectWillChange: selectionService.objectWillChange, child: child)
        return .init(open: { source, route in
            guard isCurrentTicket,
                  let token = adapter.resolveSynchronousOwnedSource(sourceID: source.id) else { return false }
            switch route {
            case .aiRobot, .botSubSessionList:
                return adapter.openOwnedUtility(route, from: token)
            default:
                guard case let .reserved(receipt) = adapter.submit(route, from: token,
                    delivery: .direct, disposition: .detachAfterAdmission) else { return false }
                return adapter.receiptWasAccepted(receipt)
            }
        }, discussSelectionHandler: selectionService.p2pDiscussSelectionHandler(
            ticket: selectionTicket, isCurrent: { isCurrentTicket }),
        discussSelectionChild: child, openCreatedDiscussion: { source, context in
            guard isCurrentTicket,
                  let token = adapter.resolveSynchronousOwnedSource(sourceID: source.id) else { return false }
            return adapter.openCreatedDiscussion(context, from: token)
        }, isCurrentDetailPage: currentDetail, discussSelectionSource: source)
    }

    private var isCurrentTicket: Bool {
        Self.isCurrentTicket(adapter: adapter, endpoint: endpoint, commands: commands,
            transitionID: transitionID, acceptedLogin: acceptedLogin)
    }

    private static func isCurrentTicket(adapter: DemoAdaptivePresentationAdapter,
        endpoint: DemoChatPresentationEndpoint, commands: ChatPresentationCommandChannel,
        transitionID: UUID, acceptedLogin: DemoLoginScope) -> Bool {
        guard let ticket = adapter.mountedPresentation,
              ticket.owner == endpoint.owner, ticket.transitionID == transitionID,
              let current = ticket.endpoint as? DemoChatPresentationEndpoint,
              current === endpoint, adapter.state.login == acceptedLogin,
              endpoint.key.login == acceptedLogin,
              endpoint.owner.loginGeneration == acceptedLogin.generation,
              commands.owner == endpoint.owner else { return false }
        return true
    }

    private var textPreviewState: ChatTextPreviewState? {
        guard case let .textPreview(preview)? = viewModel.state.route.currentRoute else { return nil }
        return preview
    }

    private var textPreviewColumnBinding: Binding<Bool> {
        Binding(
            get: { textPreviewState != nil },
            set: { presented in
                if !presented {
                    viewModel.clearRoute()
                }
            }
        )
    }

    /// 把列内 AI 面板登记给外壳：侧栏返回先关面板而不是退出聊天。
    private func syncAISearchOverlay() {
        guard let center = columnOverlayCenter else { return }
        guard aiSearchClient.activeRoute != nil else {
            center.unregister(id: aiSearchOverlayID)
            return
        }
        center.register(.init(id: aiSearchOverlayID, dismiss: { [weak aiSearchClient] in
            aiSearchClient?.dismissActiveRoute()
        }))
    }

    private func acknowledgeCurrentMount() {
        guard isCurrentTicket, commands.isReadyForCommands,
              let status = commands.viewStatus, status.owner == endpoint.owner else { return }
        adapter.mounted(owner: endpoint.owner, transitionID: transitionID)
        adapter.refreshViewStatus(owner: endpoint.owner)
    }

    private func returnFromChat() {
        guard isCurrentTicket else { return }
        adapter.returnFromChat(owner: endpoint.owner)
    }
}
