// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import SwiftUI

private struct NEAdaptiveShellInput: Equatable {
  let snapshot: NEAdaptiveGeometrySnapshot
  let configuration: NEAdaptiveConfiguration
}

private struct NEAdaptiveShellProjection {
  let input: NEAdaptiveShellInput
  let decision: NEAdaptiveLayoutDecision
  let revision: UInt64
}

/// Isolated presentation infrastructure; callers own gate, page/navigation
/// identity and lifecycle. Rail receives shell-local geometry and covers the
/// same root coordinate space, rather than being offset by railFrame twice.
@MainActor
public struct NEAdaptiveShellView<Master: View, Detail: View, Rail: View, LegacyNavigation: View>: View {
  private let snapshot: NEAdaptiveGeometrySnapshot
  private let configuration: NEAdaptiveConfiguration
  private let showsDetail: Bool
  private let sectionCount: Int
  private let navigation: NEAdaptiveNavigationDescriptor?
  private let navigationScope: NEAdaptiveNavigationScope?
  private let isInteractive: Bool
  private let masterBackground: Color
  private let detailBackground: Color
  private let dividerColor: Color
  private let master: Master
  private let detail: Detail
  private let rail: (NEAdaptiveLayoutDecision, NEAdaptiveRailGeometry, NEAdaptiveConfiguration,
                    NEAdaptiveNavigationDescriptor?) -> Rail
  private let legacyNavigation: LegacyNavigation
  private let onLayout: (@MainActor (NEAdaptiveGeometrySnapshot, NEAdaptiveLayoutDecision, UInt64) -> Void)?
  @State private var lastAccepted: NEAdaptiveShellProjection?
  // Column overlays are page-local; the shell only needs their dismiss
  // closures to make the rail's back close one before it pops the page.
  @StateObject private var columnOverlay = NEAdaptiveColumnOverlayCenter()
  @ObservedObject private var pageModal = NECommonPageModalCenter.shared
  private static var overlayScopeID: UUID {
    UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
  }

  public init(snapshot: NEAdaptiveGeometrySnapshot, configuration: NEAdaptiveConfiguration,
              showsDetail: Bool, sectionCount: Int,
              navigation: NEAdaptiveNavigationDescriptor? = nil, isInteractive: Bool = true,
              masterBackground: Color = .clear, detailBackground: Color = .clear,
              dividerColor: Color = .clear,
              onLayout: (@MainActor (NEAdaptiveGeometrySnapshot, NEAdaptiveLayoutDecision, UInt64) -> Void)? = nil,
              @ViewBuilder master: () -> Master, @ViewBuilder detail: () -> Detail,
              @ViewBuilder rail: @escaping (NEAdaptiveLayoutDecision, NEAdaptiveRailGeometry, NEAdaptiveConfiguration) -> Rail,
              @ViewBuilder legacyNavigation: () -> LegacyNavigation) {
    self.snapshot = snapshot; self.configuration = configuration; self.showsDetail = showsDetail
    self.sectionCount = sectionCount; self.navigation = navigation; self.isInteractive = isInteractive
    navigationScope = nil
    self.masterBackground = masterBackground; self.detailBackground = detailBackground
    self.dividerColor = dividerColor; self.onLayout = onLayout
    self.master = master(); self.detail = detail()
    self.rail = { decision, geometry, configuration, _ in rail(decision, geometry, configuration) }
    self.legacyNavigation = legacyNavigation()
  }

  /// Resolves page preferences during the current render. The fourth rail
  /// argument is the selected descriptor, including its current event closures.
  /// This path has no competing explicit navigation descriptor.
  public init(snapshot: NEAdaptiveGeometrySnapshot, configuration: NEAdaptiveConfiguration,
              showsDetail: Bool, sectionCount: Int, navigationScope: NEAdaptiveNavigationScope,
              isInteractive: Bool = true,
              masterBackground: Color = .clear, detailBackground: Color = .clear,
              dividerColor: Color = .clear,
              onLayout: (@MainActor (NEAdaptiveGeometrySnapshot, NEAdaptiveLayoutDecision, UInt64) -> Void)? = nil,
              @ViewBuilder master: () -> Master, @ViewBuilder detail: () -> Detail,
              @ViewBuilder rail: @escaping (NEAdaptiveLayoutDecision, NEAdaptiveRailGeometry,
                                            NEAdaptiveConfiguration, NEAdaptiveNavigationDescriptor?) -> Rail,
              @ViewBuilder legacyNavigation: () -> LegacyNavigation) {
    self.snapshot = snapshot; self.configuration = configuration; self.showsDetail = showsDetail
    self.sectionCount = sectionCount; navigation = nil; self.navigationScope = navigationScope
    self.isInteractive = isInteractive
    self.masterBackground = masterBackground; self.detailBackground = detailBackground
    self.dividerColor = dividerColor; self.onLayout = onLayout
    self.master = master(); self.detail = detail(); self.rail = rail
    self.legacyNavigation = legacyNavigation()
  }

