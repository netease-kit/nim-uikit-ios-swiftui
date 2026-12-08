// Copyright (c) 2026 NetEase. All rights reserved.

import Foundation
import NEChatUIKitSwiftUI

struct DemoPresentationSourceHandle: Equatable {
  let hostID: UUID
  let page: DemoPageOccurrence
  let detailOwner: ChatPresentationOwner?
}

/// Admission only. SDK payloads and completions remain in their existing owners.
struct DemoPresentationSourceRegistry {
  enum Phase: Equatable {
    case interactiveNoCapture, interactiveCaptured(UUID), reserved(UUID)
    case admittedRemain(UUID), detached(UUID), hidden, removed
  }
  struct Source {
    let id: DemoSourceLeaseID
    let handle: DemoPresentationSourceHandle
    let login: UUID
    let epoch: UInt64
    let sectionID: Int
    let returnOrigin: DemoReturnOrigin
    var phase: Phase
  }
  struct Capture {
    let token: DemoSourceCaptureToken
    let origin: DemoSourceOrigin
    let returnOrigin: DemoReturnOrigin
  }
  struct Reservation {
    let captureID: UUID
    var intent: DemoOpenChatIntent
    let ids: DemoPresentationIDs
    var queued = false
    var expectsRequest: Bool
  }
  private var sources = [DemoSourceLeaseID: Source]()
  private var currentByHost = [UUID: DemoSourceLeaseID]()
  private var origins = [UUID: Capture]()
  private var reservations = [UUID: Reservation]() // receipt ID, no scheduling/payload
  var count: Int { origins.count }
  var reservationCount: Int { reservations.count }

  mutating func register(handle: DemoPresentationSourceHandle, sectionID: Int,
                         returnOrigin: DemoReturnOrigin, activity: DemoSourceActivity,
                         state: DemoPresentationState, currentSection: Int,
                         id: DemoSourceLeaseID) -> DemoSourceLeaseID? {
    guard let origin = state.captureSource(hostID: handle.hostID, page: handle.page,
      detailOwner: handle.detailOwner, currentSection: currentSection),
      sectionID == currentSection, returnOrigin.sectionID == sectionID else { return nil }
    if let oldID = currentByHost[handle.hostID], let old = sources[oldID],
       old.login == origin.loginGeneration, old.epoch == origin.sectionEpoch {
      guard old.handle == handle, old.returnOrigin == returnOrigin else { return nil }
      return oldID
    }
    if let old = currentByHost[handle.hostID] { revoke(old, removed: true) }
    let phase: Phase
    switch activity {
    case .interactive: phase = .interactiveNoCapture
    case .hidden: phase = .hidden
    case .removed: phase = .removed
    }
    sources[id] = .init(id: id, handle: handle, login: origin.loginGeneration,
      epoch: origin.sectionEpoch, sectionID: sectionID, returnOrigin: returnOrigin, phase: phase)
    currentByHost[handle.hostID] = id
    return id
  }

  func source(_ id: DemoSourceLeaseID) -> Source? { sources[id] }
  func sourceID(hostID: UUID) -> DemoSourceLeaseID? { currentByHost[hostID] }
  func capturedToken(id: UUID) -> DemoSourceCaptureToken? { origins[id]?.token }

  func isDetachedContinuation(_ receipt: DemoSourceReceipt, page: DemoPageOccurrence) -> Bool {
    guard let source = sources[receipt.leaseID], isCurrent(source.id),
          source.handle.page == page, source.id == receipt.leaseID,
          source.handle.hostID == receipt.hostID, source.login == receipt.loginGeneration,
          source.phase == .detached(receipt.id),
          let reservation = reservation(receipt: receipt),
          reservation.intent.intentID == receipt.intentID,
          reservation.intent.source.page == page,
          reservation.intent.source.hostID == receipt.hostID,
          reservation.intent.source.loginGeneration == receipt.loginGeneration,
          reservation.intent.returnOrigin == .init(sectionID: source.sectionID, retainedPrefix: []),
          reservation.intent.sourceDisposition == .detachAfterAdmission else { return false }
    return true
  }
  func sourceIDs(page: DemoPageOccurrence) -> [DemoSourceLeaseID] {
    sources.values.filter { $0.handle.page == page && isCurrent($0.id) }.map(\.id)
  }
  func isCurrent(_ id: DemoSourceLeaseID) -> Bool {
    guard let source = sources[id] else { return false }
    return currentByHost[source.handle.hostID] == id
  }

