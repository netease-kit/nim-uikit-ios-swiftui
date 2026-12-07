// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import Foundation
import NEChatUIKitSwiftUI
import NEConversationUIKitSwiftUI
import NEContactUIKitSwiftUI

// Pure presentation values only. Section IDs are opaque AppTab.rawValue
// projections supplied by the future adapter; selectedTab remains authoritative.
struct DemoLoginScope: Equatable {
  let generation: UUID
  let accountID: String
}

enum DemoChatPresentationKind: Equatable { case p2p, team, botSubSessionList, botSubSessionChat, topic, history }

struct DemoChatKey: Equatable {
  let login: DemoLoginScope
  let kind: DemoChatPresentationKind
  let conversationID: String
  let sessionID: String?
  let topicID: String?
}

struct DemoPageOccurrence: Equatable {
  let id: UUID
  let routeID: String
}

struct DemoSourceOrigin: Equatable {
  let loginGeneration: UUID
  let sectionID: Int
  let sectionEpoch: UInt64
  let hostID: UUID
  let page: DemoPageOccurrence
  let detailOwner: ChatPresentationOwner?
}

struct DemoReturnOrigin: Equatable {
  let sectionID: Int
  let retainedPrefix: [DemoPageOccurrence]
}

enum DemoUtilityKind: Equatable {
  case conversationSearch, conversationAction(ConversationAction)
  case aiRobot, botSubSessionList
  case contact(ContactRouteRequest), mine(DemoMineDestination)
}

enum DemoAcceptedShellLayoutKind: Equatable { case compact, paired, legacy }
struct DemoAcceptedShellLayout: Equatable {
  let login: DemoLoginScope
  let revision: UInt64
  let kind: DemoAcceptedShellLayoutKind
}

/// Page occurrences are admission metadata; the original route store owns pages.
struct DemoMyRobotsRouteAdmission: Equatable {
  let rootID: UUID
  let detailID: UUID
  let botAccountID: String
}

struct DemoMyRobotsCompactReturn: Equatable {
  let origin: DemoUtilityFlow
  let targetFlowID: UUID
}

struct DemoUtilityFlow: Equatable {
  let id: UUID
  let login: DemoLoginScope
  let sectionID: Int
  let sectionEpoch: UInt64
  let page: DemoPageOccurrence
  let kind: DemoUtilityKind
  let payloadID: UUID?
  let usesMyRobotsNavigation: Bool

  var hostIdentity: UUID { usesMyRobotsNavigation ? (payloadID ?? id) : id }

  init(id: UUID, login: DemoLoginScope, sectionID: Int, sectionEpoch: UInt64, page: DemoPageOccurrence) {
    self.init(id: id, login: login, sectionID: sectionID, sectionEpoch: sectionEpoch,
              page: page, kind: .conversationSearch, payloadID: nil)
  }

  init(id: UUID, login: DemoLoginScope, sectionID: Int, sectionEpoch: UInt64,
       page: DemoPageOccurrence, kind: DemoUtilityKind, payloadID: UUID?,
       usesMyRobotsNavigation: Bool = false) {
    self.id = id; self.login = login; self.sectionID = sectionID
    self.sectionEpoch = sectionEpoch; self.page = page; self.kind = kind; self.payloadID = payloadID
    self.usesMyRobotsNavigation = usesMyRobotsNavigation
  }

  var returnOrigin: DemoReturnOrigin { .init(sectionID: sectionID, retainedPrefix: [page]) }

  var requiresPayload: Bool {
    switch kind {
    case .aiRobot, .botSubSessionList: return true
    default: return false
    }
  }
}

typealias DemoConversationSearchFlow = DemoUtilityFlow

enum DemoRecoveryKind: Equatable { case latest, savedReadingPosition }
enum DemoChatOpenCommand: Equatable {
  case ordinary
  case anchor(selectionID: UUID)
  case pending(payloadID: UUID)
  case recover(DemoRecoveryKind)
}

enum DemoChatReturnPolicy: Equatable { case source, createdDiscussionMessagesRoot }

struct DemoOpenChatIntent: Equatable {
  let intentID: UUID
  var requestID: String?
  let sourceReceipt: DemoSourceReceipt
  let sourceDisposition: DemoSourceDisposition
  let source: DemoSourceOrigin
  let key: DemoChatKey
  var returnOrigin: DemoReturnOrigin
  let payloadID: UUID
  let command: DemoChatOpenCommand
  var returnPolicy: DemoChatReturnPolicy = .source
}

/// IDs are injected before reducing so tests and event replay are deterministic.
struct DemoPresentationIDs: Equatable {
  let occurrenceID: UUID
  let transitionID: UUID
  let commandID: UUID
}

struct DemoOwnedDetail: Equatable {
  let owner: ChatPresentationOwner
  let key: DemoChatKey
  let returnOrigin: DemoReturnOrigin
  var isAtChatRoot = true
  var supportsPendingCommand = false
}