  public var body: some View {
    let input = NEAdaptiveShellInput(snapshot: snapshot, configuration: configuration)
    let projection = project(input)
    let decision = projection?.decision ?? .empty(.invalidInput)
    let source = projection?.input.snapshot ?? snapshot
    let revision = projection?.revision ?? 0
    let valid = projection != nil
    let paired = decision.isPaired
    let masterShown = valid && (paired || !showsDetail)
    let detailShown = valid && (paired || showsDetail)
    let contentDirection: LayoutDirection = source.layoutDirection == .rightToLeft ? .rightToLeft : .leftToRight
    let activeNavigation = navigation.flatMap {
      $0.context.isEnabled && $0.context.isPresented && $0.context.migratesControls && !$0.isPlaceholder ? $0 : nil
    }
    ZStack(alignment: .topLeading) {
      topGaps(decision, configuration: projection?.input.configuration ?? configuration)
      NEAdaptiveShellLayout(decision: decision) {
        slot(master, viewport: viewport(.master, decision: decision, snapshot: source,
          revision: revision, presented: masterShown), direction: contentDirection)
        slot(detail, viewport: viewport(.detail, decision: decision, snapshot: source,
          revision: revision, presented: detailShown), direction: contentDirection)
      }
      .environment(\.layoutDirection, .leftToRight)
      if paired {
        dividerColor.frame(width: decision.dividerFrame.width, height: decision.dividerFrame.height)
          .position(x: decision.dividerFrame.midX, y: decision.dividerFrame.midY)
          .allowsHitTesting(false).accessibilityHidden(true)
      }
      if navigationScope == nil {
        railContent(navigation: activeNavigation, projection: projection, decision: decision,
                    source: source, direction: contentDirection)
      }
      legacyNavigation
        .frame(width: decision.fallbackTabFrame.width, height: decision.fallbackTabFrame.height)
        .position(x: decision.fallbackTabFrame.midX, y: decision.fallbackTabFrame.midY)
        .environment(\.layoutDirection, contentDirection)
        .opacity(valid && decision.isLegacy ? 1 : 0)
        .allowsHitTesting(valid && decision.isLegacy && isInteractive)
        .accessibilityHidden(!valid || !decision.isLegacy)
    }
    .environment(\.neAdaptiveColumnOverlayCenter, columnOverlay)
    .onAppear { NEAdaptiveColumnOverlayCenter.current = columnOverlay }
    .onDisappear {
      if NEAdaptiveColumnOverlayCenter.current === columnOverlay {
        NEAdaptiveColumnOverlayCenter.current = nil
      }
    }
    .frame(width: finiteSize(source.size.width), height: finiteSize(source.size.height))
    .overlayPreferenceValue(NEAdaptiveNavigationPreferenceKey.self) { payloads in
      if let scope = navigationScope {
        let selected = NEAdaptiveNavigationResolver.resolve(payloads.map(\.descriptor), slot: scope.slot,
          sectionID: scope.sectionID, generation: scope.generation)
        railContent(navigation: selected, projection: projection, decision: decision,
                    source: source, direction: contentDirection)
      }
    }
    // Parent presentation is physical. Each slot restores the content language.
    .environment(\.layoutDirection, .leftToRight)
    .environment(\.neAdaptiveUsesContainer, valid && !decision.isLegacy)
    .onAppear { accept(input) }
    .onChange(of: input) { accept($0) }
  }

  private func railContent(navigation: NEAdaptiveNavigationDescriptor?,
                           projection: NEAdaptiveShellProjection?, decision: NEAdaptiveLayoutDecision,
                           source: NEAdaptiveGeometrySnapshot, direction: LayoutDirection) -> some View {
    let acceptedConfiguration = projection?.input.configuration ?? configuration
    let effectiveNavigation = columnOverlayNavigation(navigation)
    let geometry = NEAdaptiveLayoutPolicy.resolveRail(snapshot: source,
      configuration: acceptedConfiguration, decision: decision,
      showsBack: effectiveNavigation?.back != nil, actionCount: effectiveNavigation?.actions.count ?? 0,
      sectionCount: sectionCount)
    return rail(decision, geometry, acceptedConfiguration, effectiveNavigation)
      .frame(width: finiteSize(source.size.width), height: finiteSize(source.size.height))
      .environment(\.layoutDirection, direction)
      .opacity(projection != nil && !decision.isLegacy ? 1 : 0)
      .allowsHitTesting(projection != nil && !decision.isLegacy && isInteractive)
      .accessibilityHidden(projection == nil || decision.isLegacy)
  }

