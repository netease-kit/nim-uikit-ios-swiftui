// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import SwiftUI

/// Root-only sampler. The normal-safe outer reader and raw inner reader are
/// captured together in one render, never joined through asynchronous caches.
/// Place before any caller-owned ignoresSafeArea or manual safe-area padding.
@MainActor
public struct NEAdaptiveGeometryReader<Content: View>: View {
  private let onSnapshot: (@MainActor (NEAdaptiveGeometrySnapshot) -> Void)?
  private let content: (NEAdaptiveGeometrySnapshot) -> Content
  @Environment(\.displayScale) private var displayScale
  @Environment(\.layoutDirection) private var direction

  public init(onSnapshot: (@MainActor (NEAdaptiveGeometrySnapshot) -> Void)? = nil,
              @ViewBuilder content: @escaping (NEAdaptiveGeometrySnapshot) -> Content) {
    self.onSnapshot = onSnapshot; self.content = content
  }

  public var body: some View {
    GeometryReader { safe in
      GeometryReader { raw in
        let snapshot = makeSnapshot(safe: safe, raw: raw)
        content(snapshot)
          .frame(width: raw.size.width, height: raw.size.height)
          .background { NEAdaptiveSnapshotEmitter(snapshot: snapshot, onSnapshot: onSnapshot) }
      }
      .ignoresSafeArea(.all)
    }
    .ignoresSafeArea(.keyboard)
  }

  private func makeSnapshot(safe: GeometryProxy, raw: GeometryProxy) -> NEAdaptiveGeometrySnapshot {
    let insets = safe.safeAreaInsets
    let physical = NEAdaptiveInsets(top: insets.top,
      left: direction == .rightToLeft ? insets.trailing : insets.leading,
      bottom: insets.bottom, right: direction == .rightToLeft ? insets.leading : insets.trailing)
    var regions: [NEAdaptiveReservedRegion] = []
    let supported: Bool
    if #available(iOS 27.1, *) {
      supported = true
      regions = [ReservedRegion.Kind.occlusion, .division].flatMap { kind in
        raw.reservedRegions(kind: kind, options: [.includeInactive], layoutDirectionBehavior: .fixed).map {
          NEAdaptiveReservedRegion(kind: kind == .occlusion ? .occlusion : .division,
            frame: $0.frame, margins: .init(top: $0.margins.top, leading: $0.margins.leading,
              bottom: $0.margins.bottom, trailing: $0.margins.trailing), isActive: $0.isActive)
        }
      }
      regions.sort {
        let left: [CGFloat] = [$0.kind == .occlusion ? 0 : 1, $0.frame.minX, $0.frame.minY,
          $0.frame.width, $0.frame.height, $0.isActive ? 1 : 0, $0.margins.top,
          $0.margins.leading, $0.margins.bottom, $0.margins.trailing]
        let right: [CGFloat] = [$1.kind == .occlusion ? 0 : 1, $1.frame.minX, $1.frame.minY,
          $1.frame.width, $1.frame.height, $1.isActive ? 1 : 0, $1.margins.top,
          $1.margins.leading, $1.margins.bottom, $1.margins.trailing]
        return left.lexicographicallyPrecedes(right)
      }
    } else { supported = false }
    return .init(size: raw.size, safeAreaInsets: physical, displayScale: displayScale,
      layoutDirection: direction == .rightToLeft ? .rightToLeft : .leftToRight,
      reservedRegionsSupported: supported, reservedRegions: regions)
  }
}

@MainActor
private struct NEAdaptiveSnapshotEmitter: View {
  let snapshot: NEAdaptiveGeometrySnapshot
  let onSnapshot: (@MainActor (NEAdaptiveGeometrySnapshot) -> Void)?
  @State private var lastEmitted: NEAdaptiveGeometrySnapshot?
  var body: some View {
    Color.clear.allowsHitTesting(false).accessibilityHidden(true)
      .onAppear { emit(snapshot) }.onChange(of: snapshot) { emit($0) }
  }
  private func emit(_ value: NEAdaptiveGeometrySnapshot) {
    guard value != lastEmitted else { return }
    lastEmitted = value; onSnapshot?(value)
  }
}