struct DemoMountingDetail: Equatable {
  let detail: DemoOwnedDetail
  let intent: DemoOpenChatIntent
  let transitionID: UUID
}

enum DemoPresentationNext: Equatable {
  case empty
  case open(DemoOpenChatIntent, DemoPresentationIDs)
  case section(Int)
  case logout
  case returnOrigin(DemoReturnOrigin)
  case utility(DemoUtilityFlow)
}

struct DemoTransitionTicket: Equatable {
  let id: UUID
  let oldDetail: DemoOwnedDetail
  // A cancelled prepare cannot race a new owner. If its begin acknowledgement
  // is pending, wait for that acknowledgement, then end a successfully bound
  // token before preparing the replacement.
  var waitingForPreparation: UUID?
  var next: DemoPresentationNext
}

enum DemoDetailPhase: Equatable {
  case empty
  case preparing(DemoMountingDetail)
  case mounting(DemoMountingDetail)
  case ready(DemoOwnedDetail)
  case ending(DemoTransitionTicket)
  case blocked(DemoTransitionTicket)
}

struct DemoRegisteredPresentationHost: Equatable {
  let sectionID: Int
  let page: DemoPageOccurrence
}

struct DemoPendingPresentationCommand: Equatable {
  let id: UUID
  let owner: ChatPresentationOwner
  let intent: DemoOpenChatIntent
}

enum DemoPresentationResult: Equatable { case handled, cancelled, failed(String) }

enum DemoPresentationEffect: Equatable {
  case utilityFlowChanged
  case retireCurrentEpochSources
  case retireEpochSources(preservingDetachedReceipt: DemoSourceReceipt)
  case retireUtilitySources(DemoPageOccurrence, preservingDetachedReceipt: DemoSourceReceipt? = nil)
  case rejectHostRegistration(UUID)
  case sourceDidDetach(DemoSourceReceipt)
  case receiptDidAdmit(DemoSourceReceipt)
  case intentTerminated(DemoSourceReceipt, DemoPresentationResult)
  // prepareOwner is one synchronous adapter operation: create VM, bind owner,
  // then report preparationFinished. It does not mount or call VM onAppear.
  case prepareOwner(DemoMountingDetail)
  case discardPreparedOwner(ChatPresentationOwner)
  case mountOwner(ChatPresentationOwner, transitionID: UUID)
  case revokeOwner(ChatPresentationOwner)
  case retireDetailOwner(ChatPresentationOwner, transitionID: UUID,
                         preservingDetachedReceipt: DemoSourceReceipt)
  case endOwner(ChatPresentationOwner, transitionID: UUID)
  case removeOwner(ChatPresentationOwner)
  case deliverCommand(DemoPendingPresentationCommand)
  case completeRequest(String, DemoPresentationResult)
  case releasePayload(UUID)
  case closeOverlays
  case commitSelectedSection(Int)
  case restoreReturnOrigin(DemoReturnOrigin)
  case revokeLogin(UUID)
  case finishLogout
}

enum DemoPresentationEvent: Equatable {
  case openUtility(DemoUtilityFlow, source: DemoSourceOrigin, transitionID: UUID)
  case closeUtility(UUID)
  case acceptedShellLayout(DemoAcceptedShellLayout)
  case promoteMyRobots(expected: DemoUtilityFlow, target: DemoUtilityFlow, source: DemoSourceOrigin)
  case returnFromMyRobotsBotList(expected: DemoUtilityFlow, flowID: UUID, pageID: UUID)
  case discardMyRobotsReturn(target: DemoUtilityFlow, origin: DemoUtilityFlow)
  case registerHost(UUID, DemoRegisteredPresentationHost)
  case unregisterHost(UUID, transitionID: UUID)
  case receive(DemoOpenChatIntent, DemoPresentationIDs)
  case rejectSourceSubmission(DemoOpenChatIntent, requestAlreadySettled: Bool)
  case sourceHidden(DemoSourceLeaseID, hostID: UUID, transitionID: UUID)
  case removeSource(DemoSourceLeaseID, hostID: UUID, transitionID: UUID)
  case forgetTerminalReceipt(DemoSourceReceipt)
  case preparationFinished(ChatPresentationOwner, transitionID: UUID, accepted: Bool)
  case detailDidMount(ChatPresentationOwner, transitionID: UUID, supportsPending: Bool)
  case commandDidAccept(UUID, ChatPresentationOwner)
  case commandDidReject(UUID, ChatPresentationOwner, reason: String)
  case detailRootChanged(ChatPresentationOwner, isAtRoot: Bool)
  case endAcknowledged(ChatPresentationOwner, transitionID: UUID, accepted: Bool)
  case selectSection(Int, transitionID: UUID)
  case returnFromChat(transitionID: UUID)
  case logout(transitionID: UUID)
  case layoutChanged
}

