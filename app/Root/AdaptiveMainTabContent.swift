// Copyright (c) 2026 NetEase. All rights reserved.

import NEBaseUIKitSwiftUI
import NEChatKit
import NEChatUIKitSwiftUI
import NEContactUIKitSwiftUI
import NEConversationUIKitSwiftUI
import SwiftUI
import UIKit

/// The router installs this writer once; each login independently leases it.
@MainActor
private enum AdaptiveMainIngress {
    static let slot = DemoAdaptiveIngressSlot(router: NEChatUIKitSwiftUIClient.shared.router)
}

@MainActor
private final class AdaptiveMainSession: ObservableObject {
    let adapter: DemoAdaptivePresentationAdapter?

    init(login: DemoLoginScope, routeState: AppRouteState) {
        guard let slot = AdaptiveMainIngress.slot else {
            adapter = nil
            NEChatSwiftUILogger.log("adaptive main ingress unavailable")
            return
        }
        adapter = DemoAdaptivePresentationAdapter(
            login: login, router: slot.router, ingressSlot: slot,
            selection: .init(get: { [weak routeState] in routeState?.selectedTab.rawValue ?? -1 },
                             set: { [weak routeState] value in
                                 if let tab = AppTab(rawValue: value) { routeState?.selectedTab = tab }
                             }),
            factory: { payload, key, owner in
                let vm = ChatSessionViewModel.makeForOwnedPresentation(
                    context: payload.context, config: ChatSwiftUIConfigCenter.shared.current(),
                    initialMessages: payload.context.pendingMessages)
                return DemoChatPresentationEndpoint(owner: owner, key: key, viewModel: vm)
            },
            onDiagnostic: { NEChatSwiftUILogger.log("adaptive main \($0)") }
        )
    }
}

/// The login chooses this tree once; geometry only arranges its stable slots.
@MainActor
struct AdaptiveMainTabContent: View {
    @ObservedObject private var routeState: AppRouteState
    @StateObject private var session: AdaptiveMainSession
    private let login: DemoLoginScope

    init(routeState: AppRouteState, login: DemoLoginScope) {
        self.routeState = routeState
        self.login = login
        _session = StateObject(wrappedValue: AdaptiveMainSession(login: login, routeState: routeState))
    }

    var body: some View {
        if let adapter = session.adapter {
            AdaptiveMainShell(routeState: routeState, adapter: adapter, login: login)
        }
    }
}

@MainActor
private struct AdaptiveMainShell: View {
    @EnvironmentObject private var environment: AppEnvironment
    @ObservedObject var routeState: AppRouteState
    @ObservedObject var adapter: DemoAdaptivePresentationAdapter
    let login: DemoLoginScope
    @State private var started = false
    @StateObject private var forwardConfirmCenter = ExampleForwardConfirmCenter.shared

    private var configuration: NEAdaptiveConfiguration {
        var value = NEAdaptiveConfiguration(railWidth: 72, singleContentMinimumWidth: 240,
            masterMinimumWidth: 240, detailMinimumWidth: 320, dividerWidth: 1,
            mediumMasterWidth: 280, expandedMasterWidth: 320, masterMaximumWidth: 360)
        value.railUsesTrailingEdge = true
        value.contentTopInset = 12
        value.railBackTopInset = 168
        value.railBackButtonSize = 52
        return value
    }

    private var navigationScope: NEAdaptiveNavigationScope {
        .init(slot: .detail, sectionID: String(routeState.selectedTab.rawValue), generation: login.generation)
    }

    private var utilityPresented: Bool {
        guard adapter.state.utilityFlow != nil, adapter.mountedPresentation == nil,
              case .empty = adapter.state.phase else { return false }
        return true
    }

