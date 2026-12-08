// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import Combine
import NEChatKit
import NEBaseUIKitSwiftUI
import SwiftUI

@MainActor
public struct NEChatOwnedDiscussSelectionChild: Identifiable {
  public let id: String
  public let content: AnyView
  public let cancel: () -> Void

  public init(id: String, content: AnyView, cancel: @escaping () -> Void) {
    self.id = id
    self.content = content
    self.cancel = cancel
  }
}

/// Observation and child rendering only. The original service publisher and
/// existing source registry retain their state and authorization ownership.
@MainActor
public final class NEChatOwnedDiscussSelectionSource: @MainActor ObservableObject {
  public let objectWillChange: ObservableObjectPublisher
  private let makeChild: (UUID) -> NEChatOwnedDiscussSelectionChild?

  public init(objectWillChange: ObservableObjectPublisher,
              child: @escaping (UUID) -> NEChatOwnedDiscussSelectionChild?) {
    self.objectWillChange = objectWillChange
    self.makeChild = child
  }

  public func child(for pageOccurrenceID: UUID) -> NEChatOwnedDiscussSelectionChild? {
    makeChild(pageOccurrenceID)
  }
}

@MainActor
public struct NEChatOwnedPresentationActions {
  public let open: (NEAdaptivePresentationSource, NEChatSwiftUIRoute) -> Bool
  public let discussSelectionHandler: ChatP2PDiscussSelectionHandling?
  public let discussSelectionChild: ((UUID) -> NEChatOwnedDiscussSelectionChild?)?
  public let openCreatedDiscussion: ((NEAdaptivePresentationSource, ChatSessionContext) -> Bool)?
  public let isCurrentDetailPage: (() -> Bool)?
  public let discussSelectionSource: NEChatOwnedDiscussSelectionSource?

  public init(open: @escaping (NEAdaptivePresentationSource, NEChatSwiftUIRoute) -> Bool) {
    self.init(open: open, discussSelectionHandler: nil, discussSelectionChild: nil,
              openCreatedDiscussion: nil)
  }

  public init(open: @escaping (NEAdaptivePresentationSource, NEChatSwiftUIRoute) -> Bool,
              discussSelectionHandler: ChatP2PDiscussSelectionHandling?,
              discussSelectionChild: ((UUID) -> NEChatOwnedDiscussSelectionChild?)?,
              openCreatedDiscussion: ((NEAdaptivePresentationSource, ChatSessionContext) -> Bool)?) {
    self.init(open: open, discussSelectionHandler: discussSelectionHandler,
              discussSelectionChild: discussSelectionChild, openCreatedDiscussion: openCreatedDiscussion,
              isCurrentDetailPage: nil)
  }

  public init(open: @escaping (NEAdaptivePresentationSource, NEChatSwiftUIRoute) -> Bool,
              discussSelectionHandler: ChatP2PDiscussSelectionHandling?,
              discussSelectionChild: ((UUID) -> NEChatOwnedDiscussSelectionChild?)?,
              openCreatedDiscussion: ((NEAdaptivePresentationSource, ChatSessionContext) -> Bool)?,
              isCurrentDetailPage: (() -> Bool)?) {
    self.init(open: open, discussSelectionHandler: discussSelectionHandler,
              discussSelectionChild: discussSelectionChild, openCreatedDiscussion: openCreatedDiscussion,
              isCurrentDetailPage: isCurrentDetailPage, discussSelectionSource: nil)
  }

  public init(open: @escaping (NEAdaptivePresentationSource, NEChatSwiftUIRoute) -> Bool,
              discussSelectionHandler: ChatP2PDiscussSelectionHandling?,
              discussSelectionChild: ((UUID) -> NEChatOwnedDiscussSelectionChild?)?,
              openCreatedDiscussion: ((NEAdaptivePresentationSource, ChatSessionContext) -> Bool)?,
              isCurrentDetailPage: (() -> Bool)?,
              discussSelectionSource: NEChatOwnedDiscussSelectionSource?) {
    self.open = open
    self.discussSelectionHandler = discussSelectionHandler
    self.discussSelectionChild = discussSelectionChild
    self.openCreatedDiscussion = openCreatedDiscussion
    self.isCurrentDetailPage = isCurrentDetailPage
    self.discussSelectionSource = discussSelectionSource
  }
}

private struct NEChatOwnedPresentationActionsKey: EnvironmentKey {
  static var defaultValue: NEChatOwnedPresentationActions? { nil }
}

extension EnvironmentValues {
  public internal(set) var neChatOwnedPresentationActions: NEChatOwnedPresentationActions? {
    get { self[NEChatOwnedPresentationActionsKey.self] }
    set { self[NEChatOwnedPresentationActionsKey.self] = newValue }
  }
}

public extension View {
  func neChatOwnedPresentationActions(_ actions: NEChatOwnedPresentationActions?) -> some View {
    environment(\.neChatOwnedPresentationActions, actions)
  }
}

