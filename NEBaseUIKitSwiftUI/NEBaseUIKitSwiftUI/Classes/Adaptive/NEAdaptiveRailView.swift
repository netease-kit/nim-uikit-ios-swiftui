// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import SwiftUI

private let railHeaderButtonSize: CGFloat = 52

/// A shell-coordinate renderer. Geometry and event ownership stay with callers.
@MainActor
public struct NEAdaptiveRailView: View {
  private let geometry: NEAdaptiveRailGeometry
  private let railFrame: CGRect
  private let configuration: NEAdaptiveConfiguration
  private let style: NEAdaptiveRailStyle
  private let sections: [NEAdaptiveRailSection]
  private let selectedSectionID: String
  // Visual descriptor equality excludes closures. Keep the immutable event
  // payload as a render input so equal labels cannot retain an older action.
  private let navigationPayload: NEAdaptiveNavigationPreferencePayload?
  private var navigation: NEAdaptiveNavigationDescriptor? { navigationPayload?.descriptor }
  private let showsSections: Bool
  @ObservedObject private var headerActionCenter = NEAdaptiveRailHeaderActionCenter.shared

  /// 只展示当前分区的动作，避免切 tab 后把上一个页面的按钮带过来。
  private var headerActions: [NEAdaptiveRailHeaderAction] {
    headerActionCenter.actions(forSection: selectedSectionID, showsRootPageActions: showsSections)
  }
  private let onSelectSection: @MainActor (String) -> Void

  public init(geometry: NEAdaptiveRailGeometry, railFrame: CGRect, configuration: NEAdaptiveConfiguration,
              style: NEAdaptiveRailStyle, sections: [NEAdaptiveRailSection],
              selectedSectionID: String, navigation: NEAdaptiveNavigationDescriptor?,
              showsSections: Bool = true,
              onSelectSection: @escaping @MainActor (String) -> Void) {
    self.geometry = geometry
    self.railFrame = railFrame
    self.configuration = configuration
    self.style = style
    self.sections = sections
    self.selectedSectionID = selectedSectionID
    navigationPayload = navigation.map(NEAdaptiveNavigationPreferencePayload.init)
    self.showsSections = showsSections
    self.onSelectSection = onSelectSection
  }

