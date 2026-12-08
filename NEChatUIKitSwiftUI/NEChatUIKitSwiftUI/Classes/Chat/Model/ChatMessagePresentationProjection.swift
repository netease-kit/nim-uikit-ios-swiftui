// Copyright (c) 2026 NetEase. All rights reserved.

import CryptoKit
import Foundation

/// Immutable, short-lived adoption recipe. It owns no SDK entities or VM and
/// performs no cache, notification or business work when reapplying an incoming
/// legacy value. Ordinary owned writes never run through this recipe.
struct ChatMessagePresentationProjection {
  let owner: ChatPresentationOwner
  let seed: UUID
  let originalRows: [MessageRowState]
  private let projectedOriginalRows: [MessageRowState]

  init(owner: ChatPresentationOwner, rows: [MessageRowState], seed: UUID = UUID()) {
    self.owner = owner
    self.seed = seed
    // Freeze the snapshot's projected correspondence once. A later incoming
    // legacy value can enrich server-only provenance with a client alias, and
    // must keep the UI identity already returned by beginOwnership.
    originalRows = rows
    projectedOriginalRows = Self.projectRows(rows, owner: owner, originalRows: [])
  }

  func rows(_ incoming: [MessageRowState]) -> [MessageRowState] {
    Self.projectRows(incoming, owner: owner, originalRows: projectedOriginalRows)
  }

  private static func projectRows(_ incoming: [MessageRowState], owner: ChatPresentationOwner,
                                  originalRows: [MessageRowState]) -> [MessageRowState] {
    var manualOrdinals = [String: Int]()
    var result = [MessageRowState]()
    for row in incoming {
      var next = row
      let ownedIdentity = row.presentationIdentity.flatMap {
        $0.hasPrefix("chat-ui:\(owner.occurrenceID.uuidString):") ? $0 : nil
      }
      if let source = row.sourceProvenance.identity {
        let existing = (result + originalRows).first {
          $0.presentationIdentity != nil &&
            $0.sourceProvenance.identity.map(source.matchesVisibleIdentity) == true
        }
        next.presentationIdentity = ownedIdentity ?? existing?.presentationIdentity
          ?? source.presentationID(occurrenceID: owner.occurrenceID)
      } else {
        let ordinal = manualOrdinals[row.id, default: 0]
        manualOrdinals[row.id] = ordinal + 1
        next.presentationIdentity = ownedIdentity ??
          "chat-ui:\(owner.occurrenceID.uuidString):manual:\(Data(row.id.utf8).base64EncodedString()):\(ordinal)"
      }
      result.append(next)
    }
    return result
  }

  func presentationID(for oldID: String, in incoming: [MessageRowState]? = nil) -> String? {
    let source = incoming ?? originalRows
    guard let index = source.firstIndex(where: { $0.uiID == oldID }) ??
      source.firstIndex(where: { $0.id == oldID || $0.serverId == oldID }) else { return nil }
    return rows(source)[index].uiID
  }

