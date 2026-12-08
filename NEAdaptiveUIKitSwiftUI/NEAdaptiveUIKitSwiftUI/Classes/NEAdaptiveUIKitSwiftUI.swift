// Copyright (c) 2026 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be found in
// the LICENSE file.

@_exported import NEBaseUIKitSwiftUI
import SwiftUI

/// A section root plus its rail item. Root views stay mounted while the
/// section is not selected, matching the shared-detail shell contract.
@MainActor
public struct NEAdaptiveSection: Identifiable {
  public let id: String
  public let rail: NEAdaptiveRailSection
  public let content: AnyView

  public init(id: String,
              title: String,
              icon: NECommonNavigationIconResource,
              selectedIcon: NECommonNavigationIconResource? = nil,
              badge: String? = nil,
              accessibilityIdentifier: String? = nil,
              @ViewBuilder content: () -> some View) {
    self.init(
      rail: NEAdaptiveRailSection(
        id: id,
        title: title,
        icon: icon,
        selectedIcon: selectedIcon,
        badge: badge,
        accessibilityIdentifier: accessibilityIdentifier ?? "id.adaptive.section.\(id)"
      ),
      content: content
    )
  }

  public init(rail: NEAdaptiveRailSection, @ViewBuilder content: () -> some View) {
    id = rail.id
    self.rail = rail
    self.content = AnyView(content())
  }
}

/// Presentation host for the SwiftUI adaptive shell. It owns only the
/// master/detail/rail layout; section selection, detail routing and source
/// ownership remain with the host application (inject `detail`).
///
/// This is intentionally a thin composition of the public primitives in
/// `NEBaseUIKitSwiftUI`; it does not subscribe to SDK data or own chat state.
@MainActor
public struct NEAdaptiveHostView<Detail: View, Legacy: View>: View {
  @Binding private var selectedSectionID: String
  private let sections: [NEAdaptiveSection]
  private let configuration: NEAdaptiveConfiguration
  private let railStyle: NEAdaptiveRailStyle
  private let showsDetail: Bool
  private let generation: UUID
  private let isInteractive: Bool
  private let masterBackground: Color
  private let detailBackground: Color
  private let dividerColor: Color
  private let onLayout: (@MainActor (NEAdaptiveGeometrySnapshot, NEAdaptiveLayoutDecision, UInt64) -> Void)?
  private let detail: Detail
  private let legacy: Legacy

  public init(selectedSectionID: Binding<String>,
              sections: [NEAdaptiveSection],
              configuration: NEAdaptiveConfiguration,
              railStyle: NEAdaptiveRailStyle,
              showsDetail: Bool,
              generation: UUID,
              isInteractive: Bool = true,
              masterBackground: Color = .clear,
              detailBackground: Color = .clear,
              dividerColor: Color = .clear,
              onLayout: (@MainActor (NEAdaptiveGeometrySnapshot, NEAdaptiveLayoutDecision, UInt64) -> Void)? = nil,
              @ViewBuilder detail: () -> Detail,
              @ViewBuilder legacyNavigation: () -> Legacy) {
    _selectedSectionID = selectedSectionID
    self.sections = sections
    self.configuration = configuration
    self.railStyle = railStyle
    self.showsDetail = showsDetail
    self.generation = generation
    self.isInteractive = isInteractive
    self.masterBackground = masterBackground
    self.detailBackground = detailBackground
    self.dividerColor = dividerColor
    self.onLayout = onLayout
    self.detail = detail()
    legacy = legacyNavigation()
  }

  private var resolvedSectionID: String {
    if sections.contains(where: { $0.id == selectedSectionID }) {
      return selectedSectionID
    }
    return sections.first?.id ?? ""
  }

  public var body: some View {
    NEAdaptiveGeometryReader { snapshot in
      NEAdaptiveShellView(
        snapshot: snapshot,
        configuration: configuration,
        showsDetail: showsDetail,
        sectionCount: max(sections.count, 1),
        navigationScope: .init(slot: .detail, sectionID: resolvedSectionID,
                               generation: generation),
        isInteractive: isInteractive,
        masterBackground: masterBackground,
        detailBackground: detailBackground,
        dividerColor: dividerColor,
        onLayout: onLayout,
        master: { master },
        detail: { detail },
        rail: { decision, geometry, config, navigation in
          NEAdaptiveRailView(
            geometry: geometry,
            railFrame: decision.railFrame,
            configuration: config,
            style: railStyle,
            sections: sections.map(\.rail),
            selectedSectionID: resolvedSectionID,
            navigation: navigation,
            showsSections: decision.isPaired || !showsDetail,
            onSelectSection: { selectedSectionID = $0 }
          )
        },
        legacyNavigation: { legacy }
      )
    }
  }

  private var master: some View {
    ZStack {
      ForEach(sections) { section in
        section.content
          .opacity(section.id == resolvedSectionID ? 1 : 0)
          .allowsHitTesting(section.id == resolvedSectionID)
          .accessibilityHidden(section.id != resolvedSectionID)
      }
    }
  }
}
