// Copyright (c) 2026 NetEase. All rights reserved.

import SwiftUI
import os

/// The scope selected by the current host. It does not own navigation state.
public struct NEAdaptiveNavigationScope: Equatable, Sendable {
  public var slot: NEAdaptiveSlot
  public var sectionID: String
  public var generation: UUID

  public init(slot: NEAdaptiveSlot, sectionID: String, generation: UUID) {
    self.slot = slot; self.sectionID = sectionID; self.generation = generation
  }
}

/// A render's immutable event payload. Descriptor equality deliberately ignores
/// closures, so it must not also decide whether fresh events reach the rail.
/// This reference is transport identity, never a page's SwiftUI identity.
final class NEAdaptiveNavigationPreferencePayload {
  let descriptor: NEAdaptiveNavigationDescriptor

  init(_ descriptor: NEAdaptiveNavigationDescriptor) { self.descriptor = descriptor }
}

struct NEAdaptiveNavigationPreferenceKey: PreferenceKey {
  static var defaultValue: [NEAdaptiveNavigationPreferencePayload] { [] }

  static func reduce(value: inout [NEAdaptiveNavigationPreferencePayload],
                     nextValue: () -> [NEAdaptiveNavigationPreferencePayload]) {
    value.append(contentsOf: nextValue())
  }
}

private struct NEAdaptiveNavigationContextKey: EnvironmentKey {
  static let defaultValue: NEAdaptiveNavigationContext? = nil
}

private struct NEAdaptiveCustomNavigationActionsKey: EnvironmentKey {
  static var defaultValue: [NEAdaptiveNavigationAction]? { nil }
}

extension EnvironmentValues {
  public var neAdaptiveMigratesNavigationControls: Bool {
    neAdaptiveUsesContainer && neAdaptiveNavigationContext?.isEnabled == true &&
      neAdaptiveNavigationContext?.migratesControls == true &&
      neAdaptiveNavigationContext?.isPresented == true && neAdaptiveViewport?.isPresented == true
  }

  public internal(set) var neAdaptiveNavigationContext: NEAdaptiveNavigationContext? {
    get { self[NEAdaptiveNavigationContextKey.self] }
    set { self[NEAdaptiveNavigationContextKey.self] = newValue }
  }

  var neAdaptiveCustomNavigationActions: [NEAdaptiveNavigationAction]? {
    get { self[NEAdaptiveCustomNavigationActionsKey.self] }
    set { self[NEAdaptiveCustomNavigationActionsKey.self] = newValue }
  }
}

public extension View {
  /// Custom headers publish through the same transport as the common bar.
  func neAdaptiveNavigationDescriptor(_ descriptor: NEAdaptiveNavigationDescriptor?) -> some View {
    preference(key: NEAdaptiveNavigationPreferenceKey.self,
               value: descriptor.map { [NEAdaptiveNavigationPreferencePayload($0)] } ?? [])
  }

  /// Apply inside a NavigationStack to each page root. Clear on independent
  /// sheet/full-screen roots; geometry and lifecycle scopes are unaffected.
  @MainActor
  func neAdaptiveNavigationPage(_ context: NEAdaptiveNavigationContext?) -> some View {
    modifier(NEAdaptiveNavigationPageModifier(context: context))
  }

  /// 用于 `navigationDestination` 里的子页：在父页 context 上 depth+1，并让
  /// 可见性只由子页自身的 mounted 决定。SwiftUI 在被 push 覆盖后会把父页的
  /// `mounted` 投影成 false，如果子页继续继承这个投影，它的导航栏就不会再
  /// 发布侧栏描述，侧栏返回会掉到更外层页面（例如聊天根，直接退成占位）。
  @MainActor
  func neAdaptiveChildNavigationPage() -> some View {
    modifier(NEAdaptiveChildNavigationPageModifier())
  }
}

