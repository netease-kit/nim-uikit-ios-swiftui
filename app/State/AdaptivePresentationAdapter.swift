// Copyright (c) 2026 NetEase. All rights reserved.

import Combine
import Foundation
import NEBaseUIKitSwiftUI
import NEChatKit
import NEChatUIKitSwiftUI
import NEConversationUIKitSwiftUI
import NEContactUIKitSwiftUI
import NIMSDK

struct DemoAdaptiveChatPayload {
  let route: NEChatSwiftUIRoute
  let context: ChatSessionContext
  let selection: PinMessageSelection?
}

@MainActor
protocol DemoPresentationEndpoint: AnyObject {
  var owner: ChatPresentationOwner { get }
  var key: DemoChatKey { get }
  var isReadyForCommands: Bool { get }
  var viewStatus: ChatPresentationViewStatus? { get }
  func begin() -> Bool
  func invalidateCommands()
  func end() -> Bool
  func offer(id: UUID, command: ChatPresentationCommand,
             completion: @escaping (ChatPresentationCommandResult) -> Void)
}

@MainActor
final class DemoChatPresentationEndpoint: DemoPresentationEndpoint {
  let owner: ChatPresentationOwner
  let key: DemoChatKey
  let viewModel: ChatSessionViewModel
  let commands: ChatPresentationCommandChannel
  var isReadyForCommands: Bool { commands.isReadyForCommands }
  var viewStatus: ChatPresentationViewStatus? { commands.viewStatus }

  init(owner: ChatPresentationOwner, key: DemoChatKey, viewModel: ChatSessionViewModel) {
    self.owner = owner
    self.key = key
    self.viewModel = viewModel
    commands = ChatPresentationCommandChannel(owner: owner)
  }
  func begin() -> Bool {
    guard owner.loginGeneration == key.login.generation,
          DemoChatKey.presentationKey(context: viewModel.context, kind: key.kind, login: key.login) == key else { return false }
    return viewModel.beginPresentationOwnership(owner)
  }
  func invalidateCommands() { commands.invalidate() }
  func end() -> Bool { viewModel.endPresentationOwnership(owner) }
  func offer(id: UUID, command: ChatPresentationCommand,
             completion: @escaping (ChatPresentationCommandResult) -> Void) {
    commands.offer(.init(id: id, owner: owner, command: command), completion: completion)
  }
}

typealias DemoPresentationEndpointFactory = @MainActor
  (DemoAdaptiveChatPayload, DemoChatKey, ChatPresentationOwner) throws -> any DemoPresentationEndpoint

struct DemoPresentationSelectionAccess {
  let get: @MainActor () -> Int
  let set: @MainActor (Int) -> Void
}

struct DemoMountedPresentation {
  let owner: ChatPresentationOwner
  let transitionID: UUID
  let endpoint: any DemoPresentationEndpoint
}

enum DemoAdapterRetirementStatus { case active, retiring, completed, blocked }

/// No Root installation occurs here. A dedicated host injects its factory and
/// the one authoritative selected-section projection, then reports real readiness.
@MainActor
final class DemoAdaptivePresentationAdapter: @MainActor ObservableObject {
  let objectWillChange = ObservableObjectPublisher()
  private(set) var state: DemoPresentationState
  private var sourceRegistry = DemoPresentationSourceRegistry()
  private let router: NEChatSwiftUIRouter
  private let ingressSlot: DemoAdaptiveIngressSlot
  private let selection: DemoPresentationSelectionAccess
  private let factory: DemoPresentationEndpointFactory
  private let makeID: () -> UUID
  private let diagnostic: (String) -> Void
  private let observeEffect: (DemoPresentationEffect) -> Void
  private let onSourceDetached: (DemoSourceReceipt) -> Void
  private let onReceiptEvent: (DemoSourceReceiptEvent) -> Void
  private var lease: UUID?
  private var hasStarted = false
  private var active = false
  private var retired = false
  private enum UtilityRequest {
    case conversationSearch
    case conversationAction(ConversationAction)
    case aiRobot(AIRobotRouteState)
    case botSubSessionList(ChatSessionContext)
    case contact(ContactRouteRequest)
    case mine(DemoMineDestination)
  }
  private enum Payload {
    case chat(DemoAdaptiveChatPayload)
    case aiRobot(AIRobotRouteState)
    case botSubSessionList(ChatSessionContext)
  }
  private enum Event {
    case value(DemoPresentationEvent)
    case source(UUID, requestID: String?, directID: UUID?, observed: Bool)
    case returnFromOwner(ChatPresentationOwner, transitionID: UUID)
    case openUtility(DemoSourceCaptureToken, request: UtilityRequest, flowID: UUID, pageID: UUID, transitionID: UUID)
    case closeUtility(UUID)
  }
  private var events = [Event]()
  private var submissionDepth = 0
  private var isPumping = false
  private var payloads = [UUID: Payload]()
  private var endpoints = [UUID: any DemoPresentationEndpoint]()
  private var mounted: DemoMountedPresentation?