/// No effects execute inside this reducer. The future MainActor adapter must
/// commit this value before running returned effects or invoking completions.
/// There are no SDK payloads, VM factories, route callbacks, or active-tab copy.
struct DemoPresentationState: Equatable {
  private(set) var login: DemoLoginScope?
  private(set) var sectionEpoch: UInt64 = 0
  private(set) var phase: DemoDetailPhase = .empty
  private(set) var utilityFlow: DemoUtilityFlow?
  private(set) var acceptedShellLayout: DemoAcceptedShellLayout?
  private(set) var myRobotsCompactReturn: DemoMyRobotsCompactReturn?

  /// One active flow plus its exact dormant UI origin; never a second active flow.
  var utilityHostFlows: [DemoUtilityFlow] {
    var result = myRobotsCompactReturn.map { [$0.origin] } ?? []
    if let utilityFlow { result.append(utilityFlow) }
    return result
  }
  var searchFlow: DemoConversationSearchFlow? {
    utilityFlow?.kind == .conversationSearch ? utilityFlow : nil
  }
  private(set) var hosts: [UUID: DemoRegisteredPresentationHost] = [:]
  private(set) var commands: [DemoPendingPresentationCommand] = []
  private(set) var sourceReceipts = [UUID: DemoSourceReceiptSnapshot]()
  private var detachedSources = [UUID: DemoSourceReceipt]()
  private var externallySettledRequests = Set<String>()
  // IDs only, reset with the login-scoped state. These tombstones prevent a
  // terminal callback/request replay; they are not another router pending queue.
  private(set) var knownIntentIDs = Set<UUID>()
  private(set) var knownRequestIDs = Set<String>()

  init(login: DemoLoginScope) { self.login = login }