    private var windowOverlayPresentationID: UUID? {
        guard started, environment.isLoggedIn, environment.loginSessionID == login.generation,
              adapter.state.login == login else { return nil }
        if let ticket = adapter.mountedPresentation,
           ticket.owner.loginGeneration == login.generation { return ticket.owner.occurrenceID }
        if utilityPresented, let flow = adapter.state.utilityFlow,
           flow.login == login, flow.sectionID == routeState.selectedTab.rawValue { return flow.id }
        return nil
    }

    private var showsDetail: Bool { adapter.mountedPresentation != nil || adapter.state.utilityFlow != nil }

    var body: some View {
        NEAdaptiveGeometryReader { snapshot in
            NEAdaptiveShellView(snapshot: snapshot, configuration: configuration,
                showsDetail: showsDetail, sectionCount: AppTab.allCases.count,
                navigationScope: navigationScope, isInteractive: started,
                masterBackground: DemoSettingStyle.pageBackground(environment.themeMode),
                detailBackground: chatToken.pageBackground, dividerColor: Color(UIColor.separator),
                onLayout: { _, decision, revision in
                    let kind: DemoAcceptedShellLayoutKind
                    switch decision.mode {
                    case .compact?: kind = .compact
                    case .medium?, .expanded?: kind = .paired
                    case nil: kind = .legacy
                    }
                    adapter.acceptedShellLayout(.init(login: login, revision: revision, kind: kind))
                },
                master: {
                    ZStack {
                        rootSlot(.conversation)
                        rootSlot(.contact)
                        rootSlot(.mine)
                    }
                }, detail: {
                    ZStack {
                      ForEach(adapter.state.utilityHostFlows, id: \.hostIdentity) { flow in
                        DemoAdaptiveUtilityHost(adapter: adapter, flow: flow,
                            isPresented: utilityPresented && adapter.state.utilityFlow == flow)
                      }
                      if adapter.mountedPresentation != nil {
                        DemoAdaptiveChatDetailHost(adapter: adapter, acceptedLogin: login, options: options)
                            .neAdaptiveNavigationPage(.init(isEnabled: true, slot: .detail,
                                sectionID: String(routeState.selectedTab.rawValue), generation: login.generation,
                                depth: 1, migratesControls: true))
                      } else if adapter.state.utilityFlow == nil {
                        // 对齐 Swift 的详情列占位：按分区给文案，并按皮肤取胶垫占位图。
                        NECommonEmptyStateView(state: .init(titleKey: emptyDetailTitle.key,
                            fallbackTitle: emptyDetailTitle.fallback,
                            imageKind: .user))
                          .frame(maxWidth: .infinity, maxHeight: .infinity)
                          .background(DemoSettingStyle.pageBackground(environment.themeMode))
                          .neCommonTheme(DemoSettingStyle.commonTheme(environment.themeMode))
                      }
                    }
                }, rail: { decision, geometry, config, navigation in
                    let fallback = navigation == nil ? utilityBackNavigation : nil
                    let railGeometry = fallback == nil ? geometry : NEAdaptiveLayoutPolicy.resolveRail(
                        snapshot: snapshot, configuration: config, decision: decision,
                        showsBack: true, actionCount: 0, sectionCount: AppTab.allCases.count)
                    NEAdaptiveRailView(geometry: railGeometry, railFrame: decision.railFrame,
                        configuration: config, style: railStyle, sections: sections,
                        selectedSectionID: String(routeState.selectedTab.rawValue),
                        navigation: navigation ?? utilityBackNavigation,
                        showsSections: decision.isPaired || !showsDetail,
                        onSelectSection: selectSection)
                }, legacyNavigation: {
                    HStack(spacing: 0) {
                        ForEach(AppTab.allCases) { tab in
                            Button { selectSection(String(tab.rawValue)) } label: {
                                VStack(spacing: 4) {
                                    ExampleAssetIcon(name: tab.imageName(style: environment.themeMode,
                                        selected: routeState.selectedTab == tab), size: 24)
                                    Text(tab.title()).font(.system(size: 12))
                                }.frame(maxWidth: .infinity)
                            }
                        }
                    }.background(chatToken.navigationBackground)
                })
                .neCommonWindowOverlayHost(presentationID: windowOverlayPresentationID,
                    navigationScope: navigationScope, size: snapshot.size)
        }
        // 对齐 Swift：转发确认的蒙层覆盖整个窗口（含侧栏），确认弹窗浮在最上层。
        .overlay {
            if let confirm = forwardConfirmCenter.content {
                confirm
            }
        }
        .onAppear {
            guard !started, environment.loginSessionID == login.generation else { return }
            started = adapter.start()
        }
        .onChange(of: environment.isLoggedIn) { loggedIn in
            if !loggedIn { adapter.stop() }
        }
        .onChange(of: environment.loginSessionID) { generation in
            if generation != login.generation { adapter.stop() }
        }
        .onDisappear {
            if !environment.isLoggedIn || environment.loginSessionID != login.generation { adapter.stop() }
        }
    }