  var mountedPresentation: DemoMountedPresentation? { mounted }
  var payloadCount: Int { payloads.count }
  var capturedSourceCount: Int { sourceRegistry.count }
  var sourceReservationCount: Int { sourceRegistry.reservationCount }
  var retirementStatus: DemoAdapterRetirementStatus {
    if retired { return .completed }
    if case .blocked = state.phase { return .blocked }
    return state.login == nil ? .retiring : .active
  }

  init(login: DemoLoginScope, router: NEChatSwiftUIRouter,
       ingressSlot: DemoAdaptiveIngressSlot,
       selection: DemoPresentationSelectionAccess,
       factory: @escaping DemoPresentationEndpointFactory,
       makeID: @escaping () -> UUID = UUID.init,
       onDiagnostic: @escaping (String) -> Void = { _ in },
       observeEffect: @escaping (DemoPresentationEffect) -> Void = { _ in },
       onSourceDetached: @escaping (DemoSourceReceipt) -> Void = { _ in },
       onReceiptEvent: @escaping (DemoSourceReceiptEvent) -> Void = { _ in }) {
    state = DemoPresentationState(login: login)
    self.router = router
    self.ingressSlot = ingressSlot
    self.selection = selection
    self.factory = factory
    self.makeID = makeID
    diagnostic = onDiagnostic
    self.observeEffect = observeEffect
    self.onSourceDetached = onSourceDetached
    self.onReceiptEvent = onReceiptEvent
  }

  @discardableResult
  func start() -> Bool {
    guard !hasStarted, ingressSlot.router === router, let login = state.login else { return false }
    guard let token = ingressSlot.bind(loginGeneration: login.generation, receive: { [weak self] emission in
      self?.receive(emission)
    }) else { return false }
    lease = token
    hasStarted = true
    active = true
    return true
  }

  /// Starts retirement. The slot remains leased until the old end succeeds.
  func stop() { endLogin() }

  /// New occurrence registration is deliberately not reentrant. A nil result
  /// creates no pending registration; the next real page boundary must retry.
  func registerSource(id: UUID, sectionID: Int, page: DemoPageOccurrence,
                      detailOwner: ChatPresentationOwner? = nil,
                      activity: DemoSourceActivity = .interactive,
                      returnOrigin: DemoReturnOrigin) -> DemoSourceLeaseID? {
    guard active, !isPumping, submissionDepth == 0, state.login != nil,
          sectionID == selection.get(), returnOrigin.sectionID == sectionID else { return nil }
    if let detailOwner {
      guard case let .ready(detail) = state.phase, detail.owner == detailOwner else { return nil }
    }
    let registration = DemoRegisteredPresentationHost(sectionID: sectionID, page: page)
    guard state.hosts[id] == nil || state.hosts[id] == registration else { return nil }
    dispatch(.registerHost(id, registration))
    return sourceRegistry.register(handle: .init(hostID: id, page: page, detailOwner: detailOwner),
      sectionID: sectionID, returnOrigin: returnOrigin, activity: activity, state: state,
      currentSection: selection.get(), id: .init(rawValue: makeID()))
  }

  func setSourceActivity(_ id: DemoSourceLeaseID, _ activity: DemoSourceActivity) {
    guard let source = sourceRegistry.source(id), sourceRegistry.isCurrent(id) else { return }
    switch activity {
    case .interactive:
      guard active else { return }
      sourceRegistry.show(id, state: state, currentSection: selection.get())
    case .hidden:
      sourceRegistry.revoke(id, removed: false)
      dispatch(.sourceHidden(id, hostID: source.handle.hostID, transitionID: makeID()))
    case .removed: removeSource(id)
    }
  }

  func removeSource(_ id: DemoSourceLeaseID) {
    guard let source = sourceRegistry.source(id) else { return }
    let current = sourceRegistry.isCurrent(id)
    sourceRegistry.revoke(id, removed: true)
    guard current else { return } // An old epoch cannot unregister a new lease.
    dispatch(.removeSource(id, hostID: source.handle.hostID, transitionID: makeID()))
  }

  func captureSource(_ id: DemoSourceLeaseID) -> DemoSourceCaptureToken? {
    guard active else { return nil }
    return sourceRegistry.capture(id, state: state, currentSection: selection.get(), captureID: makeID())
  }

  @discardableResult
  func releaseCapturedSource(_ token: DemoSourceCaptureToken) -> Bool { sourceRegistry.release(token) }

  func isCurrentCapture(_ token: DemoSourceCaptureToken) -> Bool {
    active && sourceRegistry.resolve(token, state: state, currentSection: selection.get()) != nil
  }

  func detailPageSourceAppeared(hostID: UUID, page: DemoPageOccurrence, owner: ChatPresentationOwner) {
    guard case let .ready(detail) = state.phase, detail.owner == owner else { return }
    if let id = sourceRegistry.sourceID(hostID: hostID),
       let source = sourceRegistry.source(id), source.handle.page == page,
       source.handle.detailOwner == owner {
      setSourceActivity(id, .interactive)
      return
    }
    _ = registerSource(id: hostID, sectionID: selection.get(), page: page,
                       detailOwner: owner, returnOrigin: detail.returnOrigin)
  }