  func project(_ incoming: ChatSessionState) -> ChatSessionState {
    let sourceRows = incoming.rows
    var next = incoming
    next.rows = rows(sourceRows)
    func target(_ id: String) -> String? { presentationID(for: id, in: sourceRows) }
    func uiTarget(_ existing: String?, businessID: String?) -> String? {
      guard let existing else { return businessID.flatMap(target) }
      if let index = sourceRows.firstIndex(where: { $0.uiID == existing }) {
        return next.rows[index].uiID
      }
      // Keep a current-owner stale key exact. A foreign key with no original
      // row cannot be reinterpreted as a same-business-ID replacement.
      return existing.hasPrefix("chat-ui:\(owner.occurrenceID.uuidString):") ? existing : nil
    }
    func exactTarget(_ row: MessageRowState) -> MessageRowState? {
      if let source = row.sourceProvenance.identity,
         let index = sourceRows.firstIndex(where: { $0.sourceProvenance.identity.map(source.matchesVisibleIdentity) == true }) {
        return next.rows[index]
      }
      return target(row.uiID).flatMap { key in next.rows.first { $0.uiID == key } }
    }

    if var selection = next.multiSelect {
      let old = selection.selection.ids
      selection.selection.ids = Set(sourceRows.indices.compactMap { index in
        let row = sourceRows[index]
        return old.contains(row.uiID) || old.contains(row.id) || row.serverId.map(old.contains) == true
          ? next.rows[index].uiID : nil
      })
      next.multiSelect = selection
      for index in next.rows.indices {
        next.rows[index].isSelected = selection.selection.ids.contains(next.rows[index].uiID)
      }
    }
    if var menu = next.operationMenu {
      menu.presentationMessageID = uiTarget(menu.presentationMessageID, businessID: menu.messageId)
      next.operationMenu = menu
    }
    if var reply = next.input.reply {
      reply.presentationMessageID = uiTarget(reply.presentationMessageID, businessID: reply.id)
      next.input.reply = reply
    }
    next.audioPlayback.presentationMessageID = uiTarget(next.audioPlayback.presentationMessageID,
                                                       businessID: next.audioPlayback.messageId)
    if var scroll = next.timelineScrollTarget {
      scroll.presentationMessageID = uiTarget(scroll.presentationMessageID, businessID: scroll.messageId)
      next.timelineScrollTarget = scroll
    }
    if var top = next.topMessage {
      if let row = top.row {
        top.row = exactTarget(row) ?? rows([row]).first
        top.presentationMessageID = top.row?.presentationIdentity
      } else { top.presentationMessageID = uiTarget(top.presentationMessageID, businessID: top.id) }
      next.topMessage = top
    }
    if var indicator = next.newMessageIndicator {
      indicator.firstPresentationID = uiTarget(indicator.firstPresentationID, businessID: indicator.firstMessageId)
      next.newMessageIndicator = indicator
    }
    next.visiblePresentationAnchorID = uiTarget(next.visiblePresentationAnchorID, businessID: next.visibleMessageAnchorId)
    next.oldestPresentationAnchorID = uiTarget(next.oldestPresentationAnchorID, businessID: next.oldestAnchorMessageId)
    next.newestPresentationAnchorID = uiTarget(next.newestPresentationAnchorID, businessID: next.newestAnchorMessageId)

    if let pending = next.pendingConfirmation, next.pendingActionPresentation == nil {
      let targets: [String]
      let invalid: [String]
      if let correspondence = next.legacyPendingPresentationTargets, correspondence.expected == pending {
        targets = exactTargets(correspondence.targets, sourceRows: sourceRows, projectedRows: next.rows)
        invalid = exactTargets(correspondence.invalidTargets, sourceRows: sourceRows, projectedRows: next.rows)
      } else { switch pending {
      case let .deleteMessage(id), let .revokeMessage(id):
        targets = target(id).map { [$0] } ?? []; invalid = []
      case let .deleteSelected(ids):
        targets = batchTargets(ids, sourceRows: sourceRows, projectedRows: next.rows); invalid = []
      case let .forwardSelected(ids, invalidIDs, _, _):
        targets = batchTargets(ids, sourceRows: sourceRows, projectedRows: next.rows)
        invalid = batchTargets(invalidIDs, sourceRows: sourceRows, projectedRows: next.rows)
      } }
      next.pendingActionPresentation = ChatPendingActionPresentation(
        token: actionToken(pending, targets: targets, invalid: invalid,
                           generation: next.timelinePresentationGeneration),
        owner: owner, timelineGeneration: next.timelinePresentationGeneration,
        expected: pending, targetIDs: targets, invalidTargetIDs: invalid
      )
    } else if next.pendingConfirmation == nil { next.pendingActionPresentation = nil }
    next.legacyPendingPresentationTargets = nil
    return next
  }

  private func exactTargets(_ references: [ChatLegacyPendingPresentationTargets.Reference],
                            sourceRows: [MessageRowState], projectedRows: [MessageRowState]) -> [String] {
    var result = [String]()
    for reference in references {
      let index: Int?
      switch reference {
      case .missing: return []
      case let .sdk(identity):
        index = sourceRows.firstIndex { $0.sourceProvenance.identity?.objectID == identity.objectID } ??
          sourceRows.firstIndex { $0.sourceProvenance.identity.map(identity.matchesVisibleIdentity) == true }
      case let .manual(id, ordinal):
        let indices = sourceRows.indices.filter { sourceRows[$0].sourceProvenance.identity == nil && sourceRows[$0].id == id }
        index = indices.indices.contains(ordinal) ? indices[ordinal] : nil
      }
      guard let index else { return [] }
      result.append(projectedRows[index].uiID)
    }
    return result
  }

  private func batchTargets(_ ids: [String], sourceRows: [MessageRowState],
                            projectedRows: [MessageRowState]) -> [String] {
    // These associated arrays were formed from each actual group's row.id.
    // The selection Set's additional server-alias matching must not expand a
    // valid forward group into rows from the invalid group (or vice versa).
    var indices = Set<Int>()
    for id in ids {
      let matches = sourceRows.indices.filter { sourceRows[$0].uiID == id || sourceRows[$0].id == id }
      guard matches.count == 1, let index = matches.first else { return [] }
      indices.insert(index)
    }
    return sourceRows.indices.filter(indices.contains).map { projectedRows[$0].uiID }
  }

  private func actionToken(_ pending: ChatPendingConfirmation, targets: [String],
                           invalid: [String], generation: Int) -> UUID {
    var parts = [seed.uuidString, owner.loginGeneration.uuidString,
                 owner.occurrenceID.uuidString, String(generation)]
    switch pending {
    case let .deleteMessage(id): parts += ["delete", id]
    case let .revokeMessage(id): parts += ["revoke", id]
    case let .deleteSelected(ids): parts += ["deleteSelected", String(ids.count)] + ids
    case let .forwardSelected(ids, invalidIDs, merged, depth):
      parts += ["forwardSelected", String(merged), String(depth), String(ids.count)] + ids
      parts += [String(invalidIDs.count)] + invalidIDs
    }
    parts += ["targets", String(targets.count)] + targets + ["invalid", String(invalid.count)] + invalid
    let canonical = parts.map { "\($0.utf8.count):\($0)" }.joined()
    let bytes = Array(SHA256.hash(data: Data(canonical.utf8)).prefix(16))
    return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                       bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
  }
}
