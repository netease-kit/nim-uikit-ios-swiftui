// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import SwiftUI

/// Geometry for a page inside its native NavigationStack. The complete slot
/// viewport remains unchanged while the native keyboard proposal can shrink
/// this page's visible height.
public struct NEAdaptivePageGeometry: Equatable, Sendable {
  public let visibleSize: CGSize
  public let effectiveContentInsets: NEAdaptiveInsets
}

private struct NEAdaptivePageGeometryKey: EnvironmentKey {
  static let defaultValue: NEAdaptivePageGeometry? = nil
}

private struct NEAdaptiveContainerKey: EnvironmentKey {
  static let defaultValue = false
}

extension EnvironmentValues {
  public internal(set) var neAdaptiveUsesContainer: Bool {
    get { self[NEAdaptiveContainerKey.self] }
    set { self[NEAdaptiveContainerKey.self] = newValue }
  }

  /// Only consumers that explicitly own manual content inset budgeting use
  /// effectiveContentInsets; this does not add padding by itself.
  public var neAdaptivePageGeometry: NEAdaptivePageGeometry? {
    get { self[NEAdaptivePageGeometryKey.self] }
    set { self[NEAdaptivePageGeometryKey.self] = newValue }
  }
}

extension View {
  /// Apply to each NavigationStack content root, inside the stack. The native
  /// keyboard proposal remains active; container safe-area budgeting is local.
  public func neAdaptivePageViewport() -> some View {
    modifier(NEAdaptivePageViewportModifier())
  }
}

@MainActor
private struct NEAdaptivePageViewportModifier: ViewModifier {
  @Environment(\.neAdaptiveViewport) private var viewport
  @Environment(\.neAdaptiveUsesContainer) private var usesAdaptiveContainer
  @Environment(\.layoutDirection) private var contentDirection

  @ViewBuilder func body(content: Content) -> some View {
    if let viewport {
      GeometryReader { available in
        let height = usesAdaptiveContainer
          ? min(viewport.localBounds.height, max(0, available.size.height))
          : max(0, available.size.height)
        let width = usesAdaptiveContainer ? viewport.localBounds.width : max(0, available.size.width)
        let consumed = max(0, viewport.localBounds.height - height)
        let geometry = NEAdaptivePageGeometry(visibleSize: CGSize(width: width, height: height),
          effectiveContentInsets: .init(bottom: usesAdaptiveContainer
            ? max(0, viewport.contentInsets.bottom - consumed) : 0))
        content
          .environment(\.layoutDirection, contentDirection)
          .environment(\.neAdaptivePageGeometry, geometry)
          .frame(width: usesAdaptiveContainer ? width : nil,
                 height: usesAdaptiveContainer ? height : nil, alignment: .topLeading)
      }
      .ignoresSafeArea(usesAdaptiveContainer ? .container : [])
      // GeometryReader keeps the native proposal. Only its content has the
      // explicit column width, so NavigationStack does not center an oversized
      // outer width within the native safe proposal.
      .environment(\.layoutDirection, .leftToRight)
    } else {
      content
    }
  }
}