  mutating func reduce(_ event: DemoPresentationEvent, currentSection: Int) -> [DemoPresentationEffect] {
    var effects: [DemoPresentationEffect] = []
    switch event {
    case let .openUtility(flow, source, transitionID):
      guard isSourceCurrent(source, currentSection: currentSection), flow.login == login,
            flow.sectionID == currentSection, flow.sectionEpoch == sectionEpoch,
            !flow.requiresPayload || flow.payloadID != nil else {
        releaseUtilityPayload(flow, into: &effects)
        return effects
      }
      if case .blocked = phase {
        releaseUtilityPayload(flow, into: &effects)
        return effects
      }
      if case let .ending(ticket) = phase {
        switch ticket.next {
        case .section, .logout, .returnOrigin, .utility:
          releaseUtilityPayload(flow, into: &effects)
          return effects
        default: break
        }
      }
      cancelUnaccepted(into: &effects)
      startEnding(transitionID, next: .utility(flow), into: &effects)
    case let .acceptedShellLayout(value):
      guard value.login == login,
            acceptedShellLayout.map({ value.revision > $0.revision }) ?? true else { return [] }
      acceptedShellLayout = value
      if value.kind != .compact { discardMyRobotsReturn(into: &effects) }
    case let .promoteMyRobots(expected, target, source):
      guard case .empty = phase, utilityFlow == expected, expected.usesMyRobotsNavigation,
            expected.kind == .aiRobot, expected.sectionID == 1, expected.payloadID != nil,
            expected.login == login, expected.sectionEpoch == sectionEpoch,
            isSourceCurrent(source, currentSection: currentSection), source.page == expected.page,
            source.detailOwner == nil, source.sectionID == expected.sectionID,
            target.login == login, target.kind == .botSubSessionList,
            target.sectionID == 0, target.sectionEpoch == sectionEpoch &+ 1,
            target.payloadID != nil, target.payloadID != expected.payloadID, target.id != expected.id,
            !target.usesMyRobotsNavigation else {
        releaseUtilityPayload(target, into: &effects)
        return effects
      }
      let retainOrigin = acceptedShellLayout?.kind == .compact
      clearUtilityFlow(retainingPayloadID: retainOrigin ? expected.payloadID : nil, into: &effects)
      hosts.removeAll()
      sectionEpoch &+= 1
      utilityFlow = target
      if retainOrigin { myRobotsCompactReturn = .init(origin: expected, targetFlowID: target.id) }
      effects.append(.retireCurrentEpochSources)
      effects.append(.commitSelectedSection(0))
      effects.append(.utilityFlowChanged)
    case let .returnFromMyRobotsBotList(expected, flowID, pageID):
      guard case .empty = phase, utilityFlow == expected,
            expected.login == login, expected.sectionID == currentSection,
            expected.sectionEpoch == sectionEpoch,
            let continuation = myRobotsCompactReturn, continuation.targetFlowID == expected.id,
            acceptedShellLayout?.kind == .compact else { return [] }
      let origin = continuation.origin
      myRobotsCompactReturn = nil // ownership transfers to the fresh active flow
      clearUtilityFlow(into: &effects)
      hosts.removeAll()
      sectionEpoch &+= 1
      utilityFlow = .init(id: flowID, login: origin.login, sectionID: origin.sectionID,
        sectionEpoch: sectionEpoch, page: .init(id: pageID, routeID: origin.page.routeID),
        kind: origin.kind, payloadID: origin.payloadID, usesMyRobotsNavigation: true)
      effects.append(.retireCurrentEpochSources)
      effects.append(.commitSelectedSection(origin.sectionID))
      effects.append(.utilityFlowChanged)
    case let .discardMyRobotsReturn(target, origin):
      guard utilityFlow == target, myRobotsCompactReturn == .init(origin: origin, targetFlowID: target.id) else { return [] }
      discardMyRobotsReturn(into: &effects)
    case let .closeUtility(id):
      guard let flow = utilityFlow, flow.id == id, flow.login == login,
            flow.sectionID == currentSection, case .empty = phase else { return [] }
      clearUtilityFlow(into: &effects)
    case let .registerHost(id, host):
      guard login != nil else { return [] }
      // A host occurrence cannot silently become a different page. Callers
      // must explicitly unregister (cancelling its waiting work) before reuse.
      if let existing = hosts[id], existing != host {
        return [.rejectHostRegistration(id)]
      }
      hosts[id] = host
    case let .unregisterHost(id, transitionID):
      hosts.removeValue(forKey: id)
      cancelCommands(where: { $0.source.hostID == id }, into: &effects)
      if let mounting = unacceptedMount, mounting.intent.source.hostID == id {
        finish(mounting.intent, .cancelled, into: &effects)
        startEnding(transitionID, next: .empty, into: &effects)
      } else if case var .ending(ticket) = phase,
                case let .open(intent, _) = ticket.next, intent.source.hostID == id {
        finish(intent, .cancelled, into: &effects)
        ticket.next = .empty
        phase = .ending(ticket)
      }
    case let .sourceHidden(lease, _, transitionID):
      let detached = detachedSources
      cancelSource(where: { $0.sourceReceipt.leaseID == lease && detached[$0.sourceReceipt.id] == nil },
                   transitionID: transitionID, into: &effects)
    case let .removeSource(lease, hostID, transitionID):
      hosts[hostID] = nil
      cancelSource(where: { $0.sourceReceipt.leaseID == lease }, transitionID: transitionID, into: &effects)
      detachedSources = detachedSources.filter { $0.value.leaseID != lease }
    case let .forgetTerminalReceipt(receipt):
      if let snapshot = sourceReceipts[receipt.id], snapshot.receipt == receipt,
         case .terminal = snapshot.state { sourceReceipts[receipt.id] = nil }
    case let .rejectSourceSubmission(intent, requestAlreadySettled):
      guard !knownIntentIDs.contains(intent.intentID),
            intent.requestID.map({ !knownRequestIDs.contains($0) }) ?? true else { return [] }
      knownIntentIDs.insert(intent.intentID)
      if let request = intent.requestID {
        knownRequestIDs.insert(request)
        if requestAlreadySettled { externallySettledRequests.insert(request) }
      }
      finish(intent, .cancelled, into: &effects)
    case let .receive(intent, ids):
      guard !knownIntentIDs.contains(intent.intentID),
            intent.requestID.map({ !knownRequestIDs.contains($0) }) ?? true else { return [] }
      knownIntentIDs.insert(intent.intentID)
      if let id = intent.requestID { knownRequestIDs.insert(id) }
      guard isSourceCurrent(intent.source, currentSection: currentSection), intent.key.login == login else {
        finish(intent, .cancelled, into: &effects)
        return effects
      }
      if intent.returnPolicy == .createdDiscussionMessagesRoot {
        guard case let .ready(detail) = phase, detail.owner == intent.source.detailOwner,
              intent.key.kind == .team, intent.command == .ordinary,
              intent.sourceDisposition == .detachAfterAdmission,
              intent.returnOrigin == .init(sectionID: 0, retainedPrefix: []) else {
          finish(intent, .cancelled, into: &effects)
          return effects
        }
      }
      // 从通讯录/我的分区打开会话：Swift 的 `openConversation` 会把分区切回
      // 消息（0），并让共享详情列回到会话列表占位。SwiftUI 以前只把聊天挂到
      // 当前分区的详情列，导致「通讯录里直接展开聊天」。这里把 returnOrigin
      // 归一到 0，并在挂载前完成分区切换。
      // 只对通讯录/我的分区里用户主动发起的“去聊天”切分区；会话搜索、
      // 我的机器人等内部流程仍保留原分区语义（Swift 里它们有各自的返回链）。
      let crossSection = intent.returnPolicy == .source && intent.source.sectionID != 0
        && (intent.source.page.routeID == "contact" || intent.source.page.routeID == "mine")
      var acceptedIntent = intent
      if crossSection {
        acceptedIntent.returnOrigin = .init(sectionID: 0, retainedPrefix: [])
      }
      // This value belongs only to this receive. Detachment removes the host
      // before reconciliation; it must not be recomputed after that mutation.
      let acceptedDetailOrigin = matchesAcceptedDetailOrigin(acceptedIntent.returnOrigin,
        source: acceptedIntent.source)
      sourceReceipts[intent.sourceReceipt.id] = .init(receipt: intent.sourceReceipt,
        requestID: intent.requestID, state: .admitted)
      if intent.sourceDisposition == .detachAfterAdmission {
        hosts[intent.source.hostID] = nil
        detachedSources[intent.sourceReceipt.id] = intent.sourceReceipt
        cancelCommands(where: { $0.source.hostID == intent.source.hostID }, into: &effects)
        effects.append(.sourceDidDetach(intent.sourceReceipt))
      }
      effects.append(.receiptDidAdmit(intent.sourceReceipt))
      switch phase {
      case .empty:
        if crossSection {
          switchToConversationSection(into: &effects)
        } else {
          reconcileUtilityFlow(for: acceptedIntent, acceptedDetailOrigin: acceptedDetailOrigin, into: &effects)
        }
        prepare(acceptedIntent, ids: ids, into: &effects)
      case let .ready(detail) where detail.key == intent.key:
        reconcileUtilityFlow(for: intent, acceptedDetailOrigin: acceptedDetailOrigin, into: &effects)
        if intent.command == .ordinary && detail.isAtChatRoot {
          finish(intent, .handled, into: &effects)
        } else if case .pending = intent.command, !detail.supportsPendingCommand {
          finish(intent, .failed("pending-command-unavailable"), into: &effects)
        } else {
          let command = DemoPendingPresentationCommand(id: ids.commandID, owner: detail.owner, intent: intent)
          guard !commands.contains(where: { $0.id == command.id }) else {
            finish(intent, .failed("duplicate-command-id"), into: &effects)
            return effects
          }
          commands.append(command)
          effects.append(.deliverCommand(command))
        }
      case var .ending(ticket):
        // A pending section switch/logout/return is a navigation barrier. Do
        // not silently replace it with a request from the outgoing root.
        switch ticket.next {
        case .section, .logout, .returnOrigin, .utility:
          finish(intent, .cancelled, into: &effects)
          return effects
        default: break
        }
        reconcileUtilityFlow(for: intent, acceptedDetailOrigin: acceptedDetailOrigin, into: &effects)
        if case let .open(previous, _) = ticket.next { finish(previous, .cancelled, into: &effects) }
        ticket.next = .open(intent, ids)
        phase = .ending(ticket)
      case .blocked:
        finish(intent, .failed("owner-end-blocked"), into: &effects)
      default:
        reconcileUtilityFlow(for: intent, acceptedDetailOrigin: acceptedDetailOrigin, into: &effects)
        if let previous = unacceptedMount { finish(previous.intent, .cancelled, into: &effects) }
        cancelCommands(where: { _ in true }, into: &effects)
        startEnding(ids.transitionID, next: .open(intent, ids), into: &effects)
      }
    case let .preparationFinished(owner, transitionID, accepted):
      if case let .preparing(mounting) = phase,
         mounting.detail.owner == owner, mounting.transitionID == transitionID {
        if accepted {
          phase = .mounting(mounting)
          effects.append(.mountOwner(owner, transitionID: transitionID))
        } else {
          phase = .empty
          finish(mounting.intent, .failed("owner-begin-rejected"), into: &effects)
          effects.append(.discardPreparedOwner(owner))
        }
      } else if case var .ending(ticket) = phase,
                ticket.oldDetail.owner == owner, ticket.waitingForPreparation == transitionID {
        ticket.waitingForPreparation = nil
        phase = .ending(ticket)
        if accepted {
          effects.append(.endOwner(owner, transitionID: ticket.id))
        } else {
          effects.append(.discardPreparedOwner(owner))
          continueAfterEnd(ticket, into: &effects)
        }
      }
    case let .detailDidMount(owner, transitionID, supportsPending):
      guard case let .mounting(mounting) = phase,
            mounting.detail.owner == owner, mounting.transitionID == transitionID else { return [] }
      var detail = mounting.detail
      detail.supportsPendingCommand = supportsPending
      phase = .ready(detail)
      finish(mounting.intent, .handled, into: &effects)
    case let .commandDidAccept(id, owner):
      guard case .ready = phase,
            let index = commands.firstIndex(where: { $0.id == id && $0.owner == owner }) else { return [] }
      let command = commands.remove(at: index)
      finish(command.intent, .handled, into: &effects)
    case let .commandDidReject(id, owner, reason):
      guard case .ready = phase,
            let index = commands.firstIndex(where: { $0.id == id && $0.owner == owner }) else { return [] }
      let command = commands.remove(at: index)
      finish(command.intent, .failed(reason), into: &effects)
    case let .detailRootChanged(owner, isAtRoot):
      guard case var .ready(detail) = phase, detail.owner == owner else { return [] }
      detail.isAtChatRoot = isAtRoot
      phase = .ready(detail)
    case let .endAcknowledged(owner, transitionID, accepted):
      guard case let .ending(ticket) = phase, ticket.id == transitionID,
            ticket.oldDetail.owner == owner, ticket.waitingForPreparation == nil else { return [] }
      if accepted {
        continueAfterEnd(ticket, into: &effects)
      } else {
        var blocked = ticket
        if case let .open(intent, _) = ticket.next { finish(intent, .failed("owner-end-rejected"), into: &effects) }
        if case let .utility(flow) = ticket.next { releaseUtilityPayload(flow, into: &effects) }
        blocked.next = .empty
        phase = .blocked(blocked)
      }
    case let .selectSection(section, transitionID):
      // Logout is already a login-scoped navigation barrier; late rail events
      // cannot replace its continuation and lose finishLogout.
      guard login != nil else { return [] }
      clearUtilityFlow(into: &effects)
      sectionEpoch &+= 1
      cancelUnaccepted(into: &effects)
      effects.append(.closeOverlays)
      startEnding(transitionID, next: .section(section), into: &effects)
    case let .returnFromChat(transitionID):
      guard case let .ready(detail) = phase else { return [] }
      cancelCommands(where: { _ in true }, into: &effects)
      startEnding(transitionID, next: .returnOrigin(detail.returnOrigin), into: &effects)
    case let .logout(transitionID):
      guard let oldLogin = login else { return [] }
      clearUtilityFlow(into: &effects)
      login = nil
      sectionEpoch &+= 1
      hosts.removeAll()
      detachedSources.removeAll()
      effects.append(.revokeLogin(oldLogin.generation))
      cancelUnaccepted(into: &effects)
      effects.append(.closeOverlays)
      startEnding(transitionID, next: .logout, into: &effects)
    case .layoutChanged:
      break
    }
    return effects
  }

