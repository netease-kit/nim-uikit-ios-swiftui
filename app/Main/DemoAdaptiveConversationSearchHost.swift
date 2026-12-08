// Copyright (c) 2026 NetEase. All rights reserved.

import NEBaseUIKitSwiftUI
import NEChatUIKitSwiftUI
import NEConversationUIKitSwiftUI
import NETeamUIKitSwiftUI
import NIMSDK
import SwiftUI

/// Keeps an existing utility renderer alive only for its accepted flow.
@MainActor
struct DemoAdaptiveUtilityHost: View {
    @EnvironmentObject private var environment: AppEnvironment
    @ObservedObject var adapter: DemoAdaptivePresentationAdapter
    let flow: DemoUtilityFlow
    let isPresented: Bool
    @State private var sourceLease: DemoSourceLeaseID?
    @State private var submittedReceipt: DemoSourceReceipt?
    @StateObject private var aiRobotRouteStore = AIRobotRouteStore()

    var body: some View {
        Group {
            if flow.usesMyRobotsNavigation {
                scopedUtilityContent
            } else {
                NavigationStack { scopedUtilityContent }
            }
        }
        .neAdaptiveNavigationPage(.init(isEnabled: true, slot: .detail,
            sectionID: String(flow.sectionID), generation: flow.login.generation,
            depth: 1, migratesControls: true, isPresented: isPresented))
        .environment(\.neCommonLocalBackAction, close)
        .neCommonWindowOverlayPresentation(isPresented ? flow.id : nil)
        .neAdaptivePageSourceActions(pageSourceActions)
        .neChatOwnedPresentationActions(.init(open: openOwnedRoute))
        .neTeamOwnedPresentationActions(.init(open: openOwnedTeam))
        .opacity(isPresented ? 1 : 0)
        .allowsHitTesting(isPresented)
        .accessibilityHidden(!isPresented)
    }

    private var scopedUtilityContent: some View {
        utilityContent
            .neAdaptivePageViewport()
            .neAdaptivePageLifecycle(onAppear: registerSource, onDisappear: hideSource)
            .neAdaptivePageLifecycleScope(.init(occurrenceID: flow.hostIdentity, isPresented: isPresented))
    }

    private var destinationFactory: DemoLegacyDestinationFactory {
        DemoLegacyDestinationFactory(
            environment: environment,
            aiRobotRouteStore: { aiRobotRouteStore },
            actions: .init(
                openConversation: { _ in unavailable() },
                completeForwardSelection: { _ in unavailable() },
                completeContactSelection: { _, _ in unavailable() },
                openTeamConversation: { _ in unavailable() },
                appendRoute: { _ in unavailable() },
                openChatRoute: { _ in unavailable() },
                closeAIRobot: unavailable),
            browser: { url, title in AnyView(DemoWebPageView(title: title, url: url)) },
            searchPresentationActions: .init(
                close: { adapter.closeUtility(expected: flow) },
                beginSelection: beginSelection)
        )
    }

    @ViewBuilder
    private var utilityContent: some View {
        switch flow.kind {
        case .conversationSearch:
            destinationFactory.make(.conversationSearch)
        case let .conversationAction(action):
            destinationFactory.makeConversationAction(action)
        case .aiRobot:
            if let state = adapter.aiRobotState(for: flow) {
                destinationFactory.makeAIRobot(state, onClose: close,
                    ownedNavigation: flow.usesMyRobotsNavigation ? .init(
                        isCurrent: { isPresented && isCurrentFlow }) : nil)
            }
        case .botSubSessionList:
            if let context = adapter.botSubSessionContext(for: flow) {
                destinationFactory.makeBotSubSessionList(context)
            }
        case let .contact(request):
            destinationFactory.makeContactDestination(request)
        case let .mine(destination):
            destinationFactory.makeMineDestination(destination)
        }
    }

    private func close() { adapter.closeUtility(expected: flow) }

    private var sourceReturnOrigin: DemoReturnOrigin {
        switch flow.kind {
        case .conversationAction(.createDiscussion), .conversationAction(.createSeniorTeam):
            return .init(sectionID: flow.sectionID, retainedPrefix: [])
        case let .contact(request):
            if case .userInfo = request.kind {
                return .init(sectionID: flow.sectionID, retainedPrefix: [])
            }
            return flow.returnOrigin
        default: return flow.returnOrigin
        }
    }