  mutating func show(_ id: DemoSourceLeaseID, state: DemoPresentationState, currentSection: Int) {
    guard var source = sources[id], isCurrent(id), source.phase == .hidden,
          currentOrigin(source, state: state, currentSection: currentSection) != nil else { return }
    source.phase = .interactiveNoCapture; sources[id] = source
  }

  mutating func capture(_ id: DemoSourceLeaseID, state: DemoPresentationState,
                        currentSection: Int, captureID: UUID) -> DemoSourceCaptureToken? {
    guard var source = sources[id], isCurrent(id),
          let origin = currentOrigin(source, state: state, currentSection: currentSection) else { return nil }
    switch source.phase {
    case .interactiveNoCapture: break
    case let .interactiveCaptured(old): origins[old] = nil
    default: return nil
    }
    let token = DemoSourceCaptureToken(id: captureID, leaseID: id, hostID: source.handle.hostID,
                                     loginGeneration: source.login)
    origins[captureID] = .init(token: token, origin: origin, returnOrigin: source.returnOrigin)
    source.phase = .interactiveCaptured(captureID); sources[id] = source
    return token
  }

  func resolve(_ token: DemoSourceCaptureToken, state: DemoPresentationState,
               currentSection: Int) -> Capture? {
    guard let capture = origins[token.id], capture.token == token,
          let source = sources[token.leaseID], isCurrent(token.leaseID),
          source.phase == .interactiveCaptured(token.id),
          currentOrigin(source, state: state, currentSection: currentSection) == capture.origin else { return nil }
    return capture
  }

  @discardableResult
  mutating func release(_ token: DemoSourceCaptureToken) -> Bool {
    guard let capture = origins[token.id], capture.token == token,
          var source = sources[token.leaseID], source.phase == .interactiveCaptured(token.id) else { return false }
    origins[token.id] = nil; source.phase = .interactiveNoCapture; sources[token.leaseID] = source
    return true
  }

  mutating func reserve(_ capture: Capture, intent: DemoOpenChatIntent, ids: DemoPresentationIDs,
                        expectsRequest: Bool) -> Bool {
    guard var source = sources[capture.token.leaseID],
          source.phase == .interactiveCaptured(capture.token.id), origins[capture.token.id]?.token == capture.token else { return false }
    source.phase = .reserved(intent.sourceReceipt.id); sources[source.id] = source
    reservations[intent.sourceReceipt.id] = .init(captureID: capture.token.id, intent: intent,
                                                 ids: ids, expectsRequest: expectsRequest)
    return true
  }

  func reservation(originID: UUID) -> Reservation? {
    reservations.values.first { $0.captureID == originID }
  }
  func reservation(receipt: DemoSourceReceipt) -> Reservation? {
    guard let value = reservations[receipt.id], value.intent.sourceReceipt == receipt else { return nil }
    return value
  }
  mutating func bindRequest(_ id: String, receipt: DemoSourceReceipt) {
    guard var value = reservations[receipt.id], value.intent.sourceReceipt == receipt,
          value.expectsRequest, value.intent.requestID == nil else { return }
    value.intent.requestID = id; reservations[receipt.id] = value
  }
  mutating func queued(_ receipt: DemoSourceReceipt) {
    guard var value = reservations[receipt.id], value.intent.sourceReceipt == receipt else { return }
    value.queued = true; reservations[receipt.id] = value
  }
  func admits(_ value: Reservation, state: DemoPresentationState, currentSection: Int) -> Bool {
    let receipt = value.intent.sourceReceipt
    guard let source = sources[receipt.leaseID], isCurrent(source.id),
          source.phase == .reserved(receipt.id), origins[value.captureID] != nil else { return false }
    return currentOrigin(source, state: state, currentSection: currentSection) == value.intent.source
  }
  func allowsPresentation(_ receipt: DemoSourceReceipt) -> Bool {
    guard let source = sources[receipt.leaseID], isCurrent(source.id) else { return false }
    return source.phase == .admittedRemain(receipt.id) || source.phase == .detached(receipt.id)
  }
  func snapshot(_ receipt: DemoSourceReceipt) -> DemoSourceReceiptSnapshot? {
    guard let value = reservation(receipt: receipt) else { return nil }
    return .init(receipt: receipt, requestID: value.intent.requestID, state: value.queued ? .queued : .reserved)
  }