  func captureDetailPageSource(hostID: UUID, owner: ChatPresentationOwner) -> NEAdaptivePresentationSource? {
    guard case let .ready(detail) = state.phase, detail.owner == owner,
          let id = sourceRegistry.sourceID(hostID: hostID),
          sourceRegistry.source(id)?.handle.detailOwner == owner,
          let token = captureSource(id) else { return nil }
    return .init(id: token.id, isCurrent: { [weak self] in self?.isCurrentCapture(token) == true },
                 finish: { [weak self] in _ = self?.releaseCapturedSource(token) })
  }

  func openCreatedDiscussion(_ context: ChatSessionContext, from token: DemoSourceCaptureToken) -> Bool {
    guard case let .reserved(receipt) = submit(.teamChat(context), from: token,
      delivery: .direct, disposition: .detachAfterAdmission,
      returnPolicy: .createdDiscussionMessagesRoot) else { return false }
    return receiptWasAccepted(receipt)
  }

  func pageSourceAppeared(hostID: UUID, flow: DemoUtilityFlow, returnOrigin: DemoReturnOrigin) {
    guard state.utilityFlow == flow, state.login == flow.login else { return }
    _ = registerSource(id: hostID, sectionID: flow.sectionID, page: flow.page, returnOrigin: returnOrigin)
  }

  func pageSourceHidden(hostID: UUID) {
    guard let id = sourceRegistry.sourceID(hostID: hostID),
          sourceRegistry.source(id)?.phase != .removed else { return }
    setSourceActivity(id, .hidden)
  }

  func capturePageSource(hostID: UUID, flow: DemoUtilityFlow) -> NEAdaptivePresentationSource? {
    guard state.utilityFlow == flow, let id = sourceRegistry.sourceID(hostID: hostID),
          let token = captureSource(id) else { return nil }
    return .init(id: token.id, isCurrent: { [weak self] in
      self?.state.utilityFlow == flow && self?.isCurrentCapture(token) == true
    }, finish: { [weak self] in _ = self?.releaseCapturedSource(token) })
  }

  /// New synchronous UI consumers cannot enqueue a request which opens after
  /// returning false. The general submit API retains its existing event pump.
  func resolveSynchronousOwnedSource(sourceID: UUID) -> DemoSourceCaptureToken? {
    guard active, !isPumping, submissionDepth == 0,
          let token = sourceRegistry.capturedToken(id: sourceID),
          sourceRegistry.resolve(token, state: state, currentSection: selection.get()) != nil else { return nil }
    return token
  }

  func receiptWasAccepted(_ receipt: DemoSourceReceipt) -> Bool {
    guard let snapshot = receiptSnapshot(receipt) else { return false }
    switch snapshot.state {
    case .admitted, .terminal(.handled): return true
    default: return false
    }
  }

  func openConversationAction(_ action: ConversationAction, from token: DemoSourceCaptureToken) {
    _ = enqueueUtility(.conversationAction(action), from: token)
  }

  @discardableResult
  func openContactDestination(_ request: ContactRouteRequest, from token: DemoSourceCaptureToken) -> DemoSourceReceipt? {
    let route: NEChatSwiftUIRoute
    switch request.kind {
    case let .chat(accountID, title):
      guard let conversationID = V2NIMConversationIdUtil.p2pConversationId(accountID) else {
        _ = sourceRegistry.release(token); return nil
      }
      route = .p2pChat(.init(kind: .p2p, conversationId: conversationID,
        title: title, sessionId: accountID, sessionName: title))
    case let .teamChat(teamID, title):
      guard let conversationID = V2NIMConversationIdUtil.teamConversationId(teamID) else {
        _ = sourceRegistry.release(token); return nil
      }
      route = .teamChat(.init(kind: .team, conversationId: conversationID,
        title: title, sessionId: teamID, sessionName: title))
    case .aiRobotList:
      _ = enqueueUtility(.aiRobot(.init(kind: .list, sourceURL: ContactAIRobotListRouter)), from: token)
      return nil
    default:
      _ = enqueueUtility(.contact(request), from: token)
      return nil
    }
    if case let .reserved(receipt) = submit(route, from: token, delivery: .direct,
                                           disposition: .detachAfterAdmission) { return receipt }
    return nil
  }

  func openMineDestination(_ destination: DemoMineDestination, from token: DemoSourceCaptureToken) {
    _ = enqueueUtility(.mine(destination), from: token)
  }

  /// Accepted shell events are pure UI projections, including the first callback
  /// which can precede start(). Login/revision validation belongs to the reducer.
  func acceptedShellLayout(_ value: DemoAcceptedShellLayout) {
    dispatch(.acceptedShellLayout(value))
  }