    private var chatToken: ChatThemeToken { environment.themeMode == .fun ? .fun : .normal }

    private var utilityBackNavigation: NEAdaptiveNavigationDescriptor? {
        guard utilityPresented, let flow = adapter.state.utilityFlow,
              flow.kind == .conversationSearch else { return nil }
        return .init(ownerID: flow.id.uuidString,
            context: .init(isEnabled: true, slot: .detail, sectionID: String(flow.sectionID),
                           generation: flow.login.generation, depth: 1, migratesControls: true),
            title: NEConversationUIKitSwiftUIBundle.localized("search", value: "Search"),
            back: .init(label: .init(id: "back", title: ""),
                        accessibilityLabel: NEBaseUIKitSwiftUIBundle.localized("common_back", fallback: "Back"),
                        perform: { adapter.closeUtility(flowID: flow.id) }))
    }

    private var railStyle: NEAdaptiveRailStyle {
        let tint = environment.themeMode == .fun
            ? NEUIKitSwiftUIStyle.ColorToken.funTheme : NEUIKitSwiftUIStyle.ColorToken.normalTheme
        // Same palette as the UIKit rail appearance (NETabBarController):
        // icons #C5C9D2 / titles #999999 when unselected, the skin theme colour
        // when selected, and count badges on the theme colour.
        let value = NEAdaptiveRailStyle(background: chatToken.navigationBackground,
            controlBackground: chatToken.navigationBackground, controlBorder: Color(UIColor.separator),
            // 对齐 UIKit：侧栏返回/操作统一用深色（railActionTextColor = .label），
            // 不随皮肤主题色变化。
            backTint: NEUIKitSwiftUIStyle.ColorToken.darkText,
            actionTint: NEUIKitSwiftUIStyle.ColorToken.darkText,
            selectedTint: tint, normalTint: Color(hex: 0xC5C9D2),
            selectedTitleTint: tint, normalTitleTint: NEUIKitSwiftUIStyle.ColorToken.lightText,
            badgeBackground: tint, badgeForeground: .white)
        return value
    }

    /// Swift 的详情列占位按分区区分：消息/通讯录/我。
    private var emptyDetailTitle: (key: String, fallback: String) {
        switch routeState.selectedTab {
        case .conversation: return ("adaptive_empty_conversation", "请选择会话")
        case .contact: return ("adaptive_empty_contact", "请选择联系人")
        case .mine: return ("adaptive_empty_mine", "请选择功能")
        }
    }

    private var sections: [NEAdaptiveRailSection] {
        AppTab.allCases.map { tab in
            let unread = tab == .conversation ? routeState.conversationHasUnread
                : (tab == .contact && routeState.contactHasUnread)
            return .init(id: String(tab.rawValue), title: tab.title(),
                icon: .init(assetName: tab.imageName(style: environment.themeMode, selected: false)),
                selectedIcon: .init(assetName: tab.imageName(style: environment.themeMode, selected: true)),
                badge: unread ? "●" : nil, accessibilityIdentifier: "id.adaptive.section.\(tab.rawValue)")
        }
    }

