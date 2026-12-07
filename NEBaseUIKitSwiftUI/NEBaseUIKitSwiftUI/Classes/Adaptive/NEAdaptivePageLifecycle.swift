// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import OSLog
import SwiftUI

/// An immutable presentation capability. The host's existing registry remains
/// the sole owner of its identity, validity and exact release.
@MainActor
public struct NEAdaptivePresentationSource {
  public let id: UUID
  public let isCurrent: () -> Bool
  public let finish: () -> Void

  public init(id: UUID, isCurrent: @escaping () -> Bool, finish: @escaping () -> Void) {
    self.id = id; self.isCurrent = isCurrent; self.finish = finish
  }
}

@MainActor
public struct NEAdaptivePageSourceActions {
  public let appear: (UUID) -> Void
  public let hide: (UUID) -> Void
  public let capture: (UUID) -> NEAdaptivePresentationSource?

  public init(appear: @escaping (UUID) -> Void, hide: @escaping (UUID) -> Void,
              capture: @escaping (UUID) -> NEAdaptivePresentationSource?) {
    self.appear = appear; self.hide = hide; self.capture = capture
  }
}

private struct NEAdaptivePageSourceActionsKey: EnvironmentKey {
  static var defaultValue: NEAdaptivePageSourceActions? { nil }
}

private struct NEAdaptivePageLifecycleScopeKey: EnvironmentKey {
  static let defaultValue: NEAdaptivePageLifecycleScope? = nil
}

extension EnvironmentValues {
  public internal(set) var neAdaptivePageSourceActions: NEAdaptivePageSourceActions? {
    get { self[NEAdaptivePageSourceActionsKey.self] }
    set { self[NEAdaptivePageSourceActionsKey.self] = newValue }
  }

  public var neAdaptivePageLifecycleScope: NEAdaptivePageLifecycleScope? {
    get { self[NEAdaptivePageLifecycleScopeKey.self] }
    set { self[NEAdaptivePageLifecycleScopeKey.self] = newValue }
  }
}

extension View {
  public func neAdaptivePageSourceActions(_ actions: NEAdaptivePageSourceActions?) -> some View {
    environment(\.neAdaptivePageSourceActions, actions)
  }

  /// Set only the lifecycle scope. Explicitly clear this on child destination
  /// roots while retaining their geometric viewport and page geometry.
  public func neAdaptivePageLifecycleScope(_ scope: NEAdaptivePageLifecycleScope?) -> some View {
    environment(\.neAdaptivePageLifecycleScope, scope)
  }

  /// Bridge existing UI callbacks. Nil scope forwards every native event;
  /// adaptive scope delivers mounted/presented edges. No business cleanup,
  /// navigation, focus or geometry is performed here.
  @MainActor
  public func neAdaptivePageLifecycle(onAppear: @escaping @MainActor () -> Void,
                                      onDisappear: @escaping @MainActor () -> Void) -> some View {
    modifier(NEAdaptivePageLifecycleModifier(onAppear: onAppear, onDisappear: onDisappear))
  }
}

@MainActor
private struct NEAdaptivePageLifecycleModifier: ViewModifier {
  @Environment(\.neAdaptivePageLifecycleScope) private var scope
  let onAppear: @MainActor () -> Void
  let onDisappear: @MainActor () -> Void

  func body(content: Content) -> some View {
    NEAdaptivePageLifecycleObserver(scope: scope, onAppear: onAppear, onDisappear: onDisappear) {
      content
    }
  }
}

@MainActor
private struct NEAdaptivePageLifecycleObserver<Content: View>: View {
  let scope: NEAdaptivePageLifecycleScope?
  let onAppear: @MainActor () -> Void
  let onDisappear: @MainActor () -> Void
  let content: Content
  @State private var runtimeState: NEAdaptivePageLifecycleState
  private static var logger: Logger {
    Logger(subsystem: "com.netease.NEBaseUIKitSwiftUI", category: "AdaptivePageLifecycle")
  }

  init(scope: NEAdaptivePageLifecycleScope?, onAppear: @escaping @MainActor () -> Void,
       onDisappear: @escaping @MainActor () -> Void, @ViewBuilder content: () -> Content) {
    self.scope = scope; self.onAppear = onAppear; self.onDisappear = onDisappear
    self.content = content()
    _runtimeState = State(initialValue: NEAdaptivePageLifecycleState(initialScope: scope))
  }

  var body: some View {
    content
      .onAppear { deliver(.appeared) }
      .onDisappear { deliver(.disappeared) }
      .onChange(of: scope) { newScope in
        // Use the delivered value, never a captured previous environment.
        deliver(.scopeChanged(newScope))
      }
  }

  private func deliver(_ event: NEAdaptivePageLifecycleEvent) {
    var next = runtimeState
    let transition = next.handle(event)
    runtimeState = next
    if let rejection = transition.rejection {
      Self.logger.error("Rejected in-place lifecycle occurrence replacement: accepted=\(rejection.acceptedOccurrenceID.uuidString, privacy: .public) rejected=\(rejection.rejectedOccurrenceID.uuidString, privacy: .public)")
    }
    switch transition.callback {
    case .appear: onAppear()
    case .disappear: onDisappear()
    case nil: break
    }
  }
}