  func openMyRobotsBotList(_ context: ChatSessionContext, from token: DemoSourceCaptureToken,
                          expected: DemoUtilityFlow, admission: DemoMyRobotsRouteAdmission) -> DemoUtilityFlow? {
    guard active, !isPumping, submissionDepth == 0, mounted == nil,
          case .empty = state.phase, state.utilityFlow == expected,
          expected.usesMyRobotsNavigation, expected.sectionID == 1,
          let initial = aiRobotState(for: expected), initial.kind == .list,
          initial.sourceURL == ContactAIRobotListRouter,
          admission.rootID != admission.detailID, !admission.botAccountID.isEmpty,
          context.kind == .botSubSession, context.sessionId == admission.botAccountID,
          let source = sourceRegistry.resolve(token, state: state, currentSection: selection.get()),
          source.origin.page == expected.page, source.origin.detailOwner == nil,
          let login = state.login else { return nil }
    let payloadID = makeID()
    payloads[payloadID] = .botSubSessionList(context)
    let target = DemoUtilityFlow(id: makeID(), login: login, sectionID: 0,
      sectionEpoch: state.sectionEpoch &+ 1, page: .init(id: makeID(), routeID: "botSubSessionList"),
      kind: .botSubSessionList, payloadID: payloadID)
    _ = sourceRegistry.release(token)
    dispatch(.promoteMyRobots(expected: expected, target: target, source: source.origin))
    return state.utilityFlow == target ? target : nil
  }

  func discardMyRobotsReturn(target: DemoUtilityFlow, origin: DemoUtilityFlow) {
    dispatch(.discardMyRobotsReturn(target: target, origin: origin))
  }

  func closeUtility(expected: DemoUtilityFlow) {
    guard state.utilityFlow == expected else { return }
    if state.myRobotsCompactReturn?.targetFlowID == expected.id {
      dispatch(.returnFromMyRobotsBotList(expected: expected, flowID: makeID(), pageID: makeID()))
    } else { closeUtility(flowID: expected.id) }
  }

  func openOwnedUtility(_ route: NEChatSwiftUIRoute, from token: DemoSourceCaptureToken) -> Bool {
    switch route {
    case let .aiRobot(value):
      guard let flow = enqueueUtility(.aiRobot(value), from: token),
            let id = flow.payloadID, case let .aiRobot(actual)? = payloads[id] else { return false }
      return actual == value
    case let .botSubSessionList(value):
      guard let flow = enqueueUtility(.botSubSessionList(value), from: token),
            let id = flow.payloadID, case let .botSubSessionList(actual)? = payloads[id] else { return false }
      return actual == value
    default: return false
    }
  }

  private func enqueueUtility(_ request: UtilityRequest, from token: DemoSourceCaptureToken) -> DemoUtilityFlow? {
    let flowID = makeID()
    events.append(.openUtility(token, request: request, flowID: flowID,
                               pageID: makeID(), transitionID: makeID()))
    drain()
    guard let flow = state.utilityFlow, flow.id == flowID else { return nil }
    return flow
  }

  func openConversationSearch(from token: DemoSourceCaptureToken) {
    events.append(.openUtility(token, request: .conversationSearch,
                               flowID: makeID(), pageID: makeID(), transitionID: makeID()))
    drain()
  }

  func closeConversationSearch(flowID: UUID) {
    guard state.utilityFlow?.kind == .conversationSearch else { return }
    closeUtility(flowID: flowID)
  }

  func closeUtility(flowID: UUID) {
    events.append(.closeUtility(flowID))
    drain()
  }

  func aiRobotState(for flow: DemoUtilityFlow) -> AIRobotRouteState? {
    let retained = state.myRobotsCompactReturn
    let isRetained = retained?.origin == flow && retained?.targetFlowID == state.utilityFlow?.id
    guard (state.utilityFlow == flow || isRetained), state.login == flow.login, flow.kind == .aiRobot,
          let id = flow.payloadID, case let .aiRobot(value)? = payloads[id] else { return nil }
    return value
  }

  func botSubSessionContext(for flow: DemoUtilityFlow) -> ChatSessionContext? {
    guard state.utilityFlow == flow, flow.kind == .botSubSessionList,
          let id = flow.payloadID, case let .botSubSessionList(value)? = payloads[id] else { return nil }
    return value
  }

  func receiptSnapshot(_ receipt: DemoSourceReceipt) -> DemoSourceReceiptSnapshot? {
    if let value = state.sourceReceipts[receipt.id] { return value.receipt == receipt ? value : nil }
    return sourceRegistry.snapshot(receipt)
  }

  func forgetTerminalReceipt(_ receipt: DemoSourceReceipt) { dispatch(.forgetTerminalReceipt(receipt)) }

  /// Internal direct delivery intentionally has no legacy router callback side
  /// effects. Request delivery retains the real router pending/completion owner.
  func submit(_ route: NEChatSwiftUIRoute, from token: DemoSourceCaptureToken,
              delivery: DemoSourceDelivery, disposition: DemoSourceDisposition = .remain) -> DemoSourceSubmission {
    submit(route, from: token, delivery: delivery, disposition: disposition, returnPolicy: .source)
  }

