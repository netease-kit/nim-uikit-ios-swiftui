// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import CoreGraphics
import Foundation

public struct NEAdaptiveLayoutDecision: Equatable, Sendable {
  public let mode: NEAdaptiveLayoutMode?
  public let fallback: NEAdaptiveLayoutFallback
  public let contentFrame: CGRect
  public let masterFrame: CGRect
  public let detailFrame: CGRect
  public let dividerFrame: CGRect
  public let railFrame: CGRect
  public let fallbackTabFrame: CGRect
  public let policyMasterWidth: CGFloat
  public let effectiveMasterWidth: CGFloat
  public let divisionOverride: CGFloat?
  public var isPaired: Bool { mode == .medium || mode == .expanded }
  public var isLegacy: Bool { mode == nil }

  static func empty(_ reason: NEAdaptiveLayoutFallback) -> Self {
    Self(mode: nil, fallback: reason, contentFrame: .zero, masterFrame: .zero,
         detailFrame: .zero, dividerFrame: .zero, railFrame: .zero,
         fallbackTabFrame: .zero, policyMasterWidth: 0, effectiveMasterWidth: 0, divisionOverride: nil)
  }
}

public struct NEAdaptiveRailGeometry: Equatable, Sendable {
  public let backFrame: CGRect
  public let actionFrames: [CGRect]
  public let sectionScrollFrame: CGRect
  public let sectionContentSize: CGSize
  /// Relative to the scroll content, whereas other rects are shell-local.
  public let sectionStackFrame: CGRect

  static let zero = Self(backFrame: .zero, actionFrames: [], sectionScrollFrame: .zero,
                         sectionContentSize: .zero, sectionStackFrame: .zero)
}

/// Stateless layout calculation. No scene discovery, keyboard, UI framework,
/// resource, SDK, page ownership or side effects participate in these results.
public enum NEAdaptiveLayoutPolicy {
  public static func resolve(snapshot s: NEAdaptiveGeometrySnapshot,
                             configuration c: NEAdaptiveConfiguration) -> NEAdaptiveLayoutDecision {
    let w = s.size.width, h = s.size.height, i = s.safeAreaInsets
    guard c.isValid, w.isFinite, h.isFinite, w > 0, h > 0,
          [i.top, i.left, i.bottom, i.right].allSatisfy({ $0.isFinite && $0 >= 0 })
    else { return .empty(.invalidInput) }
    let safeWidth = w - i.left - i.right, safeHeight = h - i.top - i.bottom
    let railX = c.railUsesTrailingEdge ? w - c.railWidth : w - i.right - c.railWidth
    let contentWidth = railX - i.left
    guard safeWidth.isFinite, safeHeight.isFinite, contentWidth.isFinite,
          safeWidth > 0, safeHeight > 0 else { return .empty(.insufficientSingleContent) }
    guard contentWidth >= c.singleContentMinimumWidth else {
      return legacy(size: s.size, insets: i, tabHeight: c.fallbackTabBarHeight)
    }
    let candidate: NEAdaptiveLayoutMode = w < c.mediumThreshold || h / w >= c.compactAspectRatio
      ? .compact : (w < c.expandedThreshold ? .medium : .expanded)
    let pairedMinimum = c.masterMinimumWidth + c.dividerWidth + c.detailMinimumWidth
    guard pairedMinimum.isFinite else { return .empty(.invalidInput) }
    let paired = candidate != .compact && contentWidth >= pairedMinimum
    let mode: NEAdaptiveLayoutMode = paired ? candidate : .compact
    let reason: NEAdaptiveLayoutFallback = candidate != .compact && !paired ? .insufficientPairedContent : .none
    let preferred = candidate == .medium ? c.mediumMasterWidth : c.expandedMasterWidth
    let policyMaster = paired
      ? min(max(preferred, c.masterMinimumWidth), min(c.masterMaximumWidth, contentWidth - c.dividerWidth - c.detailMinimumWidth)) : 0
    let division = usableRegions(s).filter { $0.kind == .division }.map(\.frame.minX).min()
    // Swift applies the division after policy; it can exceed maxMasterWidth.
    let override = paired ? division.map { min(max(0, $0), contentWidth) } : nil
    let master = override ?? policyMaster
    let top = max(0, c.contentTopInset)
    let content = CGRect(x: i.left, y: top, width: contentWidth, height: max(0, h - top))
    let masterFrame = paired ? CGRect(x: content.minX, y: top, width: master, height: content.height) : content
    let detail = paired ? CGRect(x: content.minX + master + c.dividerWidth, y: top,
                                  width: max(0, contentWidth - master - c.dividerWidth), height: content.height) : content
    let divider = paired ? CGRect(x: content.minX + master, y: top, width: c.dividerWidth, height: content.height) : .zero
    return NEAdaptiveLayoutDecision(mode: mode, fallback: reason, contentFrame: content,
      masterFrame: masterFrame, detailFrame: detail, dividerFrame: divider,
      railFrame: CGRect(x: railX, y: 0, width: c.railWidth, height: h), fallbackTabFrame: .zero,
      policyMasterWidth: policyMaster, effectiveMasterWidth: master, divisionOverride: override)
  }

