// Copyright (c) 2026 NetEase. All rights reserved.

import SwiftUI

/// One row-selection occurrence, captured before the existing async validation.
@MainActor
public struct ConversationSearchSelectionAttempt {
  public let isCurrent: () -> Bool
  public let open: (ConversationRouteContext) -> Void
  public let finish: () -> Void

  public init(isCurrent: @escaping () -> Bool,
              open: @escaping (ConversationRouteContext) -> Void,
              finish: @escaping () -> Void) {
    self.isCurrent = isCurrent
    self.open = open
    self.finish = finish
  }
}

@MainActor
public struct ConversationSearchPresentationActions {
  public let close: () -> Void
  public let beginSelection: () -> ConversationSearchSelectionAttempt?

  public init(close: @escaping () -> Void,
              beginSelection: @escaping () -> ConversationSearchSelectionAttempt?) {
    self.close = close
    self.beginSelection = beginSelection
  }
}

private struct ConversationSearchPresentationActionsKey: EnvironmentKey {
  static var defaultValue: ConversationSearchPresentationActions? { nil }
}

extension EnvironmentValues {
  var conversationSearchPresentationActions: ConversationSearchPresentationActions? {
    get { self[ConversationSearchPresentationActionsKey.self] }
    set { self[ConversationSearchPresentationActionsKey.self] = newValue }
  }
}

public extension ConversationSearchView {
  @MainActor
  func conversationSearchPresentationActions(_ actions: ConversationSearchPresentationActions?) -> some View {
    environment(\.conversationSearchPresentationActions, actions)
  }
}
