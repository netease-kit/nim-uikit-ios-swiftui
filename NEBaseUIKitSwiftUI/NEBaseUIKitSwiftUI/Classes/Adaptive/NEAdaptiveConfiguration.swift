// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import CoreGraphics
import Foundation

/// Geometry configuration only. Hosts explicitly calibrate rail and column
/// widths; Demo-specific values and skin resources are not publishing defaults.
public struct NEAdaptiveConfiguration: Equatable, Sendable {
  public var railWidth: CGFloat
  public var railUsesTrailingEdge = false
  public var singleContentMinimumWidth: CGFloat
  public var masterMinimumWidth: CGFloat
  public var detailMinimumWidth: CGFloat
  public var dividerWidth: CGFloat
  public var mediumMasterWidth: CGFloat
  public var expandedMasterWidth: CGFloat
  public var masterMaximumWidth: CGFloat
  public var mediumThreshold: CGFloat = 600
  public var expandedThreshold: CGFloat = 840
  public var compactAspectRatio: CGFloat = 1.2
  public var contentTopInset: CGFloat = 0
  public var fallbackTabBarHeight: CGFloat = 49
  public var railItemHeight: CGFloat = 64
  public var railItemSpacing: CGFloat = 18
  public var railItemsBottomInset: CGFloat = 12
  public var railBackButtonSize: CGFloat = 44
  public var railActionButtonSize: CGFloat = 52
  public var railActionSpacing: CGFloat = 12
  public var railActionTopSpacing: CGFloat = 8
  public var railBackTopInset: CGFloat = 0

  public init(railWidth: CGFloat, singleContentMinimumWidth: CGFloat,
              masterMinimumWidth: CGFloat, detailMinimumWidth: CGFloat,
              dividerWidth: CGFloat, mediumMasterWidth: CGFloat,
              expandedMasterWidth: CGFloat, masterMaximumWidth: CGFloat) {
    self.railWidth = railWidth; self.singleContentMinimumWidth = singleContentMinimumWidth
    self.masterMinimumWidth = masterMinimumWidth; self.detailMinimumWidth = detailMinimumWidth
    self.dividerWidth = dividerWidth; self.mediumMasterWidth = mediumMasterWidth
    self.expandedMasterWidth = expandedMasterWidth; self.masterMaximumWidth = masterMaximumWidth
  }

  var isValid: Bool {
    let positive = [singleContentMinimumWidth, masterMinimumWidth, detailMinimumWidth,
                    mediumMasterWidth, expandedMasterWidth, masterMaximumWidth,
                    mediumThreshold, expandedThreshold, compactAspectRatio,
                    railItemHeight, railBackButtonSize, railActionButtonSize]
    let nonnegative = [railWidth, dividerWidth, contentTopInset, fallbackTabBarHeight,
                       railItemSpacing, railItemsBottomInset, railActionSpacing,
                       railActionTopSpacing, railBackTopInset]
    return positive.allSatisfy { $0.isFinite && $0 > 0 }
      && nonnegative.allSatisfy { $0.isFinite && $0 >= 0 }
      && expandedThreshold > mediumThreshold && masterMaximumWidth >= masterMinimumWidth
  }
}