@MainActor
private struct NEAdaptiveChildNavigationPageModifier: ViewModifier {
  @Environment(\.neAdaptiveNavigationContext) private var parentContext

  func body(content: Content) -> some View {
    var child = parentContext
    child?.depth += 1
    child?.isPresented = true
    return content.neAdaptiveNavigationPage(child)
  }
}

public extension NECommonNavigationBarView {
  /// Describe this bar's opaque custom trailing content, in visual order.
  /// Nil (no modifier) preserves the custom content in its original location.
  /// An explicit empty array means the bar currently has no trailing actions.
  func neAdaptiveCustomNavigationActions(_ actions: [NEAdaptiveNavigationAction]) -> some View {
    environment(\.neAdaptiveCustomNavigationActions, actions)
  }
}

@MainActor
private struct NEAdaptiveNavigationPageModifier: ViewModifier {
  let context: NEAdaptiveNavigationContext?
  @State private var mounted = false

  func body(content: Content) -> some View {
    var effective = context
    effective?.isPresented = mounted && (context?.isPresented ?? false)
    return content
      .environment(\.neAdaptiveNavigationContext, effective)
      .onAppear { mounted = true }
      .onDisappear { mounted = false }
  }
}

// MARK: - Current-window overlays

/// Occurrence identity only. Navigation qualification remains in the existing context.
public struct NECommonWindowOverlayIdentity: Hashable, Sendable {
  public let presentationID: UUID
  public let pageID: UUID
  public let activationID: UUID
  public let kind: String

  public init(presentationID: UUID, pageID: UUID, activationID: UUID, kind: String) {
    self.presentationID = presentationID
    self.pageID = pageID
    self.activationID = activationID
    self.kind = kind
  }
}

private struct NECommonWindowOverlayPresentationKey: EnvironmentKey {
  static let defaultValue: UUID? = nil
}

extension EnvironmentValues {
  public internal(set) var neCommonWindowOverlayPresentationID: UUID? {
    get { self[NECommonWindowOverlayPresentationKey.self] }
    set { self[NECommonWindowOverlayPresentationKey.self] = newValue }
  }
}

/// Fresh transport for one render; this reference is never SwiftUI identity.
final class NECommonWindowOverlayPayload {
  let identity: NECommonWindowOverlayIdentity
  let context: NEAdaptiveNavigationContext
  let makeContent: @MainActor (CGSize) -> AnyView
  let withdraw: @MainActor () -> Void

  init(identity: NECommonWindowOverlayIdentity, context: NEAdaptiveNavigationContext,
       makeContent: @escaping @MainActor (CGSize) -> AnyView,
       withdraw: @escaping @MainActor () -> Void) {
    self.identity = identity; self.context = context
    self.makeContent = makeContent; self.withdraw = withdraw
  }
}

struct NECommonWindowOverlayPreferenceKey: PreferenceKey {
  static var defaultValue: [NECommonWindowOverlayPayload] { [] }
  static func reduce(value: inout [NECommonWindowOverlayPayload],
                     nextValue: () -> [NECommonWindowOverlayPayload]) {
    value.append(contentsOf: nextValue())
  }
}

enum NECommonWindowOverlayResolution {
  case empty
  case selected(NECommonWindowOverlayPayload)
  case conflict
}

enum NECommonWindowOverlayResolver {
  static func resolve(_ payloads: [NECommonWindowOverlayPayload],
                      presentationID: UUID?, scope: NEAdaptiveNavigationScope,
                      size: CGSize) -> NECommonWindowOverlayResolution {
    guard let presentationID, size.width.isFinite, size.height.isFinite,
          size.width > 0, size.height > 0 else { return .empty }
    let eligible = payloads.filter {
      let context = $0.context
      return $0.identity.presentationID == presentationID && context.isEnabled &&
        context.isPresented && context.slot == scope.slot &&
        context.sectionID == scope.sectionID && context.generation == scope.generation
    }
    guard let depth = eligible.map({ $0.context.depth }).max() else { return .empty }
    let deepest = eligible.filter { $0.context.depth == depth }
    guard Set(deepest.map(\.identity)).count == 1 else { return .conflict }
    return deepest.last.map(NECommonWindowOverlayResolution.selected) ?? .empty
  }
}