enum NEChatCommonPresentation {
  static func commonTheme(for token: ChatThemeToken) -> NECommonThemeToken {
    var commonToken = token.styleMode == .fun ? NECommonThemeToken.fun : NECommonThemeToken.normal
    commonToken.palette = NECommonThemePalette(
      pageBackground: token.pageBackground,
      rowBackground: token.inputBackground,
      elevatedBackground: token.inputBackground,
      primaryText: token.incomingTextColor,
      secondaryText: token.secondaryTextColor,
      tertiaryText: NEUIKitSwiftUIStyle.ColorToken.lightText,
      accent: token.accentColor,
      destructive: token.warningColor,
      warning: token.warningColor,
      separator: token.dividerColor,
      disabled: token.dividerColor.opacity(0.82)
    )
    commonToken.button = NECommonButtonToken(
      primaryBackground: token.accentColor,
      primaryForeground: token.primaryButtonTextColor,
      secondaryBackground: token.panelItemBackground,
      secondaryForeground: token.accentColor,
      destructiveBackground: token.warningColor,
      destructiveForeground: token.primaryButtonTextColor,
      disabledBackground: token.dividerColor,
      disabledForeground: token.secondaryTextColor,
      cornerRadius: token.controlCornerRadius
    )
    commonToken.overlay = NECommonOverlayToken(
      toastBackground: token.secondaryTextColor.opacity(0.95),
      toastForeground: token.primaryButtonTextColor,
      scrim: token.styleMode == .normal
        ? Color.black.opacity(0.28)
        : Color.black.opacity(0.24),
      cornerRadius: token.controlCornerRadius
    )
    commonToken.avatar = NECommonAvatarToken(
      size: token.avatarSize,
      cornerRadius: token.avatarSize / 2,
      background: token.avatarBackgroundColor,
      foreground: token.avatarForegroundColor
    )
    commonToken.badge = NECommonBadgeToken(
      background: token.accentColor,
      foreground: token.primaryButtonTextColor,
      minSize: 18
    )
    return commonToken
  }

  private static func rowTheme(for token: ChatThemeToken) -> NECommonThemeToken {
    var commonToken = commonTheme(for: token)
    commonToken.palette.rowBackground = token.panelItemBackground
    commonToken.palette.elevatedBackground = token.panelItemBackground
    commonToken.palette.secondaryText = NEUIKitSwiftUIStyle.ColorToken.lightText
    commonToken.palette.tertiaryText = NEUIKitSwiftUIStyle.ColorToken.lightText
    commonToken.palette.separator = NEUIKitSwiftUIStyle.ColorToken.greyLine
    return commonToken
  }

  private static func inputTheme(for token: ChatThemeToken,
                                 background: Color? = nil) -> NECommonThemeToken {
    var commonToken = commonTheme(for: token)
    commonToken.palette.rowBackground = background ?? token.inputBackground
    commonToken.palette.elevatedBackground = background ?? token.inputBackground
    return commonToken
  }

  static func navigationBar(title: String,
                            token: ChatThemeToken,
                            backAction: (() -> Void)?,
                            trailingAction: NECommonNavigationAction? = nil,
                            onTrailingAction: (() -> Void)? = nil,
                            trailingActionEnabled: Bool = true,
                            backgroundColor: Color? = nil,
                            showsSeparator: Bool = true) -> some View {
    NECommonNavigationBarView(
      title: title,
      backAction: backAction,
      trailingAction: trailingAction,
      onTrailingAction: onTrailingAction,
      trailingActionEnabled: trailingActionEnabled,
      backgroundColor: backgroundColor ?? token.navigationBackground,
      separatorColor: token.dividerColor,
      showsSeparator: showsSeparator
    )
    .neCommonTheme(commonTheme(for: token))
  }

  static func navigationBar<Trailing: View>(title: String,
                                            token: ChatThemeToken,
                                            backAction: (() -> Void)?,
                                            trailingWidth: CGFloat,
                                            backgroundColor: Color? = nil,
                                            showsSeparator: Bool = true,
                                            @ViewBuilder trailingContent: @escaping () -> Trailing) -> some View {
    navigationBar(title: title, token: token, backAction: backAction,
      trailingWidth: trailingWidth, backgroundColor: backgroundColor,
      showsSeparator: showsSeparator, adaptiveActions: nil, trailingContent: trailingContent)
  }

  @ViewBuilder
  static func navigationBar<Trailing: View>(title: String,
                                            token: ChatThemeToken,
                                            backAction: (() -> Void)?,
                                            trailingWidth: CGFloat,
                                            backgroundColor: Color? = nil,
                                            showsSeparator: Bool = true,
                                            adaptiveActions: [NEAdaptiveNavigationAction]?,
                                            @ViewBuilder trailingContent: @escaping () -> Trailing) -> some View {
    let bar = NECommonNavigationBarView(
      title: title,
      backAction: backAction,
      trailingWidth: trailingWidth,
      backgroundColor: backgroundColor ?? token.navigationBackground,
      separatorColor: token.dividerColor,
      showsSeparator: showsSeparator,
      trailingContent: trailingContent
    )
    if let adaptiveActions {
      bar.neAdaptiveCustomNavigationActions(adaptiveActions)
        .neCommonTheme(commonTheme(for: token))
    } else {
      bar.neCommonTheme(commonTheme(for: token))
    }
  }