  private func submit(_ route: NEChatSwiftUIRoute, from token: DemoSourceCaptureToken,
                      delivery: DemoSourceDelivery, disposition: DemoSourceDisposition,
                      returnPolicy: DemoChatReturnPolicy) -> DemoSourceSubmission {
    guard active else { _ = sourceRegistry.release(token); return .rejected(.inactive) }
    guard let captured = sourceRegistry.resolve(token, state: state, currentSection: selection.get()),
          let login = state.login else { return .rejected(.invalidCapture) }
    guard captured.returnOrigin.retainedPrefix.isEmpty ||
            state.matchesUtilityOrigin(captured.returnOrigin, source: captured.origin) ||
            state.matchesAcceptedDetailOrigin(captured.returnOrigin, source: captured.origin) else {
      _ = sourceRegistry.release(token)
      return .rejected(.unsupportedRoute)
    }
    guard let decoded = decode(route, login: login) else {
      _ = sourceRegistry.release(token); return .rejected(.unsupportedRoute)
    }
    guard decoded.payload.context.anchorMessage != nil || decoded.payload.context.pendingMessages.isEmpty else {
      _ = sourceRegistry.release(token); return .rejected(.pendingUnavailable)
    }
    if returnPolicy == .createdDiscussionMessagesRoot {
      guard state.matchesAcceptedDetailOrigin(captured.returnOrigin, source: captured.origin),
            decoded.key.kind == .team, decoded.payload.selection == nil,
            disposition == .detachAfterAdmission else {
        _ = sourceRegistry.release(token); return .rejected(.unsupportedRoute)
      }
    }
    let receipt = DemoSourceReceipt(id: makeID(), intentID: makeID(), leaseID: token.leaseID,
      hostID: token.hostID, loginGeneration: token.loginGeneration)
    let payloadID = makeID()
    let command: DemoChatOpenCommand = decoded.payload.selection != nil ? .anchor(selectionID: payloadID) : .ordinary
    let intent = DemoOpenChatIntent(intentID: receipt.intentID, requestID: nil,
      sourceReceipt: receipt, sourceDisposition: disposition, source: captured.origin, key: decoded.key,
      returnOrigin: returnPolicy == .createdDiscussionMessagesRoot
        ? .init(sectionID: 0, retainedPrefix: []) : captured.returnOrigin,
      payloadID: payloadID, command: command, returnPolicy: returnPolicy)
    let ids = DemoPresentationIDs(occurrenceID: makeID(), transitionID: makeID(), commandID: makeID())
    let expectsRequest: Bool
    if case .request = delivery { expectsRequest = true } else { expectsRequest = false }
    guard sourceRegistry.reserve(captured, intent: intent, ids: ids, expectsRequest: expectsRequest) else {
      return .rejected(.invalidCapture)
    }
    payloads[payloadID] = .chat(decoded.payload)
    // Exact fence before calling any external router callbacks. No reserved
    // observer is exposed, and binding below never recreates revoked origins.
    guard let reservation = sourceRegistry.reservation(receipt: receipt),
          active, sourceRegistry.admits(reservation, state: state, currentSection: selection.get()) else {
      dispatch(.rejectSourceSubmission(intent, requestAlreadySettled: false))
      return .reserved(receipt)
    }
    switch delivery {
    case .direct:
      receive(.direct(id: receipt.intentID, route: route, presentationOriginID: token.id))
    case let .request(sourceURL, completion):
      submissionDepth += 1
      let request = router.enqueue(route, sourceURL: sourceURL, presentationOriginID: token.id, completion: completion)
      sourceRegistry.bindRequest(request.id, receipt: receipt)
      // An overwritten observer cannot silently strand our own request. This
      // synthetic metadata rejects it; it never pretends an emission arrived.
      if !events.contains(where: { event in
        if case let .source(origin, requestID, _, _) = event { return origin == token.id && requestID == request.id }
        return false
      }) { events.append(.source(token.id, requestID: request.id, directID: nil, observed: false)) }
      submissionDepth -= 1
      drain()
    }
    return .reserved(receipt)
  }

  private func receive(_ emission: NEChatSwiftUIRouteEmission) {
    switch emission {
    case let .direct(id, _, origin):
      guard let origin, let reservation = sourceRegistry.reservation(originID: origin),
            !reservation.expectsRequest, reservation.intent.intentID == id else {
        diagnostic("unbound-presentation-origin"); return
      }
      sourceRegistry.queued(reservation.intent.sourceReceipt)
      events.append(.source(origin, requestID: nil, directID: id, observed: true))
    case let .request(request):
      guard let origin = request.presentationOriginID,
            let reservation = sourceRegistry.reservation(originID: origin), reservation.expectsRequest else {
        if router.pendingRequests.contains(where: { $0.id == request.id }) {
          rejectUnsubmitted(request.id, reason: "unbound-presentation-origin")
        }
        return
      }
      sourceRegistry.queued(reservation.intent.sourceReceipt)
      events.append(.source(origin, requestID: request.id, directID: nil, observed: true))
    @unknown default: diagnostic("unsupported-presentation-emission")
    }
    drain()
  }

  func mounted(owner: ChatPresentationOwner, transitionID: UUID) {
    guard let current = mounted, current.owner == owner, current.transitionID == transitionID,
          current.endpoint.isReadyForCommands else { return }
    dispatch(.detailDidMount(owner, transitionID: transitionID, supportsPending: false))
    refreshViewStatus(owner: owner)
  }

  func refreshViewStatus(owner: ChatPresentationOwner) {
    refreshReadyViewStatus(owner: owner)
  }

