// Copyright (c) 2026 NetEase. All rights reserved.

/// A read-only projection of one chat's existing presentation state.
public struct ChatPresentationViewStatus: Equatable, Sendable {
  public let owner: ChatPresentationOwner
  public let contentMounted: Bool
  public let hasPendingLocalRoute: Bool
  public let hasPushedRoute: Bool
  public let hasMediaCover: Bool
  public let hasLocalDialogOrSheet: Bool
  public let hasNativeBoundary: Bool
  public let hasBlockingInteraction: Bool

  public init(owner: ChatPresentationOwner, contentMounted: Bool,
              hasPendingLocalRoute: Bool, hasPushedRoute: Bool,
              hasMediaCover: Bool, hasLocalDialogOrSheet: Bool,
              hasNativeBoundary: Bool, hasBlockingInteraction: Bool) {
    self.owner = owner
    self.contentMounted = contentMounted
    self.hasPendingLocalRoute = hasPendingLocalRoute
    self.hasPushedRoute = hasPushedRoute
    self.hasMediaCover = hasMediaCover
    self.hasLocalDialogOrSheet = hasLocalDialogOrSheet
    self.hasNativeBoundary = hasNativeBoundary
    self.hasBlockingInteraction = hasBlockingInteraction
  }

  /// Navigation state is independent of the timeline's current appearance.
  public var isAtRoot: Bool {
    !hasPendingLocalRoute && !hasPushedRoute && !hasMediaCover &&
      !hasLocalDialogOrSheet && !hasNativeBoundary && !hasBlockingInteraction
  }
}