  private var unacceptedMount: DemoMountingDetail? {
    switch phase {
    case let .preparing(value), let .mounting(value): return value
    default: return nil
    }
  }

  func matchesUtilityOrigin(_ origin: DemoReturnOrigin, source: DemoSourceOrigin? = nil) -> Bool {
    guard let flow = utilityFlow, flow.login == login, flow.sectionEpoch == sectionEpoch,
          origin == flow.returnOrigin else { return false }
    if let source {
      return source.page == flow.page && source.sectionID == flow.sectionID &&
        source.sectionEpoch == flow.sectionEpoch && source.loginGeneration == flow.login.generation &&
        source.detailOwner == nil
    }
    return true
  }

  func matchesAcceptedDetailOrigin(_ origin: DemoReturnOrigin, source: DemoSourceOrigin) -> Bool {
    guard case let .ready(detail) = phase, let owner = source.detailOwner,
          detail.owner == owner, detail.key.login == login,
          detail.returnOrigin == origin, origin.sectionID == source.sectionID,
          isSourceCurrent(source, currentSection: source.sectionID) else { return false }
    return origin.retainedPrefix.isEmpty || matchesUtilityOrigin(origin)
  }

  private func releaseUtilityPayload(_ flow: DemoUtilityFlow, into effects: inout [DemoPresentationEffect]) {
    if let payloadID = flow.payloadID { effects.append(.releasePayload(payloadID)) }
  }