  func returnFromChat(owner: ChatPresentationOwner) {
    guard active, case let .ready(detail) = state.phase, detail.owner == owner,
          let endpoint = endpoints[owner.occurrenceID], endpoint.owner == owner,
          endpoint.key == detail.key, endpoint.isReadyForCommands else { return }
    events.append(.returnFromOwner(owner, transitionID: makeID()))
    drain()
  }

  /// Reduce immediately so admission cannot use a delayed onChange projection.
  private func refreshReadyViewStatus(owner: ChatPresentationOwner) {
    guard case let .ready(detail) = state.phase, detail.owner == owner,
          let endpoint = endpoints[owner.occurrenceID], endpoint.owner == owner,
          endpoint.key == detail.key else { return }
    let status = endpoint.viewStatus
    let isAtRoot = status?.owner == owner && status?.isAtRoot == true
    let effects = state.reduce(.detailRootChanged(owner, isAtRoot: isAtRoot), currentSection: selection.get())
    for effect in effects {
      observeEffect(effect)
      execute(effect)
    }
  }

  func rootChanged(owner: ChatPresentationOwner, isAtRoot: Bool) {
    dispatch(.detailRootChanged(owner, isAtRoot: isAtRoot))
  }

  func selectSection(_ sectionID: Int) {
    sourceRegistry.revokeAll()
    dispatch(.selectSection(sectionID, transitionID: makeID()))
  }

  func endLogin() {
    guard hasStarted, !retired else { return }
    active = false
    sourceRegistry.revokeAll()
    if let lease { ingressSlot.suspend(token: lease) }
    dispatch(.logout(transitionID: makeID()))
  }

  private func dispatch(_ event: DemoPresentationEvent) {
    events.append(.value(event)); drain()
  }

  private func drain() {
    guard !isPumping, submissionDepth == 0 else { return }
    isPumping = true
    defer { isPumping = false }
    while !events.isEmpty {
      let event = events.removeFirst()
      let value: DemoPresentationEvent
      switch event {
      case let .value(next): value = next
      case let .openUtility(token, request, flowID, pageID, transitionID):
        guard active, let login = state.login,
              let source = sourceRegistry.resolve(token, state: state, currentSection: selection.get()) else {
          _ = sourceRegistry.release(token)
          continue
        }
        let kind: DemoUtilityKind
        let payloadID: UUID?
        let routeID: String
        switch request {
        case .conversationSearch:
          kind = .conversationSearch; payloadID = nil; routeID = "conversationSearch"
        case let .conversationAction(action):
          kind = .conversationAction(action); payloadID = nil
          routeID = "conversationAction.\(action.rawValue)"
        case let .aiRobot(value):
          kind = .aiRobot; routeID = "aiRobot"
          let id = makeID(); payloadID = id; payloads[id] = .aiRobot(value)
        case let .botSubSessionList(value):
          kind = .botSubSessionList; routeID = "botSubSessionList"
          let id = makeID(); payloadID = id; payloads[id] = .botSubSessionList(value)
        case let .contact(request):
          kind = .contact(request); payloadID = nil; routeID = "contact"
        case let .mine(destination):
          kind = .mine(destination); payloadID = nil; routeID = "mine"
        }
        let flow = DemoUtilityFlow(id: flowID, login: login,
          sectionID: source.origin.sectionID, sectionEpoch: source.origin.sectionEpoch,
          page: .init(id: pageID, routeID: routeID), kind: kind, payloadID: payloadID,
          usesMyRobotsNavigation: {
            guard source.origin.sectionID == 1, case let .aiRobot(value) = request else { return false }
            return value.kind == .list && value.sourceURL == ContactAIRobotListRouter
          }())
        _ = sourceRegistry.release(token)
        value = .openUtility(flow, source: source.origin, transitionID: transitionID)
      case let .closeUtility(id):
        guard active, let flow = state.utilityFlow, flow.id == id,
              flow.login == state.login, flow.sectionID == selection.get(), case .empty = state.phase else { continue }
        value = .closeUtility(id)
      case let .returnFromOwner(owner, transitionID):
        guard active, case let .ready(detail) = state.phase, detail.owner == owner,
              let endpoint = endpoints[owner.occurrenceID], endpoint.owner == owner,
              endpoint.key == detail.key, endpoint.isReadyForCommands else { continue }
        value = .returnFromChat(transitionID: transitionID)
      case let .source(origin, requestID, directID, observed):
        guard let reservation = sourceRegistry.reservation(originID: origin) else { continue }
        let intent = reservation.intent
        guard (reservation.expectsRequest && intent.requestID == requestID && requestID != nil) ||
              (!reservation.expectsRequest && directID == intent.intentID && requestID == nil) else {
          if let requestID, router.pendingRequests.contains(where: { $0.id == requestID }) {
            rejectUnsubmitted(requestID, reason: "mismatched-presentation-request")
          }
          continue
        }
        let settled = requestID.map { id in !router.pendingRequests.contains { $0.id == id } } ?? false
        if !observed || !active || settled || !sourceRegistry.admits(reservation, state: state, currentSection: selection.get()) {
          value = .rejectSourceSubmission(intent, requestAlreadySettled: settled)
        } else {
          if case let .ready(detail) = state.phase { refreshReadyViewStatus(owner: detail.owner) }
          value = .receive(intent, reservation.ids)
        }
      }
      let effects = state.reduce(value, currentSection: selection.get())
      for effect in effects {
        observeEffect(effect)
        execute(effect)
      }
    }
  }