  mutating func admitted(_ receipt: DemoSourceReceipt, detached: Bool) {
    guard var source = sources[receipt.leaseID], source.phase == .reserved(receipt.id) else { return }
    if let reservation = reservations[receipt.id] { origins[reservation.captureID] = nil }
    source.phase = detached ? .detached(receipt.id) : .admittedRemain(receipt.id)
    sources[source.id] = source
  }
  mutating func terminated(_ receipt: DemoSourceReceipt, state: DemoPresentationState, currentSection: Int) {
    guard let value = reservations[receipt.id], value.intent.sourceReceipt == receipt else { return }
    origins[value.captureID] = nil; reservations[receipt.id] = nil
    guard var source = sources[receipt.leaseID] else { return }
    switch source.phase {
    case .reserved(receipt.id), .admittedRemain(receipt.id):
      source.phase = currentOrigin(source, state: state, currentSection: currentSection) != nil ? .interactiveNoCapture : .hidden
    case .detached(receipt.id): source.phase = .removed
    default: break // An old terminal must not clear a newer capture/epoch.
    }
    sources[source.id] = source
  }

  mutating func revoke(_ id: DemoSourceLeaseID, removed: Bool) {
    guard var source = sources[id] else { return }
    if case .detached = source.phase, !removed { return } // native removal confirmation
    origins = origins.filter { $0.value.token.leaseID != id }
    source.phase = removed ? .removed : .hidden; sources[id] = source
  }
  mutating func revokeAll() {
    for id in Array(sources.keys) { revoke(id, removed: true) }
  }
  mutating func revokeForCreatedDiscussionTransfer(preserving receipt: DemoSourceReceipt?) {
    for id in Array(sources.keys) {
      if let receipt, let source = sources[id], id == receipt.leaseID,
         isCurrent(id), source.phase == .detached(receipt.id),
         source.handle.hostID == receipt.hostID, source.login == receipt.loginGeneration,
         let reservation = reservation(receipt: receipt),
         reservation.intent.returnPolicy == .createdDiscussionMessagesRoot
           || reservation.intent.source.sectionID != 0,
         reservation.intent.intentID == receipt.intentID,
         reservation.intent.sourceReceipt == receipt,
         reservation.intent.sourceDisposition == .detachAfterAdmission,
         reservation.intent.source.hostID == receipt.hostID,
         reservation.intent.source.loginGeneration == source.login,
         reservation.intent.source.sectionID == source.sectionID,
         reservation.intent.source.sectionEpoch == source.epoch,
         reservation.intent.source.page == source.handle.page,
         reservation.intent.returnOrigin == .init(sectionID: 0, retainedPrefix: [])
           || reservation.intent.source.sectionID != 0,
         reservation.intent.source.detailOwner == source.handle.detailOwner,
         (reservation.intent.returnPolicy == .createdDiscussionMessagesRoot
           ? source.handle.detailOwner != nil
           : reservation.intent.source.sectionID != 0) { continue }
      revoke(id, removed: true)
    }
  }
  mutating func revoke(owner: ChatPresentationOwner) -> [DemoSourceLeaseID] {
    revoke(owner: owner, preservingDetachedReceipt: nil)
  }
  mutating func revoke(owner: ChatPresentationOwner,
                       preservingDetachedReceipt receipt: DemoSourceReceipt?) -> [DemoSourceLeaseID] {
    let ids = sources.values.filter { $0.handle.detailOwner == owner }.map(\.id)
    for id in ids {
      if let receipt, let source = sources[id], isCurrent(id),
         source.id == receipt.leaseID, source.handle.hostID == receipt.hostID,
         source.login == receipt.loginGeneration, source.handle.detailOwner == owner,
         source.phase == .detached(receipt.id),
         let reservation = reservation(receipt: receipt),
         reservation.intent.intentID == receipt.intentID,
         reservation.intent.source.detailOwner == owner,
         reservation.intent.source.hostID == receipt.hostID,
         reservation.intent.source.loginGeneration == receipt.loginGeneration,
         reservation.intent.sourceDisposition == .detachAfterAdmission {
        // This one already-admitted continuation remains detached. In
        // particular, no origin/capture or removed source is recreated.
        continue
      }
      revoke(id, removed: true)
    }
    return ids
  }
  private func currentOrigin(_ source: Source, state: DemoPresentationState,
                             currentSection: Int) -> DemoSourceOrigin? {
    guard source.login == state.login?.generation, source.epoch == state.sectionEpoch else { return nil }
    return state.captureSource(hostID: source.handle.hostID, page: source.handle.page,
      detailOwner: source.handle.detailOwner, currentSection: currentSection)
  }
}