  private mutating func discardMyRobotsReturn(into effects: inout [DemoPresentationEffect]) {
    guard let continuation = myRobotsCompactReturn else { return }
    myRobotsCompactReturn = nil
    releaseUtilityPayload(continuation.origin, into: &effects)
    effects.append(.utilityFlowChanged)
  }

  private mutating func clearUtilityFlow(preserving intent: DemoOpenChatIntent? = nil,
                                        retainingPayloadID: UUID? = nil,
                                        into effects: inout [DemoPresentationEffect]) {
    discardMyRobotsReturn(into: &effects)
    guard let flow = utilityFlow else { return }
    let receipt: DemoSourceReceipt?
    if let intent, intent.source.page == flow.page,
       intent.source.loginGeneration == flow.login.generation,
       intent.source.sectionID == flow.sectionID, intent.source.sectionEpoch == flow.sectionEpoch,
       intent.returnOrigin == .init(sectionID: flow.sectionID, retainedPrefix: []),
       intent.sourceDisposition == .detachAfterAdmission,
       detachedSources[intent.sourceReceipt.id] == intent.sourceReceipt,
       sourceReceipts[intent.sourceReceipt.id]?.receipt == intent.sourceReceipt,
       sourceReceipts[intent.sourceReceipt.id]?.state == .admitted {
      receipt = intent.sourceReceipt
    } else { receipt = nil }
    utilityFlow = nil
    if flow.payloadID != retainingPayloadID { releaseUtilityPayload(flow, into: &effects) }
    effects.append(.retireUtilitySources(flow.page, preservingDetachedReceipt: receipt))
    effects.append(.utilityFlowChanged)
  }

