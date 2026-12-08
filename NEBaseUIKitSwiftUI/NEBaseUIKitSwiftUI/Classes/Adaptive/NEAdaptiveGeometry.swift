// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import CoreGraphics
import Foundation

public enum NEAdaptiveLayoutMode: Equatable, Sendable { case compact, medium, expanded }

public enum NEAdaptiveLayoutFallback: Equatable, Sendable {
  case none, invalidInput, insufficientSingleContent, insufficientPairedContent
}

public enum NEAdaptiveLayoutDirection: Equatable, Sendable { case leftToRight, rightToLeft }

/// Physical edges in the shell's zero-origin coordinate space.
public struct NEAdaptiveInsets: Equatable, Sendable {
  public var top: CGFloat
  public var left: CGFloat
  public var bottom: CGFloat
  public var right: CGFloat

  public init(top: CGFloat = 0, left: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0) {
    self.top = top; self.left = left; self.bottom = bottom; self.right = right
  }

  public static let zero = Self()
}

/// Native directional margins are retained as facts, not added to division.minX.
public struct NEAdaptiveDirectionalInsets: Equatable, Sendable {
  public var top: CGFloat
  public var leading: CGFloat
  public var bottom: CGFloat
  public var trailing: CGFloat

  public init(top: CGFloat = 0, leading: CGFloat = 0, bottom: CGFloat = 0, trailing: CGFloat = 0) {
    self.top = top; self.leading = leading; self.bottom = bottom; self.trailing = trailing
  }
}

public struct NEAdaptiveReservedRegion: Equatable, Sendable {
  public enum Kind: Equatable, Sendable { case occlusion, division }
  public var kind: Kind
  public var frame: CGRect
  public var margins: NEAdaptiveDirectionalInsets
  public var isActive: Bool

  public init(kind: Kind, frame: CGRect, margins: NEAdaptiveDirectionalInsets = .init(), isActive: Bool) {
    self.kind = kind; self.frame = frame; self.margins = margins; self.isActive = isActive
  }
}

/// Size, physical safe area and fixed-direction regions must share one sampling
/// owner and coordinate space. A legitimate empty region set is still a snapshot.
/// Scene identifiers, publication revisions and timestamps belong to the owner.
public struct NEAdaptiveGeometrySnapshot: Equatable, Sendable {
  public var size: CGSize
  public var safeAreaInsets: NEAdaptiveInsets
  public var displayScale: CGFloat
  public var layoutDirection: NEAdaptiveLayoutDirection
  public var reservedRegionsSupported: Bool
  public var reservedRegions: [NEAdaptiveReservedRegion]

  public init(size: CGSize, safeAreaInsets: NEAdaptiveInsets = .zero,
              displayScale: CGFloat = 1, layoutDirection: NEAdaptiveLayoutDirection = .leftToRight,
              reservedRegionsSupported: Bool = false, reservedRegions: [NEAdaptiveReservedRegion] = []) {
    self.size = size; self.safeAreaInsets = safeAreaInsets; self.displayScale = displayScale
    self.layoutDirection = layoutDirection; self.reservedRegionsSupported = reservedRegionsSupported
    self.reservedRegions = reservedRegions
  }
}
