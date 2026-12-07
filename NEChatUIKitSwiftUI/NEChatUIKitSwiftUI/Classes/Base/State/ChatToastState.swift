// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import Foundation

public struct ChatToastState: Identifiable, Equatable {
  public enum Style: Equatable {
    case info
    case success
    case warning
    case error
  }

  var presentationTarget: ChatToastPresentationTarget?

  public let id: UUID
  public var message: String
  public var style: Style

  public init(id: UUID = UUID(),
              message: String,
              style: Style = .info) {
    self.id = id
    self.message = message
    self.style = style
  }

  public static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.id == rhs.id && lhs.message == rhs.message && lhs.style == rhs.style
  }
}

/// UI provenance only; the original toast remains the sole message authority.
struct ChatToastOrigin: Equatable, Sendable {
  let dialogOccurrenceID: UUID
  let sourceOccurrenceID: UUID
  let continuationEpoch: UUID
}

enum ChatToastPresentationTarget: Equatable, Sendable {
  case window(ChatToastOrigin)
  case sourceCenter(ChatToastOrigin, endsRenameFocus: Bool)

  var origin: ChatToastOrigin {
    switch self {
    case let .window(origin), let .sourceCenter(origin, _): return origin
    }
  }

  var duration: TimeInterval {
    switch self {
    case .window: return 3
    case .sourceCenter: return 2
    }
  }

  var endsRenameFocus: Bool {
    if case let .sourceCenter(_, endsFocus) = self { return endsFocus }
    return false
  }
}