  static func textNavigationAction(id: String,
                                   title: String) -> NECommonNavigationAction {
    NECommonNavigationAction(id: id, title: title)
  }

  static func imageNavigationAction(id: String,
                                    title: String,
                                    imageName: String,
                                    bundle: Bundle? = NEChatUIKitSwiftUIBundle.bundle,
                                    imageSize: CGSize = CGSize(width: 20, height: 20)) -> NECommonNavigationAction {
    NECommonNavigationAction(
      id: id,
      title: title,
      imageName: imageName,
      imageBundle: bundle,
      imageSize: imageSize
    )
  }

  static func loadingView(token: ChatThemeToken) -> some View {
    NECommonLoadingView(
      title: NEChatUIKitSwiftUIBundle.localized("loading", value: "Loading")
    )
    .neCommonTheme(commonTheme(for: token))
  }

  static func inlineLoadingView(token: ChatThemeToken,
                                title: String? = nil) -> some View {
    NECommonInlineLoadingView(title: title)
      .neCommonTheme(commonTheme(for: token))
  }

  static func linearProgress(value: Double,
                             token: ChatThemeToken,
                             height: CGFloat = 4,
                             foregroundColor: Color? = nil,
                             backgroundColor: Color? = nil,
                             accessibilityLabel: String? = nil) -> some View {
    NECommonLinearProgressView(value: value,
                               height: height,
                               foregroundColor: foregroundColor,
                               backgroundColor: backgroundColor,
                               accessibilityLabel: accessibilityLabel)
      .neCommonTheme(commonTheme(for: token))
  }

  static func avatarView(imageURL: URL? = nil,
                         initials: String,
                         token: ChatThemeToken,
                         size: CGFloat? = nil,
                         cornerRadius: CGFloat? = nil,
                         fallbackSystemImageName: String? = nil,
                         hashID: String? = nil) -> some View {
    NECommonAvatarView(imageURL: imageURL,
                       initials: initials,
                       size: size,
                       cornerRadius: cornerRadius,
                       fallbackSystemImageName: fallbackSystemImageName,
                       hashID: hashID)
      .neCommonTheme(commonTheme(for: token))
  }

  static func avatarView(imageURL: URL? = nil,
                         initials: String,
                         token: ChatThemeToken,
                         size: CGFloat? = nil,
                         cornerRadius: CGFloat? = nil,
                         fallbackImageName: String,
                         fallbackRenderingMode: NECommonImageRenderingMode = .original,
                         hashID: String? = nil) -> some View {
    NECommonAvatarView(imageURL: imageURL,
                       initials: initials,
                       size: size,
                       cornerRadius: cornerRadius,
                       fallbackImageName: fallbackImageName,
                       fallbackBundle: NEChatUIKitSwiftUIBundle.bundle,
                       fallbackRenderingMode: fallbackRenderingMode,
                       hashID: hashID)
      .neCommonTheme(commonTheme(for: token))
  }

  static func separator(token: ChatThemeToken,
                        leadingInset: CGFloat = 0,
                        height: CGFloat = 0.5,
                        opacity: Double = 1) -> some View {
    NECommonSeparatorView(height: height, opacity: opacity)
      .padding(.leading, leadingInset)
      .neCommonTheme(commonTheme(for: token))
  }

  static func settingSeparator(token: ChatThemeToken,
                               leadingInset: CGFloat = 0,
                               height: CGFloat = 0.5,
                               opacity: Double = 1) -> some View {
    NECommonSeparatorView(height: height, opacity: opacity)
      .padding(.leading, leadingInset)
      .neCommonTheme(rowTheme(for: token))
  }

  static func selectionIndicator(isSelected: Bool,
                                 isEnabled: Bool = true,
                                 token: ChatThemeToken,
                                 size: CGFloat = 20) -> some View {
    NECommonSelectionIndicatorView(
      isSelected: isSelected,
      isEnabled: isEnabled,
      size: size
    )
    .neCommonTheme(commonTheme(for: token))
  }

  static func badgeView(count: Int,
                        token: ChatThemeToken,
                        showZero: Bool = false,
                        minSize: CGFloat = 20,
                        horizontalPadding: CGFloat = 6,
                        verticalPadding: CGFloat = 0) -> some View {
    NECommonBadgeView(count: count,
                      showZero: showZero,
                      minSize: minSize,
                      horizontalPadding: horizontalPadding,
                      verticalPadding: verticalPadding)
      .neCommonTheme(commonTheme(for: token))
  }

  static func badgeView(text: String,
                        token: ChatThemeToken,
                        minSize: CGFloat = 18,
                        horizontalPadding: CGFloat = 6,
                        verticalPadding: CGFloat = 0) -> some View {
    NECommonBadgeView(text: text,
                      minSize: minSize,
                      horizontalPadding: horizontalPadding,
                      verticalPadding: verticalPadding)
      .neCommonTheme(commonTheme(for: token))
  }