  /// While a column overlay is open the rail belongs to it: back dismisses the
  /// overlay only, and its trailing action replaces the page's (Swift mirrors
  /// the overlay page's `id.sureButton` into the rail).
  private func columnOverlayNavigation(_ navigation: NEAdaptiveNavigationDescriptor?)
    -> NEAdaptiveNavigationDescriptor? {
    // 页面内自定义弹层（聊天更多动作面板、性别选择、AI 绑定确认等）没有列覆盖
    // 注册；此时 rail 返回应先收起弹层，并且暂时不暴露底层页面动作。
    if columnOverlay.top == nil, pageModal.isActive {
      let label = NECommonNavigationAction(id: "page-modal-back", title: "")
      let back = NEAdaptiveNavigationAction(label: label,
        accessibilityLabel: NEBaseUIKitSwiftUIBundle.localized("common_back", fallback: "Back"),
        perform: { [weak pageModal] in
          pageModal?.dismissFromOutside()
        })
      var descriptor = navigation ?? NEAdaptiveNavigationDescriptor(
        ownerID: "adaptive-page-modal", context: .init(generation: Self.overlayScopeID), title: "")
      descriptor.back = back
      descriptor.actions = []
      return descriptor
    }
    guard let overlay = columnOverlay.top else { return navigation }
    let label = navigation?.back?.label ?? NECommonNavigationAction(id: "overlay-back", title: "")
    let back = NEAdaptiveNavigationAction(label: label,
      accessibilityLabel: navigation?.back?.accessibilityLabel
        ?? NEBaseUIKitSwiftUIBundle.localized("common_back", fallback: "Back"),
      perform: { [weak columnOverlay] in columnOverlay?.dismissTop() })
    var descriptor = navigation ?? NEAdaptiveNavigationDescriptor(
      ownerID: "adaptive-column-overlay",
      context: .init(generation: Self.overlayScopeID), title: "")
    descriptor.back = back
    descriptor.actions = overlay.railAction.map { [$0] } ?? []
    return descriptor
  }

  private func slot<Content: View>(_ content: Content, viewport: NEAdaptiveViewport,
                                   direction: LayoutDirection) -> some View {
    content
      .environment(\.layoutDirection, direction)
      .neAdaptiveViewport(viewport)
      .frame(width: viewport.localBounds.width, height: viewport.localBounds.height)
      .opacity(viewport.isPresented ? 1 : 0)
      .allowsHitTesting(viewport.isInteractive)
      .disabled(!viewport.isInteractive)
      .accessibilityHidden(!viewport.isPresented)
      .clipped()
  }

  private func viewport(_ slot: NEAdaptiveSlot, decision: NEAdaptiveLayoutDecision,
                         snapshot: NEAdaptiveGeometrySnapshot, revision: UInt64,
                         presented: Bool) -> NEAdaptiveViewport {
    NEAdaptiveViewport(slot: slot, frameInShell: slot == .master ? decision.masterFrame : decision.detailFrame,
      contentInsets: .init(bottom: decision.isLegacy ? 0 : snapshot.safeAreaInsets.bottom),
      isPresented: presented, isInteractive: presented && isInteractive, revision: revision)
  }

  private func project(_ input: NEAdaptiveShellInput) -> NEAdaptiveShellProjection? {
    if let lastAccepted, lastAccepted.input == input { return lastAccepted }
    let decision = NEAdaptiveLayoutPolicy.resolve(snapshot: input.snapshot, configuration: input.configuration)
    // A valid tiny-window legacy projection has a positive content width. Empty
    // invalid/transient decisions keep the entire previous pair and its config.
    guard decision.fallback != .invalidInput, decision.contentFrame.width > 0,
          decision.contentFrame.height.isFinite else { return lastAccepted }
    return NEAdaptiveShellProjection(input: input, decision: decision, revision: (lastAccepted?.revision ?? 0) &+ 1)
  }

  private func accept(_ input: NEAdaptiveShellInput) {
    guard let next = project(input), next.input == input,
          lastAccepted?.input != next.input else { return }
    lastAccepted = next
    onLayout?(next.input.snapshot, next.decision, next.revision)
  }

  private func finiteSize(_ value: CGFloat) -> CGFloat { value.isFinite && value >= 0 ? value : 0 }

  @ViewBuilder private func topGaps(_ d: NEAdaptiveLayoutDecision, configuration: NEAdaptiveConfiguration) -> some View {
    if !d.isLegacy {
      let gap = max(0, d.contentFrame.minY)
      let masterWidth = min(max(0, d.policyMasterWidth), d.contentFrame.width)
      masterBackground.frame(width: masterWidth, height: gap)
        .position(x: d.contentFrame.minX + masterWidth / 2, y: gap / 2)
      let detailX = d.contentFrame.minX + masterWidth + configuration.dividerWidth
      let detailWidth = max(0, d.contentFrame.width - masterWidth - configuration.dividerWidth)
      detailBackground.frame(width: detailWidth, height: gap)
        .position(x: detailX + detailWidth / 2, y: gap / 2)
    }
  }
}
