// Copyright (c) 2026 NetEase. All rights reserved.

import SwiftUI

/// Optional page presentation consumer. Business selection and data stay in the
/// existing model; a configured consumer never falls back to local navigation.
@MainActor
public struct ConversationPresentationActions {
  public let openChat: (ConversationRouteContext) -> Void
  public let openSearch: () -> Void
  public let openAction: ((ConversationAction) -> Void)?
  public let ownedSearchOverride: (() -> Void)?
  public let ownedActionOverride: ((ConversationAction) -> Void)?
  public let beginSelection: (() -> ConversationSearchSelectionAttempt?)?

  public init(openChat: @escaping (ConversationRouteContext) -> Void,
              openSearch: @escaping () -> Void) {
    self.init(openChat: openChat, openSearch: openSearch, openAction: nil)
  }

  public init(openChat: @escaping (ConversationRouteContext) -> Void,
              openSearch: @escaping () -> Void,
              openAction: ((ConversationAction) -> Void)?) {
    self.init(openChat: openChat, openSearch: openSearch, openAction: openAction,
              ownedSearchOverride: nil)
  }

  public init(openChat: @escaping (ConversationRouteContext) -> Void,
              openSearch: @escaping () -> Void,
              openAction: ((ConversationAction) -> Void)?,
              ownedSearchOverride: (() -> Void)?) {
    self.init(openChat: openChat, openSearch: openSearch,
              openAction: openAction, ownedSearchOverride: ownedSearchOverride, ownedActionOverride: nil)
  }

  public init(openChat: @escaping (ConversationRouteContext) -> Void,
              openSearch: @escaping () -> Void,
              openAction: ((ConversationAction) -> Void)?,
              ownedSearchOverride: (() -> Void)?,
              ownedActionOverride: ((ConversationAction) -> Void)?) {
    self.init(openChat: openChat, openSearch: openSearch,
              openAction: openAction, ownedSearchOverride: ownedSearchOverride,
              ownedActionOverride: ownedActionOverride, beginSelection: nil)
  }

  public init(openChat: @escaping (ConversationRouteContext) -> Void,
              openSearch: @escaping () -> Void,
              openAction: ((ConversationAction) -> Void)?,
              ownedSearchOverride: (() -> Void)?,
              ownedActionOverride: ((ConversationAction) -> Void)?,
              beginSelection: (() -> ConversationSearchSelectionAttempt?)?) {
    self.openChat = openChat
    self.openSearch = openSearch
    self.openAction = openAction
    self.ownedSearchOverride = ownedSearchOverride
    self.ownedActionOverride = ownedActionOverride
    self.beginSelection = beginSelection
  }
}

private struct ConversationPresentationActionsKey: EnvironmentKey {
  static var defaultValue: ConversationPresentationActions? { nil }
}

extension EnvironmentValues {
  var conversationPresentationActions: ConversationPresentationActions? {
    get { self[ConversationPresentationActionsKey.self] }
    set { self[ConversationPresentationActionsKey.self] = newValue }
  }
}

public extension ConversationListView {
  @MainActor
  func conversationPresentationActions(_ actions: ConversationPresentationActions?) -> some View {
    environment(\.conversationPresentationActions, actions)
  }
}