  static func characterCounter(count: Int,
                               limit: Int?,
                               token: ChatThemeToken,
                               isWarning: Bool = false,
                               font: Font? = .caption2) -> some View {
    NECommonCharacterCounterView(count: count,
                                 limit: limit,
                                 isWarning: isWarning,
                                 font: font)
      .neCommonTheme(commonTheme(for: token))
  }

  static func chevron(token: ChatThemeToken,
                      isEnabled: Bool = true,
                      font: Font? = .footnote.weight(.semibold)) -> some View {
    NECommonChevronView(isEnabled: isEnabled, font: font)
      .neCommonTheme(commonTheme(for: token))
  }

  static func iconButton(systemImageName: String,
                         accessibilityLabel: String,
                         token: ChatThemeToken,
                         isEnabled: Bool = true,
                         size: CGSize = CGSize(width: 24, height: 24),
                         font: Font? = nil,
                         foregroundColor: Color? = nil,
                         action: @escaping () -> Void) -> some View {
    NECommonIconButton(systemImageName: systemImageName,
                       accessibilityLabel: accessibilityLabel,
                       isEnabled: isEnabled,
                       size: size,
                       font: font,
                       foregroundColor: foregroundColor,
                       action: action)
      .neCommonTheme(commonTheme(for: token))
  }

  static func iconButton(imageName: String,
                         bundle: Bundle? = NEChatUIKitSwiftUIBundle.bundle,
                         accessibilityLabel: String,
                         token: ChatThemeToken,
                         renderingMode: NECommonImageRenderingMode = .template,
                         isEnabled: Bool = true,
                         size: CGSize = CGSize(width: 24, height: 24),
                         font: Font? = nil,
                         foregroundColor: Color? = nil,
                         action: @escaping () -> Void) -> some View {
    NECommonIconButton(imageName: imageName,
                       bundle: bundle,
                       renderingMode: renderingMode,
                       accessibilityLabel: accessibilityLabel,
                       isEnabled: isEnabled,
                       size: size,
                       font: font,
                       foregroundColor: foregroundColor,
                       action: action)
      .neCommonTheme(commonTheme(for: token))
  }

  static func commonIconButton(imageName: String,
                               accessibilityLabel: String,
                               token: ChatThemeToken,
                               renderingMode: NECommonImageRenderingMode = .template,
                               isEnabled: Bool = true,
                               size: CGSize = CGSize(width: 24, height: 24),
                               font: Font? = nil,
                               foregroundColor: Color? = nil,
                               action: @escaping () -> Void) -> some View {
    NECommonIconButton(imageName: imageName,
                       bundle: NEBaseUIKitSwiftUIBundle.bundle,
                       renderingMode: renderingMode,
                       accessibilityLabel: accessibilityLabel,
                       isEnabled: isEnabled,
                       size: size,
                       font: font,
                       foregroundColor: foregroundColor,
                       action: action)
      .neCommonTheme(commonTheme(for: token))
  }

  static func iconView(systemImageName: String,
                       token: ChatThemeToken,
                       isEnabled: Bool = true,
                       size: CGSize? = nil,
                       font: Font? = nil,
                       foregroundColor: Color? = nil,
                       accessibilityLabel: String? = nil) -> some View {
    NECommonIconView(systemImageName: systemImageName,
                     isEnabled: isEnabled,
                     size: size,
                     font: font,
                     foregroundColor: foregroundColor,
                     accessibilityLabel: accessibilityLabel)
      .neCommonTheme(commonTheme(for: token))
  }

  /// Icon view that loads an image from the asset catalog by name (instead of SF Symbol).
  static func iconView(imageName: String,
                       token: ChatThemeToken,
                       renderingMode: NECommonImageRenderingMode = .template,
                       isEnabled: Bool = true,
                       size: CGSize? = nil,
                       font: Font? = nil,
                       foregroundColor: Color? = nil,
                       accessibilityLabel: String? = nil) -> some View {
    NECommonIconView(imageName: imageName,
                     bundle: NEChatUIKitSwiftUIBundle.bundle,
                     renderingMode: renderingMode,
                     isEnabled: isEnabled,
                     size: size,
                     font: font,
                     foregroundColor: foregroundColor,
                     accessibilityLabel: accessibilityLabel)
      .neCommonTheme(commonTheme(for: token))
  }

  static func iconView(resource: NECommonImageResource,
                       token: ChatThemeToken,
                       isEnabled: Bool = true,
                       size: CGSize? = nil,
                       font: Font? = nil,
                       foregroundColor: Color? = nil,
                       accessibilityLabel: String? = nil) -> some View {
    NECommonIconView(imageName: resource.imageName,
                     bundle: resource.bundle,
                     renderingMode: resource.renderingMode,
                     isEnabled: isEnabled,
                     size: size,
                     font: font,
                     foregroundColor: foregroundColor,
                     accessibilityLabel: accessibilityLabel)
      .neCommonTheme(commonTheme(for: token))
  }