  private func execute(_ effect: DemoPresentationEffect) {
    switch effect {
    case .utilityFlowChanged:
      objectWillChange.send()
    case .retireCurrentEpochSources:
      sourceRegistry.revokeAll()
    case let .retireEpochSources(receipt):
      let preserved: DemoSourceReceipt?
      if case let .preparing(mounting) = state.phase,
         mounting.intent.sourceReceipt == receipt,
         mounting.intent.key.login == state.login,
         state.sourceReceipts[receipt.id]?.state == .admitted,
         mounting.intent.returnPolicy == .createdDiscussionMessagesRoot
           || mounting.intent.source.sectionID != 0 {
        preserved = receipt
      } else { preserved = nil }
      sourceRegistry.revokeForCreatedDiscussionTransfer(preserving: preserved)
    case let .retireUtilitySources(page, receipt):
      for id in sourceRegistry.sourceIDs(page: page) {
        if let receipt, id == receipt.leaseID, active,
           state.login?.generation == receipt.loginGeneration,
           state.sourceReceipts[receipt.id]?.receipt == receipt,
           state.sourceReceipts[receipt.id]?.state == .admitted,
           sourceRegistry.isDetachedContinuation(receipt, page: page) { continue }
        removeSource(id)
      }
    case let .sourceDidDetach(receipt):
      sourceRegistry.admitted(receipt, detached: true)
      onSourceDetached(receipt)
    case let .receiptDidAdmit(receipt):
      sourceRegistry.admitted(receipt, detached: false)
      onReceiptEvent(.admitted(receipt))
    case let .intentTerminated(receipt, result):
      sourceRegistry.terminated(receipt, state: state, currentSection: selection.get())
      onReceiptEvent(.terminal(receipt, result))
    case let .prepareOwner(mounting):
      guard case let .preparing(current) = state.phase,
            current == mounting, case let .chat(payload)? = payloads[mounting.intent.payloadID] else { return }
      guard active, sourceRegistry.allowsPresentation(mounting.intent.sourceReceipt) else {
        dispatch(.preparationFinished(mounting.detail.owner, transitionID: mounting.transitionID, accepted: false))
        return
      }
      do {
        let endpoint = try factory(payload, mounting.detail.key, mounting.detail.owner)
        guard endpoint.owner == mounting.detail.owner, endpoint.key == mounting.detail.key else {
          dispatch(.preparationFinished(mounting.detail.owner, transitionID: mounting.transitionID, accepted: false))
          return
        }
        endpoints[endpoint.owner.occurrenceID] = endpoint
        let accepted = endpoint.begin()
        dispatch(.preparationFinished(endpoint.owner, transitionID: mounting.transitionID, accepted: accepted))
      } catch {
        diagnostic("presentation-factory-failed")
        dispatch(.preparationFinished(mounting.detail.owner, transitionID: mounting.transitionID, accepted: false))
      }
    case let .mountOwner(owner, transitionID):
      guard case let .mounting(current) = state.phase,
            current.detail.owner == owner, current.transitionID == transitionID,
            let endpoint = endpoints[owner.occurrenceID] else { return }
      guard active, sourceRegistry.allowsPresentation(current.intent.sourceReceipt) else {
        dispatch(.sourceHidden(current.intent.sourceReceipt.leaseID,
          hostID: current.intent.source.hostID, transitionID: makeID()))
        return
      }
      mounted = .init(owner: owner, transitionID: transitionID, endpoint: endpoint)
      objectWillChange.send()
    case let .revokeOwner(owner):
      _ = sourceRegistry.revoke(owner: owner)
      endpoints[owner.occurrenceID]?.invalidateCommands()
    case let .retireDetailOwner(owner, transitionID, receipt):
      let preserved: DemoSourceReceipt?
      if active, let login = state.login,
         case let .ending(ticket) = state.phase,
         ticket.id == transitionID, ticket.oldDetail.owner == owner,
         ticket.waitingForPreparation == nil,
         case let .open(intent, _) = ticket.next,
         intent.sourceReceipt == receipt, intent.intentID == receipt.intentID,
         intent.sourceDisposition == .detachAfterAdmission, intent.source.detailOwner == owner,
         intent.key.login == login, owner.loginGeneration == login.generation,
         intent.source.loginGeneration == login.generation, receipt.loginGeneration == login.generation,
         intent.source.sectionID == selection.get(), intent.source.sectionEpoch == state.sectionEpoch,
         intent.source.hostID == receipt.hostID,
         let snapshot = state.sourceReceipts[receipt.id], snapshot.receipt == receipt,
         snapshot.state == .admitted {
        preserved = receipt
      } else { preserved = nil }
      _ = sourceRegistry.revoke(owner: owner, preservingDetachedReceipt: preserved)
      endpoints[owner.occurrenceID]?.invalidateCommands()
    case let .endOwner(owner, transitionID):
      guard case let .ending(ticket) = state.phase,
            ticket.id == transitionID, ticket.oldDetail.owner == owner else { return }
      let accepted = endpoints[owner.occurrenceID]?.end() ?? false
      dispatch(.endAcknowledged(owner, transitionID: transitionID, accepted: accepted))
    case let .removeOwner(owner), let .discardPreparedOwner(owner):
      endpoints[owner.occurrenceID] = nil
      if mounted?.owner == owner {
        mounted = nil
        objectWillChange.send()
      }
    case let .deliverCommand(pending):
      guard state.commands.contains(pending), let endpoint = endpoints[pending.owner.occurrenceID],
            endpoint.owner == pending.owner, case let .chat(payload)? = payloads[pending.intent.payloadID] else { return }
      guard active, sourceRegistry.allowsPresentation(pending.intent.sourceReceipt) else {
        dispatch(.commandDidReject(pending.id, pending.owner, reason: "source-not-presented"))
        return
      }
      let command: ChatPresentationCommand
      switch pending.intent.command {
      case .ordinary: command = .returnToRoot
      case .anchor:
        guard let selection = payload.selection else {
          dispatch(.commandDidReject(pending.id, pending.owner, reason: "missing-anchor-selection"))
          return
        }
        command = .focus(selection)
      case .pending: command = .latestFromHistory(transferredPending: payload.context.pendingMessages)
      case .recover(.latest): command = .latestFromHistory(transferredPending: payload.context.pendingMessages)
      case .recover(.savedReadingPosition): command = .restoreReadingPosition
      }
      endpoint.offer(id: pending.id, command: command) { [weak self] result in
        guard let self else { return }
        switch result {
        case .accepted:
          self.refreshReadyViewStatus(owner: pending.owner)
          self.dispatch(.commandDidAccept(pending.id, pending.owner))
        case let .rejected(reason):
          self.dispatch(.commandDidReject(pending.id, pending.owner, reason: "chat-command-\(reason)"))
        @unknown default:
          self.dispatch(.commandDidReject(pending.id, pending.owner, reason: "unknown-chat-command-result"))
        }
      }
    case let .completeRequest(id, result):
      let routeResult: NEChatSwiftUIRouteResult
      switch result {
      case .handled: routeResult = .handled
      case .cancelled: routeResult = .cancelled
      case let .failed(reason): routeResult = .failed(reason)
      }
      if router.pendingRequests.contains(where: { $0.id == id }) { router.complete(id, result: routeResult) }
    case let .releasePayload(id): payloads[id] = nil
    case let .commitSelectedSection(id): selection.set(id)
    case .revokeLogin:
      active = false
      if let lease { ingressSlot.suspend(token: lease) }
      sourceRegistry.revokeAll()
    case .finishLogout:
      retired = true
      if let lease { ingressSlot.releaseAfterRetirement(token: lease) }
      lease = nil
      objectWillChange.send()
    case let .restoreReturnOrigin(origin):
      if origin.retainedPrefix.isEmpty || state.matchesUtilityOrigin(origin) {
        objectWillChange.send()
      } else {
        diagnostic("search-return-origin-unavailable")
      }
    case .closeOverlays:
      diagnostic("presentation-host-hook-not-installed")
    case .rejectHostRegistration:
      diagnostic("presentation-host-registration-rejected")
    }
  }

