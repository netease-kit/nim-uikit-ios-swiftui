// Copyright (c) 2026 NetEase. All rights reserved.

import Combine
import Foundation
import NIMSDK

/// UI commands stay on MainActor; their SDK payloads are not Sendable values.
public enum ChatPresentationCommand {
  case returnToRoot
  case focus(PinMessageSelection)
  case latestFromHistory(transferredPending: [V2NIMMessage])
  case restoreReadingPosition
}

public struct ChatPresentationCommandEnvelope {
  public let id: UUID
  public let owner: ChatPresentationOwner
  public let command: ChatPresentationCommand

  public init(id: UUID = UUID(), owner: ChatPresentationOwner,
              command: ChatPresentationCommand) {
    self.id = id
    self.owner = owner
    self.command = command
  }
}

public enum ChatPresentationCommandRejection: Equatable, Sendable {
  case notReady, busy, replayedID, wrongOwner, invalidated
  case ownerEnded, unsupportedCommand, nativeBoundaryActive
}

public enum ChatPresentationCommandResult: Equatable, Sendable {
  case accepted
  case rejected(ChatPresentationCommandRejection)
}

/// One UI receipt, never another router queue. Invalidating an occurrence is
/// permanent and must precede ending its VM and removing its navigation scope.
@MainActor
public final class ChatPresentationCommandChannel: @MainActor ObservableObject {
  public let owner: ChatPresentationOwner
  public let objectWillChange = ObservableObjectPublisher()
  var deliveryID: UUID? { delivery?.envelope.id }

  private struct Delivery {
    let envelope: ChatPresentationCommandEnvelope
    let completion: (ChatPresentationCommandResult) -> Void
    var isClaimed = false
  }

  private var delivery: Delivery?
  private var consumerID: UUID?
  private var readViewStatus: (@MainActor () -> ChatPresentationViewStatus?)?
  private var everMounted = false
  private var isInvalidated = false
  private var seenIDs = Set<UUID>()
  public var isReadyForCommands: Bool { !isInvalidated && everMounted && consumerID != nil }

  public var viewStatus: ChatPresentationViewStatus? {
    guard !isInvalidated, consumerID != nil,
          let status = readViewStatus?(), status.owner == owner else { return nil }
    return status
  }

  public init(owner: ChatPresentationOwner) {
    self.owner = owner
  }

  public func offer(_ command: ChatPresentationCommandEnvelope,
                    completion: @escaping (ChatPresentationCommandResult) -> Void) {
    guard !isInvalidated else { completion(.rejected(.invalidated)); return }
    guard command.owner == owner else { completion(.rejected(.wrongOwner)); return }
    guard seenIDs.insert(command.id).inserted else { completion(.rejected(.replayedID)); return }
    guard isReadyForCommands else { completion(.rejected(.notReady)); return }
    guard delivery == nil else { completion(.rejected(.busy)); return }
    delivery = Delivery(envelope: command, completion: completion)
    objectWillChange.send()
  }

  public func invalidate() {
    guard !isInvalidated else { return }
    isInvalidated = true
    let completion = delivery?.completion
    delivery = nil
    consumerID = nil
    readViewStatus = nil
    seenIDs.removeAll()
    objectWillChange.send()
    completion?(.rejected(.invalidated))
  }

  func ownerDidMount(_ token: ChatPresentationOwner) {
    guard !isInvalidated, owner == token else { return }
    let wasReady = isReadyForCommands
    everMounted = true
    if wasReady != isReadyForCommands { objectWillChange.send() }
  }

  @discardableResult
  func attachConsumer(id: UUID, owner token: ChatPresentationOwner) -> Bool {
    guard !isInvalidated, owner == token,
          consumerID == nil || consumerID == id else { return false }
    let wasReady = isReadyForCommands
    consumerID = id
    if wasReady != isReadyForCommands { objectWillChange.send() }
    return true
  }

  @discardableResult
  func attachConsumer(id: UUID, owner token: ChatPresentationOwner,
                      readViewStatus: @escaping @MainActor () -> ChatPresentationViewStatus?) -> Bool {
    guard !isInvalidated, owner == token,
          consumerID == nil || consumerID == id else { return false }
    self.readViewStatus = readViewStatus
    return attachConsumer(id: id, owner: token)
  }

  func viewStatusDidChange(consumerID: UUID, owner token: ChatPresentationOwner) {
    guard !isInvalidated, owner == token, self.consumerID == consumerID else { return }
    objectWillChange.send()
  }

  func claim(id: UUID, owner token: ChatPresentationOwner,
             consumerID: UUID) -> ChatPresentationCommandEnvelope? {
    guard !isInvalidated, owner == token, self.consumerID == consumerID,
          var current = delivery, current.envelope.id == id,
          !current.isClaimed else { return nil }
    current.isClaimed = true
    delivery = current
    return current.envelope
  }

  func acknowledge(id: UUID, owner token: ChatPresentationOwner,
                   consumerID: UUID, result: ChatPresentationCommandResult) {
    guard !isInvalidated, owner == token, self.consumerID == consumerID,
          let current = delivery, current.envelope.id == id,
          current.isClaimed else { return }
    // Commit before external code can synchronously offer the next command.
    delivery = nil
    objectWillChange.send()
    current.completion(result)
  }
}