  public static func resolveRail(snapshot s: NEAdaptiveGeometrySnapshot,
                                 configuration c: NEAdaptiveConfiguration,
                                 decision: NEAdaptiveLayoutDecision,
                                 showsBack: Bool, actionCount: Int,
                                 sectionCount: Int) -> NEAdaptiveRailGeometry {
    guard c.isValid, !decision.isLegacy,
          [s.size.width, s.size.height].allSatisfy({ $0.isFinite && $0 > 0 }),
          [s.safeAreaInsets.top, s.safeAreaInsets.left, s.safeAreaInsets.bottom, s.safeAreaInsets.right]
            .allSatisfy({ $0.isFinite && $0 >= 0 }) else { return .zero }
    let actions = max(0, actionCount), sections = max(0, sectionCount)
    let rail = decision.railFrame, safeTop = s.safeAreaInsets.top
    let safeBottom = s.size.height - s.safeAreaInsets.bottom
    let top = decision.contentFrame.minY, b = c.railBackButtonSize, a = c.railActionButtonSize
    let actionsHeight = CGFloat(actions) * a + CGFloat(max(0, actions - 1)) * c.railActionSpacing
    let sectionsHeight = CGFloat(sections) * c.railItemHeight + CGFloat(max(0, sections - 1)) * c.railItemSpacing
    guard actionsHeight.isFinite, sectionsHeight.isFinite else { return .zero }
    let occlusionBottom = usableRegions(s).filter {
      $0.kind == .occlusion && $0.frame.maxX > rail.minX && $0.frame.minX < s.size.width
    }.map(\.frame.maxY).max()
    let maxTop = max(top, safeBottom - b)
    var backTop = occlusionBottom.map { min(max(max(top, $0), safeTop), maxTop) }
      ?? min(max(top, safeTop + c.railBackTopInset), maxTop)
    if actions > 0 {
      backTop = min(backTop, max(top, safeBottom - b - c.railActionTopSpacing - actionsHeight))
    }
    let actionsTop = showsBack ? backTop + b + c.railActionTopSpacing : backTop
    guard [rail.minX, rail.midX, rail.width, top, safeBottom, backTop, backTop + b,
           actionsTop, actionsTop + actionsHeight].allSatisfy(\.isFinite) else { return .zero }
    // Current Swift uses the rail axis; the sampled occlusion center is unused.
    let back = CGRect(x: rail.midX - b / 2, y: backTop, width: b, height: b)
    let frames = (0..<actions).map {
      CGRect(x: rail.midX - a / 2, y: actionsTop + CGFloat($0) * (a + c.railActionSpacing), width: a, height: a)
    }
    let controlsBottom = actions > 0 ? actionsTop + actionsHeight : (showsBack ? backTop + b : 0)
    let tabsTop = max(0, controlsBottom + 8)
    let tabsBottom = max(tabsTop, safeBottom - c.railItemsBottomInset)
    let viewport = CGRect(x: rail.minX, y: tabsTop, width: rail.width, height: max(0, tabsBottom - tabsTop))
    return NEAdaptiveRailGeometry(backFrame: back, actionFrames: frames, sectionScrollFrame: viewport,
      sectionContentSize: CGSize(width: rail.width, height: max(sectionsHeight, viewport.height)),
      sectionStackFrame: CGRect(x: 0, y: max(0, viewport.height - sectionsHeight), width: rail.width, height: sectionsHeight))
  }

  private static func legacy(size: CGSize, insets i: NEAdaptiveInsets, tabHeight: CGFloat) -> NEAdaptiveLayoutDecision {
    let safeWidth = max(0, size.width - i.left - i.right), safeHeight = max(0, size.height - i.top - i.bottom)
    let tab = min(tabHeight, safeHeight)
    let content = CGRect(x: i.left, y: i.top, width: safeWidth, height: max(0, safeHeight - tab))
    return NEAdaptiveLayoutDecision(mode: nil, fallback: .insufficientSingleContent,
      contentFrame: content, masterFrame: content, detailFrame: content, dividerFrame: .zero,
      railFrame: .zero, fallbackTabFrame: CGRect(x: i.left, y: size.height - i.bottom - tab, width: safeWidth, height: tab),
      policyMasterWidth: 0, effectiveMasterWidth: 0, divisionOverride: nil)
  }

  /// A Swift-reference presentation selection, not a generic native-region
  /// validity rule. Raw horizontal/inactive/out-of-container facts stay in s.
  private static func usableRegions(_ s: NEAdaptiveGeometrySnapshot) -> [NEAdaptiveReservedRegion] {
    guard s.reservedRegionsSupported else { return [] }
    return s.reservedRegions.filter {
      let f = $0.frame
      return $0.isActive && [f.origin.x, f.origin.y, f.width, f.height, f.maxX, f.maxY].allSatisfy(\.isFinite)
        && f.width > 0.5 && f.height > 0.5 && f.height > f.width
        && f.minX >= -0.5 && f.minY >= -0.5
        && f.maxX <= s.size.width + 0.5 && f.maxY <= s.size.height + 0.5
    }
  }
}