  static func commonIconView(imageName: String,
                             token: ChatThemeToken,
                             renderingMode: NECommonImageRenderingMode = .template,
                             isEnabled: Bool = true,
                             size: CGSize? = nil,
                             font: Font? = nil,
                             foregroundColor: Color? = nil,
                             accessibilityLabel: String? = nil) -> some View {
    NECommonIconView(imageName: imageName,
                     bundle: NEBaseUIKitSwiftUIBundle.bundle,
                     renderingMode: renderingMode,
                     isEnabled: isEnabled,
                     size: size,
                     font: font,
                     foregroundColor: foregroundColor,
                     accessibilityLabel: accessibilityLabel)
      .neCommonTheme(commonTheme(for: token))
  }

  static func actionButton(title: String,
                           token: ChatThemeToken,
                           systemImageName: String? = nil,
                           style: NECommonActionButtonStyle = .primary,
                           isEnabled: Bool = true,
                           isLoading: Bool = false,
                           loadingTitle: String? = nil,
                           minHeight: CGFloat? = nil,
                           action: @escaping () -> Void) -> some View {
    NECommonActionButton(title: title,
                         systemImageName: systemImageName,
                         style: style,
                         isEnabled: isEnabled,
                         isLoading: isLoading,
                         loadingTitle: loadingTitle,
                         minHeight: minHeight,
                         action: action)
      .neCommonTheme(commonTheme(for: token))
  }

  static func actionButton(title: String,
                           token: ChatThemeToken,
                           imageName: String,
                           bundle: Bundle? = NEChatUIKitSwiftUIBundle.bundle,
                           renderingMode: NECommonImageRenderingMode = .template,
                           style: NECommonActionButtonStyle = .primary,
                           isEnabled: Bool = true,
                           isLoading: Bool = false,
                           loadingTitle: String? = nil,
                           minHeight: CGFloat? = nil,
                           action: @escaping () -> Void) -> some View {
    NECommonActionButton(title: title,
                         imageName: imageName,
                         bundle: bundle,
                         renderingMode: renderingMode,
                         style: style,
                         isEnabled: isEnabled,
                         isLoading: isLoading,
                         loadingTitle: loadingTitle,
                         minHeight: minHeight,
                         action: action)
      .neCommonTheme(commonTheme(for: token))
  }

  static func segmentedControl<ID: Hashable>(options: [NECommonSegmentedOption<ID>],
                                             selection: Binding<ID>,
                                             token: ChatThemeToken,
                                             height: CGFloat = 32,
                                             spacing: CGFloat = 8,
                                             allowsHorizontalScroll: Bool = true) -> some View {
    NECommonSegmentedControlView(options: options,
                                 selection: selection,
                                 height: height,
                                 spacing: spacing,
                                 allowsHorizontalScroll: allowsHorizontalScroll)
      .neCommonTheme(commonTheme(for: token))
  }

  static func inlineEmptyView(title: String,
                              token: ChatThemeToken,
                              systemImageName: String? = nil,
                              message: String? = nil) -> some View {
    NECommonInlineEmptyView(title: title,
                            systemImageName: systemImageName,
                            message: message)
      .neCommonTheme(commonTheme(for: token))
  }

  static func inlineEmptyView(title: String,
                              token: ChatThemeToken,
                              imageKind: NECommonEmptyImageKind,
                              message: String? = nil) -> some View {
    NECommonInlineEmptyView(title: title,
                            imageKind: imageKind,
                            message: message)
      .neCommonTheme(commonTheme(for: token))
  }

  static func inlineEmptyView(title: String,
                              token: ChatThemeToken,
                              imageName: String,
                              bundle: Bundle? = NEChatUIKitSwiftUIBundle.bundle,
                              message: String? = nil) -> some View {
    NECommonInlineEmptyView(title: title,
                            imageName: imageName,
                            bundle: bundle,
                            renderingMode: .original,
                            message: message)
      .neCommonTheme(commonTheme(for: token))
  }

  static func mediaPlaceholderImageName(token: ChatThemeToken) -> String {
    NECommonPlaceholderImage.mediaImageName(styleMode: commonStyleMode(for: token))
  }

  static func searchField<Trailing: View>(text: Binding<String>,
                                          placeholder: String,
                                          token: ChatThemeToken,
                                          height: CGFloat = 34,
                                          onSubmit: (() -> Void)? = nil,
                                          @ViewBuilder trailing: @escaping () -> Trailing) -> some View {
    NECommonSearchFieldView(text: text,
                            placeholder: placeholder,
                            height: height,
                            onSubmit: onSubmit,
                            trailingContent: trailing)
      .neCommonTheme(inputTheme(for: token, background: token.searchFieldBackground))
  }

  static func searchField(text: Binding<String>,
                          placeholder: String,
                          token: ChatThemeToken,
                          height: CGFloat = 34,
                          onSubmit: (() -> Void)? = nil) -> some View {
    NECommonSearchFieldView(text: text,
                            placeholder: placeholder,
                            height: height,
                            onSubmit: onSubmit)
      .neCommonTheme(inputTheme(for: token, background: token.searchFieldBackground))
  }