  private mutating func reconcileUtilityFlow(for intent: DemoOpenChatIntent,
                                            acceptedDetailOrigin: Bool,
                                            into effects: inout [DemoPresentationEffect]) {
    // Created discussion is validated at receive. Its source UI/utility must
    // survive a rejected old-owner end; transfer commits only in continueNext.
    if intent.returnPolicy == .createdDiscussionMessagesRoot { return }
    if case let .ready(detail) = phase, detail.key == intent.key {
      // A same-key request never rewrites the accepted detail's return origin.
      if !matchesUtilityOrigin(detail.returnOrigin) { clearUtilityFlow(preserving: intent, into: &effects) }
      return
    }
    if !matchesUtilityOrigin(intent.returnOrigin, source: intent.source) && !acceptedDetailOrigin {
      clearUtilityFlow(preserving: intent, into: &effects)
    }
  }

  private func isSourceCurrent(_ source: DemoSourceOrigin, currentSection: Int) -> Bool {
    guard source.loginGeneration == login?.generation, source.sectionID == currentSection,
          source.sectionEpoch == sectionEpoch,
          hosts[source.hostID] == .init(sectionID: source.sectionID, page: source.page) else { return false }
    if let owner = source.detailOwner {
      guard case let .ready(detail) = phase, detail.owner == owner else { return false }
    }
    return true
  }

  func captureSource(hostID: UUID, page: DemoPageOccurrence,
                     detailOwner: ChatPresentationOwner?, currentSection: Int) -> DemoSourceOrigin? {
    guard let login else { return nil }
    let source = DemoSourceOrigin(loginGeneration: login.generation, sectionID: currentSection,
                                  sectionEpoch: sectionEpoch, hostID: hostID,
                                  page: page, detailOwner: detailOwner)
    return isSourceCurrent(source, currentSection: currentSection) ? source : nil
  }

  /// 跨分区打开会话时按 Swift `openConversation` 的顺序切到消息分区：
  /// 清掉来源分区的 utility/宿主，推进 epoch，并保留本次已接纳的来源回执，
  /// 否则 prepareOwner 的 `allowsPresentation` 会失败（聊天挂不上）。
  private mutating func switchToConversationSection(
      into effects: inout [DemoPresentationEffect]) {
    // 这里不能 revoke 来源：本次打开会话的回执刚被接纳（detached），
    // prepareOwner 还要用它通过 allowsPresentation。分区 epoch 推进后，
    // 旧来源自然不能再 capture；返回时统一回到消息分区占位。
    discardMyRobotsReturn(into: &effects)
    if let flow = utilityFlow {
      utilityFlow = nil
      releaseUtilityPayload(flow, into: &effects)
      effects.append(.utilityFlowChanged)
    }
    cancelCommands(where: { _ in true }, into: &effects)
    hosts.removeAll()
    sectionEpoch &+= 1
    effects.append(.commitSelectedSection(0))
  }

  private mutating func prepare(_ intent: DemoOpenChatIntent, ids: DemoPresentationIDs,
                                into effects: inout [DemoPresentationEffect]) {
    let owner = ChatPresentationOwner(loginGeneration: intent.key.login.generation, occurrenceID: ids.occurrenceID)
    let detail = DemoOwnedDetail(owner: owner, key: intent.key, returnOrigin: intent.returnOrigin)
    let mounting = DemoMountingDetail(detail: detail, intent: intent, transitionID: ids.transitionID)
    phase = .preparing(mounting)
    effects.append(.prepareOwner(mounting))
  }

  private mutating func startEnding(_ id: UUID, next: DemoPresentationNext,
                                    into effects: inout [DemoPresentationEffect]) {
    let detail: DemoOwnedDetail
    let wasReady: Bool
    var waiting: UUID?
    switch phase {
    case .empty:
      continueNext(next, into: &effects)
      return
    case let .ready(value): detail = value; wasReady = true
    case let .mounting(value): detail = value.detail; wasReady = false
    case let .preparing(value): detail = value.detail; waiting = value.transitionID; wasReady = false
    case var .ending(ticket):
      if case let .utility(flow) = ticket.next, ticket.next != next {
        releaseUtilityPayload(flow, into: &effects)
      }
      ticket.next = next
      phase = .ending(ticket)
      return
    case .blocked:
      return
    }
    let ticket = DemoTransitionTicket(id: id, oldDetail: detail, waitingForPreparation: waiting, next: next)
    phase = .ending(ticket)
    if wasReady, case let .open(intent, _) = next,
       intent.source.detailOwner == detail.owner,
       intent.sourceDisposition == .detachAfterAdmission,
       intent.sourceReceipt.intentID == intent.intentID,
       intent.source.loginGeneration == login?.generation,
       intent.sourceReceipt.loginGeneration == intent.source.loginGeneration,
       detachedSources[intent.sourceReceipt.id] == intent.sourceReceipt,
       let snapshot = sourceReceipts[intent.sourceReceipt.id], snapshot.receipt == intent.sourceReceipt,
       snapshot.state == .admitted {
      effects.append(.retireDetailOwner(detail.owner, transitionID: id,
                                        preservingDetachedReceipt: intent.sourceReceipt))
    } else {
      effects.append(.revokeOwner(detail.owner))
    }
    if waiting == nil { effects.append(.endOwner(detail.owner, transitionID: id)) }
  }