    private func selectSection(_ value: String) {
        guard started, let raw = Int(value), AppTab(rawValue: raw) != nil else { return }
        // 切 tab 时关掉聊天列的覆盖页，避免其侧栏动作（未限定分区）跟到别的 tab。
        NEAdaptiveColumnOverlayCenter.current?.dismissAll()
        adapter.selectSection(raw)
    }

    private func options(_ owner: ChatPresentationOwner) -> DemoOwnedChatLeafOptions {
        .init(browser: { url, title in AnyView(DemoWebPageView(title: title, url: url)) },
              replaceChat: { _ in NEChatSwiftUILogger.log("adaptive main outward chat pending owner=\(owner.occurrenceID)") },
              botSubSessionRemoved: { adapter.returnFromChat(owner: owner) },
              teamLifecycleExit: { _ in adapter.returnFromChat(owner: owner) })
    }

    private func rootSlot(_ tab: AppTab) -> some View {
        AdaptiveRootContentSlot(isPresented: routeState.selectedTab == tab) {
            AdaptiveMainRootPage(tab: tab, isSelected: routeState.selectedTab == tab,
                                 isStarted: started, adapter: adapter, login: login)
        }
    }
}

@MainActor
private struct AdaptiveMainRootPage: View {
    private struct SourcePresentationInput: Equatable {
        let epoch: UInt64
        let isPresented: Bool
    }

    @EnvironmentObject private var environment: AppEnvironment
    @Environment(\.neAdaptiveViewport) private var viewport
    @Environment(\.neAdaptiveColumnOverlayCenter) private var columnOverlayCenter
    let tab: AppTab
    let isSelected: Bool
    let isStarted: Bool
    @ObservedObject var adapter: DemoAdaptivePresentationAdapter
    let login: DemoLoginScope
    @State private var sourceLease: DemoSourceLeaseID?
    @State private var submittedReceipt: DemoSourceReceipt?
    @State private var lifecycleID = UUID()

    private var isPresented: Bool { isStarted && isSelected && viewport?.isPresented == true }

    var body: some View {
        NavigationStack {
            Group {
                switch tab {
                case .conversation:
                    AdaptiveConversationRootContent(presentationActions: .init(
                        openChat: openConversation,
                        openSearch: openSearch,
                        openAction: { _ in pending("conversation action") },
                        ownedSearchOverride: nil,
                        ownedActionOverride: openConversationAction,
                        beginSelection: beginConversationSelection))
                        .simultaneousGesture(TapGesture().onEnded {
                            // 切换会话时先关掉旧会话的列内覆盖页（如添加群成员页），
                            // 否则新会话被旧覆盖页盖住，看起来“点了没反应”。
                            columnOverlayCenter?.dismissAll()
                        })
                case .contact:
                    AdaptiveContactRootContent(style: environment.themeMode == .fun ? .fun : .normal)
                        .contactPresentationActions(.init(open: openContactRequest))
                case .mine:
                    DemoMineRootContent(presentation: .init(
                        openProfile: { openMine(.profile) }, openSettings: { openMine(.settings) },
                        openCollection: { openMine(.collection) }, openAbout: { openMine(.about) }))
                }
            }
            .neAdaptivePageViewport()
            .environment(\.neAdaptiveSectionID, String(tab.rawValue))
            .neAdaptivePageLifecycle(onAppear: registerPresentedSource, onDisappear: hideSource)
            .neAdaptivePageLifecycleScope(.init(occurrenceID: lifecycleID, isPresented: isPresented))
        }
        .onChange(of: SourcePresentationInput(epoch: adapter.state.sectionEpoch, isPresented: isPresented)) { input in
            guard input.isPresented, input.epoch == adapter.state.sectionEpoch,
                  adapter.state.login == login else { return }
            registerPresentedSource()
        }
    }