  public var body: some View {
    ZStack {
      placed(in: railFrame) {
        style.background.allowsHitTesting(false)
      }
      ForEach(Array((headerActions.isEmpty ? (navigation?.actions ?? []) : []).enumerated()), id: \.element.id) { index, action in
        if geometry.actionFrames.indices.contains(index) {
          placed(in: geometry.actionFrames[index]) {
            actionButton(action)
          }
        }
      }
      if showsSections {
        placed(in: geometry.sectionScrollFrame) {
          ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: configuration.railItemSpacing) {
              ForEach(sections) { section in
                sectionButton(section)
              }
            }
            .frame(width: geometry.sectionStackFrame.width,
                   height: geometry.sectionStackFrame.height)
            .frame(width: geometry.sectionContentSize.width,
                   height: geometry.sectionContentSize.height, alignment: .bottom)
          }
        }
      }
      if !headerActions.isEmpty {
        // 与页面返回/尾部动作共用同一套避让几何：折叠屏展开竖屏时系统侧边
        // 状态区会盖住顶部，固定偏移的按钮点不到；Swift 版同样把动作排在
        // 遮挡区下方。
        let itemHeight = railHeaderButtonSize
        let spacing = configuration.railItemSpacing
        let actionsHeight = CGFloat(headerActions.count) * itemHeight
          + CGFloat(max(0, headerActions.count - 1)) * spacing
        let actionsTop = headerActionsTop
        VStack(spacing: spacing) {
          ForEach(headerActions) { item in
            railHeaderButton(item)
          }
        }
        .frame(width: railFrame.width)
        .position(x: railFrame.midX, y: actionsTop + actionsHeight / 2)
      }
      // 页面注册了侧栏动作（如转发页「多选」、邀请页「确定」）时也必须保留返回；
      // 但页面自己已经在动作里放了返回（chevron.left / *.back）时不再重复画系统返回。
      if let back = navigation?.back, !headerActionsContainBack {
        placed(in: geometry.backFrame) {
          Button(action: back.perform) {
            icon(style.backIcon)
              .font(.system(size: 20, weight: .semibold))
              .foregroundColor(style.backTint)
              .frame(maxWidth: .infinity, maxHeight: .infinity)
              .contentShape(Circle())
          }
          .buttonStyle(.plain)
          .background(style.controlBackground, in: Circle())
          .overlay(Circle().strokeBorder(style.controlBorder, lineWidth: style.controlBorderWidth))
          .disabled(!back.isEnabled)
          .accessibilityLabel(back.accessibilityLabel)
          .accessibilityIdentifier("id.adaptive.back")
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var headerActionsContainBack: Bool {
    headerActions.contains { action in
      action.systemImage == "chevron.left" || action.id.lowercased().hasSuffix(".back") || action.id == "back"
    }
  }

  /// 顶部动作与页面返回共用 `resolveRail` 的避让结果；几何不可用时退回旧偏移。
  private var headerActionsTop: CGFloat {
    let backTop = geometry.backFrame.minY
    guard backTop.isFinite, backTop > 0 else {
      return railFrame.minY + 150
    }
    // 返回按钮显示时，动作从返回按钮下方开始，避免叠在一起。
    if navigation?.back != nil, !headerActionsContainBack {
      return backTop + configuration.railBackButtonSize + configuration.railActionTopSpacing
    }
    return backTop
  }

  private func railHeaderButton(_ item: NEAdaptiveRailHeaderAction) -> some View {
    Button(action: item.action) {
      Group {
        if let systemImage = item.systemImage {
          Image(systemName: systemImage)
            .font(.system(size: 20, weight: .semibold))
            .foregroundColor(style.actionTint.opacity(item.isEnabled ? 1 : 0.4))
        } else {
          Text(item.title)
            .font(style.actionFont)
            .foregroundColor(style.actionTint.opacity(item.isEnabled ? 1 : 0.4))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .frame(width: railHeaderButtonSize, height: railHeaderButtonSize)
    .background(style.controlBackground, in: Circle())
    .overlay(Circle().strokeBorder(style.controlBorder, lineWidth: style.controlBorderWidth))
    .disabled(!item.isEnabled)
    .accessibilityLabel(item.title)
    .accessibilityIdentifier("id.adaptive.rail.\(item.id)")
    .background {
      GeometryReader { proxy in
        Color.clear
          .onAppear {
            NEAdaptiveRailActionFrameCenter.shared.set(proxy.frame(in: .global), for: item.id)
          }
          .onChange(of: proxy.frame(in: .global)) { frame in
            NEAdaptiveRailActionFrameCenter.shared.set(frame, for: item.id)
          }
      }
    }
  }

  private func actionButton(_ action: NEAdaptiveNavigationAction) -> some View {
    let parsed = NEAdaptiveActionTitle(action.label.title)
    return Button(action: action.perform) {
      Group {
        if let name = action.label.imageName {
          Image(name, bundle: action.label.imageBundle)
            .renderingMode(action.label.preservesImageColors ? .original : .template)
            .resizable().scaledToFit()
            .frame(width: action.label.imageSize?.width ?? 20,
                   height: action.label.imageSize?.height ?? 20)
        } else if let name = action.label.systemImage {
          Image(systemName: name)
            .font(.system(size: 20, weight: .semibold))
        } else {
          Text(parsed.text).font(style.actionFont)
            .lineLimit(1).minimumScaleFactor(0.7)
        }
      }
      .foregroundColor(style.actionTint.opacity(action.isEnabled ? 1 : 0.4))
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .background(style.controlBackground, in: Circle())
    .overlay(Circle().strokeBorder(style.controlBorder, lineWidth: style.controlBorderWidth))
    .overlay {
      if let badge = action.badge ?? parsed.badge, !badge.isEmpty {
        NEAdaptiveRailCornerPlacement(rightInset: -4, topInset: -4) {
          Text(badge).font(style.badgeFont).foregroundColor(style.badgeForeground)
            .padding(.horizontal, 5).frame(minWidth: 20, minHeight: 20)
            .background(style.badgeBackground, in: Capsule())
        }
        .allowsHitTesting(false).accessibilityHidden(true)
      }
    }
    .disabled(!action.isEnabled)
    .accessibilityLabel(action.accessibilityLabel)
    .accessibilityIdentifier("id.adaptive.action.\(action.id)")
  }

  private func sectionButton(_ section: NEAdaptiveRailSection) -> some View {
    let selected = selectedSectionID == section.id
    return Button { onSelectSection(section.id) } label: {
      VStack(spacing: 8) {
        icon(selected ? section.selectedIcon ?? section.icon : section.icon)
          .frame(width: style.sectionImageSize.width, height: style.sectionImageSize.height)
          .foregroundColor(selected ? style.selectedTint : style.normalTint)
        Text(section.title)
          .font(style.sectionFont)
          .lineLimit(1)
          .foregroundColor(selected ? style.selectedTitleTint : style.normalTitleTint)
      }
      .frame(maxWidth: .infinity)
      .frame(height: configuration.railItemHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .overlay {
      if section.badge != nil {
        NEAdaptiveRailCornerPlacement(rightInset: 8, topInset: 8) {
          Circle().fill(style.sectionBadge).frame(width: 8, height: 8)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
      }
    }
    .accessibilityLabel(section.title)
    .accessibilityValue(section.badge ?? "")
    .accessibilityAddTraits(selected ? [.isSelected] : [])
    .accessibilityIdentifier(section.accessibilityIdentifier)
  }

  @ViewBuilder private func icon(_ resource: NECommonNavigationIconResource) -> some View {
    if let name = resource.assetName {
      // The UIKit reference tints its rail icons (normal #C5C9D2, selected theme
      // colour) through the tab bar appearance, so the artwork must be a template.
      Image(name, bundle: resource.bundle).renderingMode(.template).resizable().scaledToFit()
    } else if let name = resource.systemImageName {
      Image(systemName: name)
    }
  }

  private func placed<Content: View>(in frame: CGRect,
                                    @ViewBuilder content: () -> Content) -> some View {
    NEAdaptiveRailPlacement(frame: frame) { content() }
  }
}

private struct NEAdaptiveRailCornerPlacement: Layout {
  let rightInset: CGFloat
  let topInset: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    proposal.replacingUnspecifiedDimensions(by: .zero)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                     subviews: Subviews, cache: inout ()) {
    for subview in subviews {
      let size = subview.sizeThatFits(.unspecified)
      subview.place(at: CGPoint(x: bounds.maxX - rightInset - size.width,
                               y: bounds.minY + topInset), anchor: .topLeading,
                    proposal: ProposedViewSize(size))
    }
  }
}

/// Explicit physical coordinates also apply in RTL and with nonzero origins.
private struct NEAdaptiveRailPlacement: Layout {
  let frame: CGRect

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    proposal.replacingUnspecifiedDimensions(by: .zero)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                     subviews: Subviews, cache: inout ()) {
    for subview in subviews {
      subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: frame.width, height: frame.height))
    }
  }
}