  private mutating func continueAfterEnd(_ ticket: DemoTransitionTicket,
                                        into effects: inout [DemoPresentationEffect]) {
    effects.append(.removeOwner(ticket.oldDetail.owner))
    phase = .empty
    continueNext(ticket.next, into: &effects)
  }

  private mutating func continueNext(_ next: DemoPresentationNext, into effects: inout [DemoPresentationEffect]) {
    switch next {
    case .empty: break
    case let .open(intent, ids):
      if intent.returnPolicy == .createdDiscussionMessagesRoot {
        guard login == intent.key.login,
              detachedSources[intent.sourceReceipt.id] == intent.sourceReceipt,
              sourceReceipts[intent.sourceReceipt.id]?.state == .admitted else {
          finish(intent, .cancelled, into: &effects)
          return
        }
        clearUtilityFlow(into: &effects)
        cancelCommands(where: { _ in true }, into: &effects)
        hosts.removeAll()
        sectionEpoch &+= 1
        effects.append(.retireEpochSources(preservingDetachedReceipt: intent.sourceReceipt))
        effects.append(.commitSelectedSection(0))
      }
      prepare(intent, ids: ids, into: &effects)
    case let .section(section): effects.append(.commitSelectedSection(section))
    case let .returnOrigin(origin): effects.append(.restoreReturnOrigin(origin))
      if !origin.retainedPrefix.isEmpty && !matchesUtilityOrigin(origin) {
        clearUtilityFlow(into: &effects)
      }
    case let .utility(flow):
      guard flow.login == login, flow.sectionEpoch == sectionEpoch else {
        releaseUtilityPayload(flow, into: &effects)
        return
      }
      clearUtilityFlow(into: &effects)
      utilityFlow = flow
      effects.append(.utilityFlowChanged)
    case .logout: effects.append(.finishLogout)
    }
  }

  private mutating func cancelSource(where matches: (DemoOpenChatIntent) -> Bool,
                                     transitionID: UUID, into effects: inout [DemoPresentationEffect]) {
    cancelCommands(where: matches, into: &effects)
    if let mounting = unacceptedMount, matches(mounting.intent) {
      finish(mounting.intent, .cancelled, into: &effects)
      startEnding(transitionID, next: .empty, into: &effects)
    } else if case var .ending(ticket) = phase,
              case let .open(intent, _) = ticket.next, matches(intent) {
      finish(intent, .cancelled, into: &effects)
      ticket.next = .empty; phase = .ending(ticket)
    }
  }

  private mutating func cancelCommands(where matches: (DemoOpenChatIntent) -> Bool,
                                       into effects: inout [DemoPresentationEffect]) {
    let cancelled = commands.filter { matches($0.intent) }
    commands.removeAll { matches($0.intent) }
    for command in cancelled { finish(command.intent, .cancelled, into: &effects) }
  }

  private mutating func cancelUnaccepted(into effects: inout [DemoPresentationEffect]) {
    cancelCommands(where: { _ in true }, into: &effects)
    if let mounting = unacceptedMount { finish(mounting.intent, .cancelled, into: &effects) }
    if case let .ending(ticket) = phase, case let .open(intent, _) = ticket.next {
      finish(intent, .cancelled, into: &effects)
    }
  }

  private mutating func finish(_ intent: DemoOpenChatIntent, _ result: DemoPresentationResult,
                               into effects: inout [DemoPresentationEffect]) {
    // Terminal effects are emitted once even if a cancelled mount later acks.
    guard terminalIntentIDs.insert(intent.intentID).inserted else { return }
    sourceReceipts[intent.sourceReceipt.id] = .init(receipt: intent.sourceReceipt,
      requestID: intent.requestID, state: .terminal(result))
    detachedSources[intent.sourceReceipt.id] = nil
    effects.append(.intentTerminated(intent.sourceReceipt, result))
    if let request = intent.requestID, !externallySettledRequests.contains(request) {
      effects.append(.completeRequest(request, result))
    }
    effects.append(.releasePayload(intent.payloadID))
  }

  private var terminalIntentIDs = Set<UUID>()
}

// Source-compatible Search entry values still use the single utility reducer.
extension DemoPresentationEvent {
  static func openConversationSearch(_ flow: DemoConversationSearchFlow, source: DemoSourceOrigin,
                                     transitionID: UUID) -> Self {
    .openUtility(flow, source: source, transitionID: transitionID)
  }
  static func closeConversationSearch(_ id: UUID) -> Self { .closeUtility(id) }
}

extension DemoPresentationEffect {
  static func retireSearchSources(_ page: DemoPageOccurrence) -> Self { .retireUtilitySources(page) }
}