public extension View {
  /// Pass an existing flow/owner occurrence; nil withdraws current qualification.
  func neCommonWindowOverlayPresentation(_ presentationID: UUID?) -> some View {
    environment(\.neCommonWindowOverlayPresentationID, presentationID)
  }

  @MainActor
  func neCommonWindowOverlay<Overlay: View>(identity: NECommonWindowOverlayIdentity?,
      withdraw: @escaping @MainActor () -> Void,
      @ViewBuilder content: @escaping @MainActor (CGSize) -> Overlay) -> some View {
    modifier(NECommonWindowOverlayProducer(identity: identity, withdraw: withdraw,
      makeContent: { AnyView(content($0)) }))
  }

  /// Install outside the full shell, using its original navigation scope and raw size.
  @MainActor
  func neCommonWindowOverlayHost(presentationID: UUID?,
      navigationScope: NEAdaptiveNavigationScope, size: CGSize) -> some View {
    modifier(NECommonWindowOverlayHostModifier(presentationID: presentationID,
      navigationScope: navigationScope, size: size))
  }
}

@MainActor
private struct NECommonWindowOverlayProducer: ViewModifier {
  @Environment(\.neAdaptiveNavigationContext) private var context
  @Environment(\.neAdaptiveViewport) private var viewport
  @Environment(\.neCommonWindowOverlayPresentationID) private var presentationID
  let identity: NECommonWindowOverlayIdentity?
  let withdraw: @MainActor () -> Void
  let makeContent: @MainActor (CGSize) -> AnyView

  func body(content: Content) -> some View {
    let payload: NECommonWindowOverlayPayload?
    if let identity, let context, context.isEnabled, context.isPresented,
       viewport?.isPresented == true, viewport?.isInteractive == true,
       identity.presentationID == presentationID {
      payload = .init(identity: identity, context: context,
        makeContent: makeContent, withdraw: withdraw)
    } else { payload = nil }
    return content.preference(key: NECommonWindowOverlayPreferenceKey.self,
      value: payload.map { [$0] } ?? [])
  }
}

@MainActor
private struct NECommonWindowOverlayHostModifier: ViewModifier {
  let presentationID: UUID?
  let navigationScope: NEAdaptiveNavigationScope
  let size: CGSize

  func body(content: Content) -> some View {
    content
      .accessibilityElement(children: .contain)
      .overlayPreferenceValue(NECommonWindowOverlayPreferenceKey.self) { payloads in
        switch NECommonWindowOverlayResolver.resolve(payloads,
          presentationID: presentationID, scope: navigationScope, size: size) {
        case .empty:
          EmptyView()
        case let .selected(payload):
          shaped(payload.makeContent(size), size: size)
            .id(payload.identity)
            .onDisappear(perform: payload.withdraw)
        case .conflict:
          // Fail closed. This stable diagnostic view logs once per conflict mount.
          Color.clear.allowsHitTesting(false).accessibilityHidden(true)
            .onAppear {
              Logger(subsystem: "com.netease.NEBaseUIKitSwiftUI", category: "WindowOverlay")
                .error("Conflicting current window overlay occurrences")
            }
        }
      }
  }

  @ViewBuilder
  private func shaped<Content: View>(_ content: Content, size: CGSize) -> some View {
    let base = content
      .frame(width: size.width, height: size.height)
      .accessibilityElement(children: .contain)
      .accessibilityAddTraits(.isModal)
    if let center = NEAdaptiveColumnOverlayCenter.current {
      base.environment(\.neAdaptiveColumnOverlayCenter, center)
    } else {
      base
    }
  }
}