  private func rejectUnsubmitted(_ requestID: String?, reason: String) {
    if let requestID { router.complete(requestID, result: .failed(reason)) }
    else { diagnostic(reason) }
  }

  private func decode(_ route: NEChatSwiftUIRoute, login: DemoLoginScope)
    -> (key: DemoChatKey, payload: DemoAdaptiveChatPayload)? {
    let context: ChatSessionContext
    let kind: DemoChatPresentationKind
    switch route {
    case let .p2pChat(value): context = value; kind = .p2p
    case let .teamChat(value): context = value; kind = .team
    case let .botSubSessionChat(value):
      context = value; kind = .botSubSessionChat
    default: return nil
    }
    guard let key = DemoChatKey.presentationKey(context: context, kind: kind, login: login) else { return nil }
    let selection: PinMessageSelection?
    if let anchor = context.anchorMessage {
      let row = ChatMessageMapper.row(message: anchor, currentAccountId: login.accountID,
                                      imageThumbSize: ChatSwiftUIConfigCenter.shared.current().imageThumbSize)
      selection = PinMessageSelection(row: row, anchorMessage: anchor, pendingMessages: context.pendingMessages)
    } else { selection = nil }
    return (key, .init(route: route, context: context, selection: selection))
  }
}

extension DemoChatKey {
  static func presentationKey(context: ChatSessionContext, kind: DemoChatPresentationKind,
                              login: DemoLoginScope) -> DemoChatKey? {
    let matchesKind: Bool
    switch kind {
    case .p2p: matchesKind = context.kind == .p2p
    case .team: matchesKind = context.kind == .team
    case .botSubSessionChat: matchesKind = context.kind == .botSubSession || context.kind == .topic
    case .botSubSessionList, .topic, .history: matchesKind = false
    }
    guard matchesKind, !context.conversationId.isEmpty else { return nil }
    return .init(login: login, kind: kind, conversationID: context.conversationId,
                 sessionID: context.sessionId, topicID: context.topic.map { String($0.topicId) })
  }
}