  static func formTextField(title: String? = nil,
                            text: Binding<String>,
                            placeholder: String,
                            token: ChatThemeToken,
                            error: String? = nil,
                            isEnabled: Bool = true,
                            submitLabel: SubmitLabel = .done,
                            axis: Axis = .horizontal,
                            horizontalPadding: CGFloat = 14,
                            verticalPadding: CGFloat = 10,
                            minHeight: CGFloat? = nil,
                            backgroundCornerRadius: CGFloat? = nil,
                            characterLimit: Int? = nil,
                            onSubmit: (() -> Void)? = nil) -> some View {
    NECommonFormTextFieldView(title: title,
                              text: text,
                              placeholder: placeholder,
                              error: error,
                              isEnabled: isEnabled,
                              submitLabel: submitLabel,
                              axis: axis,
                              horizontalPadding: horizontalPadding,
                              verticalPadding: verticalPadding,
                              minHeight: minHeight,
                              backgroundCornerRadius: backgroundCornerRadius,
                              characterLimit: characterLimit,
                              onSubmit: onSubmit)
      .neCommonTheme(inputTheme(for: token, background: token.inputFieldBackground))
  }

  static func settingRow<Accessory: View>(title: String,
                                          value: String? = nil,
                                          subtitle: String? = nil,
                                          token: ChatThemeToken,
                                          isEnabled: Bool = true,
                                          minHeight: CGFloat = 50,
                                          leadingPadding: CGFloat? = nil,
                                          trailingPadding: CGFloat? = nil,
                                          verticalPadding: CGFloat? = nil,
                                          titleLineLimit: Int = 2,
                                          subtitleLineLimit: Int = 2,
                                          action: (() -> Void)? = nil,
                                          @ViewBuilder accessory: @escaping () -> Accessory) -> some View {
    NECommonSettingRowView(title: title,
                           subtitle: subtitle,
                           value: value,
                           isEnabled: isEnabled,
                           minHeight: minHeight,
                           leadingPadding: leadingPadding,
                           trailingPadding: trailingPadding,
                           verticalPadding: verticalPadding,
                           titleLineLimit: titleLineLimit,
                           subtitleLineLimit: subtitleLineLimit,
                           action: action,
                           accessory: accessory)
      .neCommonTheme(rowTheme(for: token))
  }

  static func settingRow(title: String,
                         value: String? = nil,
                         subtitle: String? = nil,
                         token: ChatThemeToken,
                         isEnabled: Bool = true,
                         minHeight: CGFloat = 50,
                         leadingPadding: CGFloat? = nil,
                         trailingPadding: CGFloat? = nil,
                         verticalPadding: CGFloat? = nil,
                         titleLineLimit: Int = 2,
                         subtitleLineLimit: Int = 2,
                         action: (() -> Void)? = nil) -> some View {
    settingRow(title: title,
               value: value,
               subtitle: subtitle,
               token: token,
               isEnabled: isEnabled,
               minHeight: minHeight,
               leadingPadding: leadingPadding,
               trailingPadding: trailingPadding,
               verticalPadding: verticalPadding,
               titleLineLimit: titleLineLimit,
               subtitleLineLimit: subtitleLineLimit,
               action: action) {
      NECommonChevronView(isEnabled: isEnabled)
    }
  }

  static func settingToggleRow(title: String,
                               subtitle: String? = nil,
                               isOn: Binding<Bool>,
                               token: ChatThemeToken,
                               isEnabled: Bool = true,
                               minHeight: CGFloat = 50,
                               leadingPadding: CGFloat? = nil,
                               trailingPadding: CGFloat? = nil,
                               verticalPadding: CGFloat? = nil,
                               titleLineLimit: Int = 2,
                               subtitleLineLimit: Int = 2) -> some View {
    NECommonSettingToggleRowView(title: title,
                                 subtitle: subtitle,
                                 isOn: isOn,
                                 isEnabled: isEnabled,
                                 minHeight: minHeight,
                                 leadingPadding: leadingPadding,
                                 trailingPadding: trailingPadding,
                                 verticalPadding: verticalPadding,
                                 titleLineLimit: titleLineLimit,
                                 subtitleLineLimit: subtitleLineLimit)
      .neCommonTheme(rowTheme(for: token))
  }

  static func emptyView(token: ChatThemeToken,
                        titleKey: String = "chat_empty",
                        fallbackTitle: String? = nil,
                        imageKind: NECommonEmptyImageKind = .generic) -> some View {
    NECommonEmptyStateView(
      state: NECommonEmptyState(
        titleKey: titleKey,
        fallbackTitle: fallbackTitle ?? NEChatUIKitSwiftUIBundle.localized(titleKey, value: "No messages"),
        imageKind: imageKind
      )
    )
    .neCommonTheme(commonTheme(for: token))
  }

  static func errorView(_ error: NEChatKitErrorState,
                        token: ChatThemeToken,
                        retry: (() -> Void)? = nil) -> some View {
    errorView(message: error.message, token: token, retry: retry)
  }

  static func errorView(message: String,
                        token: ChatThemeToken,
                        retry: (() -> Void)? = nil) -> some View {
    NECommonErrorStateView(
      state: NECommonErrorState(
        textKey: "chat_error",
        fallbackText: message,
        severity: .warning,
        retryable: retry != nil
      ),
      retry: retry
    )
    .neCommonTheme(commonTheme(for: token))
  }

