// Copyright (c) 2026 NetEase. All rights reserved.

import Foundation

/// Identity belongs to a page occurrence and login presentation generation,
/// never to the current width, layout mode or a message anchor.
public struct NEAdaptiveNavigationContext: Equatable, Sendable {
  public var isEnabled: Bool
  public var slot: NEAdaptiveSlot
  public var sectionID: String
  public var generation: UUID
  public var depth: Int
  public var migratesControls: Bool
  public var isPresented: Bool

  public init(isEnabled: Bool = false, slot: NEAdaptiveSlot = .master,
              sectionID: String = "", generation: UUID, depth: Int = 0,
              migratesControls: Bool = false, isPresented: Bool = true) {
    self.isEnabled = isEnabled
    self.slot = slot
    self.sectionID = sectionID
    self.generation = generation
    self.depth = depth
    self.migratesControls = migratesControls
    self.isPresented = isPresented
  }
}

public struct NEAdaptiveNavigationAction {
  public var label: NECommonNavigationAction
  public var badge: String?
  public var isEnabled: Bool
  public var accessibilityLabel: String
  public var perform: @MainActor () -> Void
  public var id: String { label.id }

  public init(label: NECommonNavigationAction, badge: String? = nil,
              isEnabled: Bool = true, accessibilityLabel: String? = nil,
              perform: @escaping @MainActor () -> Void) {
    self.label = label
    self.badge = badge
    self.isEnabled = isEnabled
    self.accessibilityLabel = accessibilityLabel ?? label.title
    self.perform = perform
  }
}

/// Events stay with their originating page. Equality only compares presentation
/// values; consumers must execute the currently resolved descriptor's event.
public struct NEAdaptiveNavigationDescriptor: Equatable {
  public var ownerID: String
  public var context: NEAdaptiveNavigationContext
  public var title: String
  public var back: NEAdaptiveNavigationAction?
  public var actions: [NEAdaptiveNavigationAction]
  public var isPlaceholder: Bool

  public init(ownerID: String, context: NEAdaptiveNavigationContext, title: String,
              back: NEAdaptiveNavigationAction? = nil,
              actions: [NEAdaptiveNavigationAction] = [], isPlaceholder: Bool = false) {
    self.ownerID = ownerID
    self.context = context
    self.title = title
    self.back = back
    self.actions = actions
    self.isPlaceholder = isPlaceholder
  }

  public static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.ownerID == rhs.ownerID && lhs.context == rhs.context && lhs.title == rhs.title &&
      equalAction(lhs.back, rhs.back) && lhs.actions.count == rhs.actions.count &&
      zip(lhs.actions, rhs.actions).allSatisfy { equalAction($0, $1) } &&
      lhs.isPlaceholder == rhs.isPlaceholder
  }

  private static func equalAction(_ lhs: NEAdaptiveNavigationAction?,
                                  _ rhs: NEAdaptiveNavigationAction?) -> Bool {
    switch (lhs, rhs) {
    case (nil, nil): return true
    case let (lhs?, rhs?):
      return lhs.label == rhs.label && lhs.badge == rhs.badge &&
        lhs.isEnabled == rhs.isEnabled && lhs.accessibilityLabel == rhs.accessibilityLabel
    default: return false
    }
  }
}

public enum NEAdaptiveNavigationResolver {
  /// Preference order breaks ties at the same depth. Stale/hidden pages and
  /// descriptors from a previous login or section can never supply rail events.
  public static func resolve(_ descriptors: [NEAdaptiveNavigationDescriptor],
                             slot: NEAdaptiveSlot, sectionID: String,
                             generation: UUID) -> NEAdaptiveNavigationDescriptor? {
    var result: NEAdaptiveNavigationDescriptor?
    for descriptor in descriptors {
      let context = descriptor.context
      guard context.isEnabled, context.migratesControls, context.isPresented,
            context.slot == slot, context.sectionID == sectionID,
            context.generation == generation, !descriptor.isPlaceholder else { continue }
      if let current = result, current.context.depth > context.depth { continue }
      result = descriptor
    }
    return result
  }
}

/// Matches Swift UIKit's trailing parenthesized count presentation while
/// retaining the original full title for accessibility.
public struct NEAdaptiveActionTitle: Equatable, Sendable {
  public let text: String
  public let badge: String?

  public init(_ title: String) {
    let pattern = #"^(.+?)\s*[（(]\s*(\d+)\s*[)）]\s*$"#
    guard let regex = try? NSRegularExpression(pattern: pattern),
          let match = regex.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)),
          let textRange = Range(match.range(at: 1), in: title),
          let badgeRange = Range(match.range(at: 2), in: title) else {
      text = title
      badge = nil
      return
    }
    text = String(title[textRange]).trimmingCharacters(in: .whitespacesAndNewlines)
    badge = String(title[badgeRange])
  }
}