    private var pageSourceActions: NEAdaptivePageSourceActions {
        let adapter = adapter, flow = flow, origin = sourceReturnOrigin
        return .init(appear: { [weak adapter] host in
            adapter?.pageSourceAppeared(hostID: host, flow: flow, returnOrigin: origin)
        }, hide: { [weak adapter] host in
            adapter?.pageSourceHidden(hostID: host)
        }, capture: { [weak adapter] host in
            adapter?.capturePageSource(hostID: host, flow: flow)
        })
    }

    private func openOwnedRoute(_ source: NEAdaptivePresentationSource, _ route: NEChatSwiftUIRoute) -> Bool {
        guard isPresented, isCurrentFlow,
              let capture = adapter.resolveSynchronousOwnedSource(sourceID: source.id) else { return false }
        if case let .botSubSessionList(context) = route, flow.usesMyRobotsNavigation,
           let admission = aiRobotRouteStore.myRobotsAdmission() {
            guard let target = adapter.openMyRobotsBotList(context, from: capture,
                expected: flow, admission: admission) else { return false }
            if adapter.state.myRobotsCompactReturn?.targetFlowID == target.id {
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                let removed = withTransaction(transaction) {
                    aiRobotRouteStore.removeAdmittedDetail(admission)
                }
                if !removed { adapter.discardMyRobotsReturn(target: target, origin: flow) }
            }
            return true
        }
        switch route {
        case .aiRobot, .botSubSessionList:
            return adapter.openOwnedUtility(route, from: capture)
        default:
            guard case let .reserved(receipt) = adapter.submit(route, from: capture,
                delivery: .direct, disposition: .detachAfterAdmission) else { return false }
            return adapter.receiptWasAccepted(receipt)
        }
    }

    private func openOwnedTeam(_ source: NEAdaptivePresentationSource, _ conversationID: String) -> Bool {
        let teamID = V2NIMConversationIdUtil.conversationTargetId(conversationID) ?? conversationID
        return openOwnedRoute(source, .teamChat(.init(kind: .team, conversationId: conversationID,
            sessionId: teamID)))
    }

    private var isCurrentFlow: Bool { adapter.state.utilityFlow == flow && adapter.state.login == flow.login }

    private func registerSource() {
        guard isCurrentFlow else { return }
        switch flow.kind {
        case .conversationSearch: break
        default: return // New producers own their actual native page occurrence.
        }
        if let sourceLease, let receipt = submittedReceipt, receipt.leaseID == sourceLease,
           let snapshot = adapter.receiptSnapshot(receipt) {
            if case .terminal = snapshot.state {} else { return }
        }
        if let sourceLease { adapter.removeSource(sourceLease) }
        submittedReceipt = nil
        sourceLease = adapter.registerSource(id: UUID(), sectionID: flow.sectionID,
            page: flow.page, returnOrigin: flow.returnOrigin)
    }

    private func hideSource() {
        if let sourceLease { adapter.setSourceActivity(sourceLease, .hidden) }
    }

    private func beginSelection() -> ConversationSearchSelectionAttempt? {
        guard isCurrentFlow, flow.kind == .conversationSearch else { return nil }
        var capture = sourceLease.flatMap { adapter.captureSource($0) }
        if capture == nil, let sourceLease, let receipt = submittedReceipt, receipt.leaseID == sourceLease,
           let snapshot = adapter.receiptSnapshot(receipt), case .terminal = snapshot.state {
            registerSource()
            capture = self.sourceLease.flatMap { adapter.captureSource($0) }
        }
        guard let capture else { return nil }
        let expectedFlow = flow
        let adapter = adapter
        let receiptBinding = $submittedReceipt
        // Only source identity crosses the async team validation; no View or VM.
        return .init(isCurrent: { [weak adapter] in
            adapter?.state.searchFlow == expectedFlow && adapter?.isCurrentCapture(capture) == true
        }, open: { [weak adapter, receiptBinding] route in
            guard let adapter, adapter.state.utilityFlow == expectedFlow,
                  adapter.isCurrentCapture(capture), let chat = LegacyConversationChatRoute(route) else { return }
            let destination = chat.kind == .team
                ? NEChatSwiftUIRoute.teamChat(chat.context) : NEChatSwiftUIRoute.p2pChat(chat.context)
            if case let .reserved(receipt) = adapter.submit(destination, from: capture,
                delivery: .direct, disposition: .detachAfterAdmission) {
                receiptBinding.wrappedValue = receipt
            }
        }, finish: { [weak adapter] in
            _ = adapter?.releaseCapturedSource(capture)
        })
    }

    private func unavailable() {
        NEChatSwiftUILogger.log("adaptive search unexpected legacy action")
    }
}

// Existing internal callers keep the same Search initializer without a second host.
typealias DemoAdaptiveConversationSearchHost = DemoAdaptiveUtilityHost
