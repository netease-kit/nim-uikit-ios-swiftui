// Copyright (c) 2026 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be found in
// the LICENSE file.

import NEBaseUIKitSwiftUI
import SwiftUI

/// High-level customer entry for the SwiftUI adaptive shell.
///
/// The host owns only presentation: section roots, the shared detail
/// `NavigationStack`, the rail and the legacy fallback. The app supplies:
/// - section root views;
/// - a destination view for each `NEAdaptiveRoute` id;
/// - the empty detail root;
/// - the legacy tab view and its gate result.
@MainActor
public struct NEAdaptiveHost<Legacy: View>: View {
  @ObservedObject private var coordinator: NEAdaptivePresentationCoordinator
  private let sections: [NEAdaptiveSection]
  private let configuration: NEAdaptiveConfiguration
  private let railStyle: NEAdaptiveRailStyle
  private let generation: UUID
  private let isAdaptiveEnabled: Bool
  private let masterBackground: Color
  private let detailBackground: Color
  private let dividerColor: Color
  private let onLayout: (@MainActor (NEAdaptiveGeometrySnapshot, NEAdaptiveLayoutDecision, UInt64) -> Void)?
  private let emptyDetail: AnyView
  private let destination: (NEAdaptiveRoute) -> AnyView
  private let legacy: Legacy

  public init(coordinator: NEAdaptivePresentationCoordinator,
              sections: [NEAdaptiveSection],
              configuration: NEAdaptiveConfiguration,
              railStyle: NEAdaptiveRailStyle,
              generation: UUID,
              isAdaptiveEnabled: Bool = true,
              masterBackground: Color = .clear,
              detailBackground: Color = .clear,
              dividerColor: Color = .clear,
              onLayout: (@MainActor (NEAdaptiveGeometrySnapshot, NEAdaptiveLayoutDecision, UInt64) -> Void)? = nil,
              @ViewBuilder emptyDetail: () -> some View,
              destination: @escaping (NEAdaptiveRoute) -> AnyView,
              @ViewBuilder legacyNavigation: () -> Legacy) {
    self.coordinator = coordinator
    self.sections = sections
    self.configuration = configuration
    self.railStyle = railStyle
    self.generation = generation
    self.isAdaptiveEnabled = isAdaptiveEnabled
    self.masterBackground = masterBackground
    self.detailBackground = detailBackground
    self.dividerColor = dividerColor
    self.onLayout = onLayout
    self.emptyDetail = AnyView(emptyDetail())
    self.destination = destination
    legacy = legacyNavigation()
  }

  public var body: some View {
    if isAdaptiveEnabled {
      NEAdaptiveGeometryReader { snapshot in
        NEAdaptiveHostView(
          selectedSectionID: Binding(
            get: { coordinator.selectedSectionID },
            set: { coordinator.selectSection($0) }
          ),
          sections: sections,
          configuration: configuration,
          railStyle: railStyle,
          showsDetail: coordinator.showsDetail,
          generation: generation,
          masterBackground: masterBackground,
          detailBackground: detailBackground,
          dividerColor: dividerColor,
          onLayout: onLayout,
          detail: { detail },
          legacyNavigation: { legacy }
        )
      }
    } else {
      legacy
    }
  }

  private var detail: some View {
    NavigationStack(path: Binding(
      get: { coordinator.detailRoutes },
      set: { coordinator.setDetailRoutes($0) }
    )) {
      emptyDetail
        .navigationDestination(for: NEAdaptiveRoute.self) { route in
          destination(route)
            .neAdaptivePageViewport()
            .neAdaptiveNavigationPage(.init(
              isEnabled: true,
              slot: .detail,
              sectionID: coordinator.selectedSectionID,
              generation: generation,
              depth: 1,
              migratesControls: true
            ))
        }
    }
  }
}