  private static func commonStyleMode(for token: ChatThemeToken) -> NECommonStyleMode {
    token.styleMode == .fun ? .fun : .normal
  }

  static func blockingLoading(id: String,
                              isPresented: Bool,
                              fallbackText: String? = nil,
                              showsScrim: Bool = true,
                              blocksInteraction: Bool = true) -> NECommonBlockingLoadingState? {
    guard isPresented else {
      return nil
    }
    return NECommonBlockingLoadingState(
      id: id,
      textKey: nil,
      fallbackText: fallbackText ?? NEChatUIKitSwiftUIBundle.localized("loading", value: "Loading"),
      showsScrim: showsScrim,
      blocksInteraction: blocksInteraction
    )
  }
}

private struct OptionalForegroundColorModifier: ViewModifier {
  let color: Color?

  func body(content: Content) -> some View {
    if let color {
      content.foregroundColor(color)
    } else {
      content
    }
  }
}

private struct OptionalAccessibilityLabelModifier: ViewModifier {
  let label: String?

  func body(content: Content) -> some View {
    if let label {
      content.accessibilityLabel(label)
    } else {
      content
    }
  }
}

enum BotSubSessionWindowUIStrings {
  static var emptyName: String {
    NEChatUIKitSwiftUIBundle.localized("bot_sub_session_input_name", value: "Please enter a name")
  }
  static var networkError: String {
    NEBaseUIKitSwiftUIBundle.localized("network_error", fallback: "No Network")
  }
  static var renameFailed: String {
    NEChatUIKitSwiftUIBundle.localized("bot_sub_session_rename_failed", value: "Failed to rename. Please try again")
  }
  static var deleteFailed: String {
    NEChatUIKitSwiftUIBundle.localized("bot_sub_session_delete_failed", value: "Failed to delete. Please try again")
  }
}

/// A single operation's UI policy, captured only for its original callback.
/// It owns neither a request nor a VM/source lease.
@MainActor
struct BotSubSessionWindowRequestUI {
  let toastTarget: ChatToastPresentationTarget
  let isCurrentSource: @MainActor () -> Bool
  var origin: ChatToastOrigin { toastTarget.origin }
}

// MARK: - Bot dialogs hosted by the current window

/// Visual content only: the original caller owns name, request and operations.
struct BotSubSessionWindowRenameDialog: View {
  @Binding var name: String
  let origin: ChatToastOrigin
  let toast: ChatToastState?
  let token: ChatThemeToken
  let windowSize: CGSize
  let onCancel: () -> Void
  let onSave: () -> Void
  let onDismissToast: (ChatToastState) -> Void
  @State private var isFocused = false

  private var currentToast: ChatToastState? {
    guard let toast, toast.presentationTarget?.origin == origin else { return nil }
    return toast
  }

  private var windowToast: ChatToastState? {
    guard let toast = currentToast, case .window? = toast.presentationTarget else { return nil }
    return toast
  }

  var body: some View {
    BotSubSessionWindowCard(windowSize: windowSize, onCancel: onCancel) {
      VStack(spacing: 0) {
        Text(NEChatUIKitSwiftUIBundle.localized("bot_sub_session_rename_conversation", value: "Rename conversation"))
          .font(.system(size: 20, weight: .semibold))
          .foregroundColor(token.incomingTextColor)
          .multilineTextAlignment(.center)
          .accessibilityAddTraits(.isHeader)
        NEChatLimitedTextField(
          botSubSessionRenameText: $name,
          isFocused: $isFocused,
          textColor: token.incomingTextColor,
          onSubmit: onSave
        )
        .frame(height: 48)
        .background(Color.white)
        .overlay {
          RoundedRectangle(cornerRadius: 8, style: .continuous)
            .strokeBorder(NEUIKitSwiftUIStyle.ColorToken.normalTheme, lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(.top, 24)
        HStack(spacing: 24) {
          BotSubSessionWindowButton(title: NEChatUIKitSwiftUIBundle.localized("cancel", value: "Cancel"),
            foreground: token.incomingTextColor, background: NEUIKitSwiftUIStyle.ColorToken.back,
            height: 42, action: onCancel)
          BotSubSessionWindowButton(title: NEChatUIKitSwiftUIBundle.localized("bot_sub_session_save", value: "Save"),
            foreground: .white, background: token.accentColor,
            height: 42, action: onSave)
        }.padding(.top, 16)
      }
    }
    .overlay {
      BotSubSessionOwnedToastCanvas(toast: windowToast, onDismiss: onDismissToast)
    }
    .onAppear {
      isFocused = currentToast?.presentationTarget?.endsRenameFocus != true
    }
    .onChange(of: currentToast?.id) { _ in
      // Fun List's original source toast ends only this exact rename's editing.
      if currentToast?.presentationTarget?.endsRenameFocus == true { isFocused = false }
    }
    .onDisappear { isFocused = false }
  }
}

struct BotSubSessionWindowDeleteDialog: View {
  let title: String
  let message: String
  let token: ChatThemeToken
  let windowSize: CGSize
  let onCancel: () -> Void
  let onDelete: () -> Void

  var body: some View {
    BotSubSessionWindowCard(windowSize: windowSize, onCancel: onCancel) {
      VStack(spacing: 0) {
        Text(title).font(.system(size: 20, weight: .semibold))
          .foregroundColor(token.incomingTextColor).multilineTextAlignment(.center)
          .accessibilityAddTraits(.isHeader)
        Text(message).font(.system(size: 16))
          .foregroundColor(token.secondaryTextColor).multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true).padding(.top, 16)
        HStack(spacing: 24) {
          BotSubSessionWindowButton(title: NEChatUIKitSwiftUIBundle.localized("cancel", value: "Cancel"),
            foreground: token.incomingTextColor, background: NEUIKitSwiftUIStyle.ColorToken.back,
            height: 48, action: onCancel)
          BotSubSessionWindowButton(title: NEChatUIKitSwiftUIBundle.localized("operation_delete", value: "Delete"),
            foreground: .white, background: token.accentColor,
            height: 48, action: onDelete)
        }.padding(.top, 16)
      }
    }
  }
}

private struct BotSubSessionWindowCard<Content: View>: View {
  let windowSize: CGSize
  let onCancel: () -> Void
  @ViewBuilder let content: () -> Content

