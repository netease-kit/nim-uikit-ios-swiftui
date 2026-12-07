// Copyright (c) 2026 NetEase. All rights reserved.

import Foundation

/// Keys in the existing message cache. A raw legacy key cannot collide with a
/// client, server, object or UI presentation key carrying the same string.
enum ChatMessageContextKey: Hashable {
  case legacy(String)
  case sdk(ChatSDKMessageAlias)
  case object(ObjectIdentifier)
  case presentation(String)
}

/// One actual read-receipt presentation. Reopening the same row produces a new
/// token; neither a business route ID nor the row ID authenticates an old pop.
struct ChatReadReceiptPresentationSource: Equatable {
  let token: UUID
  let owner: ChatPresentationOwner
  let timelineGeneration: Int
  let presentationID: String

  init(owner: ChatPresentationOwner, timelineGeneration: Int, presentationID: String) {
    token = UUID()
    self.owner = owner
    self.timelineGeneration = timelineGeneration
    self.presentationID = presentationID
  }
}

/// Correspondence for the one existing legacy pending value. This carries no
/// entities or authority to execute; legacy effects continue using the enum.
struct ChatLegacyPendingPresentationTargets: Equatable {
  enum Reference: Equatable {
    case sdk(ChatSDKMessageIdentity)
    case manual(id: String, ordinal: Int)
    case missing
  }
  let expected: ChatPendingConfirmation
  let targets: [Reference]
  let invalidTargets: [Reference]

  init(expected: ChatPendingConfirmation, targetRows: [MessageRowState],
       invalidRows: [MessageRowState], allRows: [MessageRowState]) {
    self.expected = expected
    func references(_ rows: [MessageRowState]) -> [Reference] {
      var consumed = Set<Int>()
      return rows.map { row in
        if let identity = row.sourceProvenance.identity { return .sdk(identity) }
        guard let index = allRows.indices.first(where: {
          !consumed.contains($0) && allRows[$0].sourceProvenance.identity == nil && allRows[$0] == row
        }) else { return .missing }
        consumed.insert(index)
        let ordinal = allRows[..<index].filter { $0.sourceProvenance.identity == nil && $0.id == row.id }.count
        return .manual(id: row.id, ordinal: ordinal)
      }
    }
    targets = references(targetRows)
    invalidTargets = references(invalidRows)
  }
}

/// Source correspondence for the single pending action in ChatSessionState.
/// It owns neither SDK entities nor a second selection/action queue.
struct ChatPendingActionPresentation: Equatable {
  let token: UUID
  let owner: ChatPresentationOwner
  let timelineGeneration: Int
  let expected: ChatPendingConfirmation
  let targetIDs: [String]
  let invalidTargetIDs: [String]

  init(token: UUID = UUID(), owner: ChatPresentationOwner, timelineGeneration: Int,
       expected: ChatPendingConfirmation, targetIDs: [String], invalidTargetIDs: [String] = []) {
    self.token = token
    self.owner = owner
    self.timelineGeneration = timelineGeneration
    self.expected = expected
    self.targetIDs = targetIDs
    self.invalidTargetIDs = invalidTargetIDs
  }
}
