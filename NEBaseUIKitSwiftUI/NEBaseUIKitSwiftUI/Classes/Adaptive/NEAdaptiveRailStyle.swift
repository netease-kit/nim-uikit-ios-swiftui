// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import SwiftUI

/// The host supplies its own skin resources. The adaptive module owns no skin.
public struct NEAdaptiveRailStyle {
  public var background: Color
  public var controlBackground: Color
  public var controlBorder: Color
  public var controlBorderWidth: CGFloat = 0.5
  public var backTint: Color
  public var actionTint: Color
  public var selectedTint: Color
  public var normalTint: Color
  /// Title colors of the section entries. The UIKit reference uses a softer grey
  /// for titles (#999999) than for the unselected icon (#C5C9D2); defaulting them
  /// to the icon tints keeps existing hosts source compatible.
  public var selectedTitleTint: Color
  public var normalTitleTint: Color
  public var badgeBackground: Color
  public var badgeForeground: Color
  public var sectionBadge: Color = Color(uiColor: .systemRed)
  public var backIcon = NECommonNavigationIconResource(systemImageName: "chevron.left")
  public var actionFont: Font = .system(size: 14, weight: .medium)
  public var sectionFont: Font = .system(size: 12)
  public var badgeFont: Font = .system(size: 11, weight: .semibold)
  public var sectionImageSize = CGSize(width: 24, height: 24)

  public init(background: Color, controlBackground: Color, controlBorder: Color,
              backTint: Color, actionTint: Color, selectedTint: Color,
              normalTint: Color, selectedTitleTint: Color? = nil,
              normalTitleTint: Color? = nil,
              badgeBackground: Color, badgeForeground: Color) {
    self.background = background
    self.controlBackground = controlBackground
    self.controlBorder = controlBorder
    self.backTint = backTint
    self.actionTint = actionTint
    self.selectedTint = selectedTint
    self.normalTint = normalTint
    self.selectedTitleTint = selectedTitleTint ?? selectedTint
    self.normalTitleTint = normalTitleTint ?? normalTint
    self.badgeBackground = badgeBackground
    self.badgeForeground = badgeForeground
  }
}

public struct NEAdaptiveRailSection: Identifiable {
  public var id: String
  public var title: String
  public var icon: NECommonNavigationIconResource
  public var selectedIcon: NECommonNavigationIconResource?
  /// Same unread value already owned by the host, without another subscription.
  public var badge: String?
  public var accessibilityIdentifier: String

  public init(id: String, title: String, icon: NECommonNavigationIconResource,
              selectedIcon: NECommonNavigationIconResource? = nil,
              badge: String? = nil, accessibilityIdentifier: String) {
    self.id = id
    self.title = title
    self.icon = icon
    self.selectedIcon = selectedIcon
    self.badge = badge
    self.accessibilityIdentifier = accessibilityIdentifier
  }
}
