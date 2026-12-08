// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import Foundation

/// A page's UI presentation occurrence. Keep this identifier stable until the
/// page's owning modifier is removed. Geometry and business ownership are not
/// lifecycle inputs.
public struct NEAdaptivePageLifecycleScope: Equatable, Sendable {
  public let occurrenceID: UUID
  public let isPresented: Bool

  public init(occurrenceID: UUID, isPresented: Bool) {
    self.occurrenceID = occurrenceID; self.isPresented = isPresented
  }
}

enum NEAdaptivePageLifecycleEvent: Equatable, Sendable {
  case appeared
  case disappeared
  case scopeChanged(NEAdaptivePageLifecycleScope?)
}

enum NEAdaptivePageLifecycleCallback: Equatable, Sendable {
  case appear, disappear
}

struct NEAdaptivePageLifecycleRejection: Equatable, Sendable {
  let acceptedOccurrenceID: UUID
  let rejectedOccurrenceID: UUID
}

struct NEAdaptivePageLifecycleTransition: Equatable, Sendable {
  let callback: NEAdaptivePageLifecycleCallback?
  let rejection: NEAdaptivePageLifecycleRejection?

  static let none = Self(callback: nil, rejection: nil)
}

/// Single scope authority for a modifier occurrence. Native events use this
/// stored scope; they never overwrite it with a captured environment snapshot.
struct NEAdaptivePageLifecycleState: Equatable, Sendable {
  private(set) var scope: NEAdaptivePageLifecycleScope?
  // Identity fence for this modifier's lifetime, including temporary nil
  // legacy scope. This is validation metadata, not another presentation scope.
  private(set) var acceptedOccurrenceID: UUID?
  private(set) var isMounted = false
  private(set) var lastDeliveredPresentation = false

  init(initialScope: NEAdaptivePageLifecycleScope?) {
    scope = initialScope
    acceptedOccurrenceID = initialScope?.occurrenceID
  }

  mutating func handle(_ event: NEAdaptivePageLifecycleEvent) -> NEAdaptivePageLifecycleTransition {
    switch event {
    case .appeared:
      isMounted = true
      if scope == nil {
        lastDeliveredPresentation = true
        return .init(callback: .appear, rejection: nil)
      }
    case .disappeared:
      isMounted = false
      if scope == nil {
        lastDeliveredPresentation = false
        return .init(callback: .disappear, rejection: nil)
      }
    case let .scopeChanged(newScope):
      if let acceptedOccurrenceID, let candidate = newScope,
         acceptedOccurrenceID != candidate.occurrenceID {
        return .init(callback: nil, rejection: .init(acceptedOccurrenceID: acceptedOccurrenceID,
          rejectedOccurrenceID: candidate.occurrenceID))
      }
      if let newScope { acceptedOccurrenceID = newScope.occurrenceID }
      scope = newScope
    }
    let presented = isMounted && (scope?.isPresented ?? true)
    guard presented != lastDeliveredPresentation else { return .none }
    // Commit before the caller executes the callback, including reentrant UI.
    lastDeliveredPresentation = presented
    return .init(callback: presented ? .appear : .disappear, rejection: nil)
  }
}
