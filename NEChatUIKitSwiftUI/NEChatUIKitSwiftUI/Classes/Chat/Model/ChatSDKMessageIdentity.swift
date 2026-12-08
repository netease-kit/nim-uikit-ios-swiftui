// Copyright (c) 2026 NetEase. All rights reserved.

import Foundation
import NIMSDK

/// SDK identity domains must not collide when their raw strings happen to match.
enum ChatSDKMessageAlias: Hashable {
  case client(String)
  case server(String)
}

/// A value snapshot only. It neither retains SDK messages nor owns pending cues.
/// Callers keep the original SDK objects alive while comparing object tokens.
struct ChatSDKMessageIdentity: Equatable {
  /// Original SDK value for nil-only source contracts such as external top
  /// removal. It does not participate in valid aliases or UI identity.
  let sourceClientID: String?
  let clientID: String?
  let serverID: String?
  let objectID: ObjectIdentifier

  init(message: V2NIMMessage) {
    sourceClientID = message.messageClientId
    clientID = message.messageClientId.flatMap { $0.isEmpty ? nil : $0 }
    serverID = message.messageServerId.flatMap { $0.isEmpty || $0 == "0" ? nil : $0 }
    objectID = ObjectIdentifier(message)
  }

  static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.clientID == rhs.clientID && lhs.serverID == rhs.serverID && lhs.objectID == rhs.objectID
  }

  var stableAliases: Set<ChatSDKMessageAlias> {
    var result = Set<ChatSDKMessageAlias>()
    if let clientID { result.insert(.client(clientID)) }
    if let serverID { result.insert(.server(serverID)) }
    return result
  }

  /// Matches UIKit's visible-message check, including its object-identity fallback.
  /// Object identity must not be used to deduplicate an unidentified cue array.
  func matchesVisibleIdentity(_ other: ChatSDKMessageIdentity) -> Bool {
    objectID == other.objectID || !stableAliases.isDisjoint(with: other.stableAliases)
  }

  func presentationID(occurrenceID: UUID) -> String {
    let domain: String
    let value: String
    if let clientID {
      domain = "client"
      value = clientID
    } else if let serverID {
      domain = "server"
      value = serverID
    } else {
      domain = "object"
      value = String(describing: objectID)
    }
    return "chat-ui:\(occurrenceID.uuidString):\(domain):\(Data(value.utf8).base64EncodedString())"
  }
}

/// Non-render correspondence is deliberately absent from row value equality.
/// A manual row and the same mapped row must remain equal before UI projection.
struct ChatMessageSourceProvenance: Equatable {
  let identity: ChatSDKMessageIdentity?

  init(identity: ChatSDKMessageIdentity? = nil) { self.identity = identity }

  static func == (_: Self, _: Self) -> Bool { true }
}

/// A deterministic equality key, rather than non-transitive alias intersection.
enum ChatReplyTargetEqualityKey: Equatable {
  case presentation(String)
  case client(String)
  case server(String)
  case object(ObjectIdentifier)

  init(message: V2NIMMessage, presentationIdentity: String?) {
    if let presentationIdentity {
      self = .presentation(presentationIdentity)
      return
    }
    let identity = ChatSDKMessageIdentity(message: message)
    if let clientID = identity.clientID {
      self = .client(clientID)
    } else if let serverID = identity.serverID {
      self = .server(serverID)
    } else {
      self = .object(identity.objectID)
    }
  }
}

enum ChatExactMessageBridge {
  static func missingClientError() -> NSError {
    NSError(
      domain: NEChatUIKitSwiftUIConstants.moduleName,
      code: -1,
      userInfo: [NSLocalizedDescriptionKey: NEChatUIKitSwiftUIBundle.localized("chat_message_not_found", value: "Message not found")]
    )
  }
}