  var body: some View {
    ZStack(alignment: .topLeading) {
      Rectangle().fill(Color.black.opacity(0.4))
        .contentShape(Rectangle()).onTapGesture { }
        .accessibilityHidden(true)
      content()
        .padding(.horizontal, 24).padding(.vertical, 16)
        .frame(width: windowSize.width * 0.7)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .position(x: windowSize.width / 2, y: windowSize.height / 2 - 40)
    }
    .frame(width: windowSize.width, height: windowSize.height)
    .ignoresSafeArea(.container)
    .ignoresSafeArea(.keyboard)
    .accessibilityAction(.escape, onCancel)
  }
}

private struct BotSubSessionWindowButton: View {
  let title: String
  let foreground: Color
  let background: Color
  let height: CGFloat
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Text(title).font(.system(size: 16)).foregroundColor(foreground)
        .frame(maxWidth: .infinity).frame(height: height)
        .background(background).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }.buttonStyle(.plain)
  }
}

/// Installed on the original source root or on the full window modal, never a form row.
struct BotSubSessionOwnedToastCanvas: View {
  let toast: ChatToastState?
  let onDismiss: (ChatToastState) -> Void

  var body: some View {
    GeometryReader { geometry in
      if let toast, let target = toast.presentationTarget,
         geometry.size.width.isFinite, geometry.size.height.isFinite,
         geometry.size.width > 0, geometry.size.height > 0 {
        BotSubSessionOwnedToast(toast: toast, duration: target.duration,
          sourceSize: geometry.size, onDismiss: onDismiss)
          .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
          .id(toast.id)
      }
    }
  }
}

/// Only visual opacity/phase is local; no copy of the desired toast or route is stored.
@MainActor
private struct BotSubSessionOwnedToast: View {
  let toast: ChatToastState
  let duration: TimeInterval
  let sourceSize: CGSize
  let onDismiss: (ChatToastState) -> Void
  @State private var opacity: Double = 0
  @State private var dismissRequested = false

  var body: some View {
    BotSubSessionToastTextLayout(maxTextSize: CGSize(width: sourceSize.width * 0.8,
      height: sourceSize.height * 0.8)) {
      Text(toast.message).font(.system(size: 16))
        .foregroundColor(.white).multilineTextAlignment(.leading)
        .lineLimit(nil).truncationMode(.tail)
    }
    .padding(10)
    .background(Color.black.opacity(0.8))
    .clipShape(RoundedRectangle(cornerRadius: 10, style: .circular))
    .opacity(opacity)
    .contentShape(RoundedRectangle(cornerRadius: 10, style: .circular))
    .onTapGesture { dismissRequested = true }
    .accessibilityAction { dismissRequested = true }
    .task(id: dismissRequested) {
      if !dismissRequested {
        withAnimation(.easeOut(duration: 0.2)) { opacity = 1 }
        guard await wait(0.2 + duration) else { return }
      }
      withAnimation(.easeIn(duration: 0.2)) { opacity = 0 }
      guard await wait(0.2) else { return }
      onDismiss(toast)
    }
  }

  private func wait(_ seconds: TimeInterval) async -> Bool {
    do { try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
    catch { return false }
    return !Task.isCancelled
  }
}

/// UILabel's intrinsic short-message width with the original maximum text bounds.
private struct BotSubSessionToastTextLayout: Layout {
  let maxTextSize: CGSize
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let text = subviews.first else { return .zero }
    let intrinsic = text.sizeThatFits(.unspecified)
    let width = min(intrinsic.width, maxTextSize.width)
    let measured = text.sizeThatFits(.init(width: width, height: maxTextSize.height))
    return CGSize(width: min(width, measured.width), height: min(maxTextSize.height, measured.height))
  }
  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    subviews.first?.place(at: bounds.origin,
      proposal: .init(width: bounds.width, height: bounds.height))
  }
}