    private func registerPresentedSource() {
        guard adapter.state.login == login else { return }
        if let sourceLease, let receipt = submittedReceipt, receipt.leaseID == sourceLease,
           let snapshot = adapter.receiptSnapshot(receipt) {
            // Expansion may reveal the root while this detached open is still
            // mounting. Geometry must not revoke its accepted source.
            if case .terminal = snapshot.state {} else { return }
        }
        if let sourceLease { adapter.removeSource(sourceLease) }
        submittedReceipt = nil
        sourceLease = adapter.registerSource(id: UUID(), sectionID: tab.rawValue,
            page: .init(id: UUID(), routeID: "root.\(tab.rawValue)"),
            returnOrigin: .init(sectionID: tab.rawValue, retainedPrefix: []))
    }

    private func hideSource() {
        if let sourceLease { adapter.setSourceActivity(sourceLease, .hidden) }
    }

    private func openConversation(_ route: ConversationRouteContext) {
        pending("uncaptured conversation route")
    }

    private func beginConversationSelection() -> ConversationSearchSelectionAttempt? {
        guard isPresented, adapter.state.login == login,
              let capture = captureCurrentRootSource() else { return nil }
        let adapter = adapter, login = login, receiptBinding = $submittedReceipt
        return .init(isCurrent: { [weak adapter] in
            guard let adapter else { return false }
            return adapter.state.login == login && adapter.isCurrentCapture(capture)
        }, open: { [weak adapter] route in
            guard let adapter, adapter.state.login == login,
                  adapter.isCurrentCapture(capture) else { return }
            let context = ChatSessionContext(kind: route.isRobot ? .botSubSession : route.kind,
                conversationId: route.conversationId, title: route.title,
                sessionId: route.targetId, sessionName: route.title)
            if route.isRobot {
                _ = adapter.openOwnedUtility(.botSubSessionList(context), from: capture)
                return
            }
            let destination = route.kind == .team
                ? NEChatSwiftUIRoute.teamChat(context) : NEChatSwiftUIRoute.p2pChat(context)
            if case let .reserved(receipt) = adapter.submit(destination, from: capture,
                delivery: .direct, disposition: .detachAfterAdmission) {
                receiptBinding.wrappedValue = receipt
            }
        }, finish: { [weak adapter] in
            _ = adapter?.releaseCapturedSource(capture)
        })
    }

    private func openSearch() {
        guard adapter.state.login == login, let capture = captureCurrentRootSource() else { return }
        adapter.openConversationSearch(from: capture)
    }

    private func openConversationAction(_ action: ConversationAction) {
        guard adapter.state.login == login, let capture = captureCurrentRootSource() else { return }
        adapter.openConversationAction(action, from: capture)
    }

    private func openContactRequest(_ request: ContactRouteRequest) {
        guard adapter.state.login == login, let capture = captureCurrentRootSource() else { return }
        if let receipt = adapter.openContactDestination(request, from: capture) { submittedReceipt = receipt }
    }

    private func openMine(_ destination: DemoMineDestination) {
        guard adapter.state.login == login, let capture = captureCurrentRootSource() else { return }
        adapter.openMineDestination(destination, from: capture)
    }

    private func captureCurrentRootSource() -> DemoSourceCaptureToken? {
        var capture = sourceLease.flatMap { adapter.captureSource($0) }
        if capture == nil, let sourceLease, let receipt = submittedReceipt,
           receipt.leaseID == sourceLease,
           let snapshot = adapter.receiptSnapshot(receipt), case .terminal = snapshot.state {
            // A paired root can stay on screen after a detached submission.
            // A new real click may renew only that exact terminal source.
            registerPresentedSource()
            capture = self.sourceLease.flatMap { adapter.captureSource($0) }
        }
        return capture
    }

    private func pending(_ entry: String) {
        NEChatSwiftUILogger.log("adaptive main entry pending: \(entry)")
    }
}
