// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import NEBaseUIKitSwiftUI
import SwiftUI
import UIKit

public struct MessageOperationMenu: View {
  fileprivate static let maxColumnCount = 5
  // Keep a compact operation cell while preserving five buttons on one row.
  // Keep the five-column menu width at 278pt while tightening each action's
  // visual footprint inside its existing column.
  fileprivate static let itemWidth: CGFloat = 50
  fileprivate static let menuColumnWidth: CGFloat = 54
  fileprivate static let itemSpacing: CGFloat = 2
  fileprivate static let itemHeight: CGFloat = 56
  fileprivate static let horizontalPadding: CGFloat = 4
  fileprivate static let verticalPadding: CGFloat = 8

  public var menu: OperationMenuState
  public var token: ChatThemeToken
  public var onSelect: (MessageOperation, String) -> Void
  public var onDismiss: (() -> Void)?

  public init(menu: OperationMenuState,
              token: ChatThemeToken,
              onSelect: @escaping (MessageOperation, String) -> Void,
              onDismiss: (() -> Void)? = nil) {
    self.menu = menu
    self.token = token
    self.onSelect = onSelect
    self.onDismiss = onDismiss
  }

  public var body: some View {
    operationGrid
      .frame(
        width: Self.preferredSize(itemCount: menu.descriptors.count).width,
        height: Self.preferredSize(itemCount: menu.descriptors.count).height
      )
      .background(token.floatingPanelBackground)
      .clipShape(RoundedRectangle(cornerRadius: token.floatingPanelCornerRadius, style: .continuous))
      .shadow(color: Color.black.opacity(0.18), radius: 8, x: 0, y: 4)
      .accessibilityElement(children: .contain)
      .onAppear {
        guard let onDismiss else { return }
        NECommonPageModalCenter.shared.activate(dismiss: onDismiss)
      }
      .onDisappear { NECommonPageModalCenter.shared.deactivate() }
  }

  @ViewBuilder
  private var operationGrid: some View {
    let columns = Array(
      repeating: GridItem(.fixed(Self.itemWidth), spacing: Self.itemSpacing),
      count: operationGridColumnCount
    )
    LazyVGrid(columns: columns, spacing: 0) {
      ForEach(menu.descriptors) { descriptor in
        Button {
          onSelect(descriptor.operation, menu.messageId)
        } label: {
          MessageOperationItemView(descriptor: descriptor, token: token)
        }
        .buttonStyle(.plain)
        .disabled(!descriptor.isEnabled)
      }
    }
    .padding(.horizontal, operationGridInset)
    .padding(.vertical, Self.verticalPadding)
  }

  public static func preferredSize(itemCount: Int) -> CGSize {
    let count = max(1, itemCount)
    let columns = columnCount(for: count)
    let rows = Int(ceil(Double(count) / Double(max(1, columns))))
    return CGSize(
      width: operationMenuWidth(for: count),
      height: CGFloat(rows) * itemHeight + verticalPadding * 2
    )
  }

  public static func preferredSize(menu: OperationMenuState) -> CGSize {
    preferredSize(itemCount: menu.descriptors.count)
  }

  private static func operationMenuWidth(for itemCount: Int) -> CGFloat {
    let count = CGFloat(min(max(itemCount, 1), maxColumnCount))
    return count * menuColumnWidth + horizontalPadding * 2
  }

  private var operationGridInset: CGFloat {
    let count = CGFloat(operationGridColumnCount)
    let menuWidth = Self.operationMenuWidth(for: menu.descriptors.count)
    let contentWidth = menuWidth - Self.horizontalPadding * 2
    let occupiedWidth = count * Self.itemWidth + max(0, count - 1) * Self.itemSpacing
    return Self.horizontalPadding + max(0, (contentWidth - occupiedWidth) / 2)
  }

  private var operationGridColumnCount: Int {
    Self.columnCount(for: menu.descriptors.count)
  }

  private static func columnCount(for itemCount: Int) -> Int {
    min(max(1, itemCount), maxColumnCount)
  }
}

private struct MessageOperationItemView: View {
  var descriptor: ChatOperationDescriptor
  var token: ChatThemeToken

  var body: some View {
    let titleLayout = OperationTitleLayout(descriptor: descriptor)

    VStack(spacing: 2) {
      operationIcon

      Text(descriptor.title)
        .font(.system(size: titleLayout.fontSize))
        .foregroundColor(descriptor.isEnabled ? token.incomingTextColor : token.secondaryTextColor.opacity(0.65))
        .multilineTextAlignment(.center)
        .lineLimit(titleLayout.lineLimit)
        .minimumScaleFactor(titleLayout.minimumScaleFactor)
        .allowsTightening(titleLayout.allowsTightening)
        // Keep the complete operation title while the fixed column applies
        // the minimum scale factor; truncating here would drop final glyphs.
        .layoutPriority(titleLayout.lineLimit == 1 ? 1 : 0)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: MessageOperationMenu.itemWidth, height: 32, alignment: .top)
    }
    .frame(width: MessageOperationMenu.itemWidth, height: MessageOperationMenu.itemHeight)
    .contentShape(Rectangle())
    .opacity(descriptor.isEnabled ? 1 : 0.5)
  }

  @ViewBuilder
  private var operationIcon: some View {
    if let resource = descriptor.imageResource {
      NEChatCommonPresentation.iconView(
        resource: NECommonImageResource(
          imageName: resource.name,
          bundle: resource.bundle,
          renderingMode: .original
        ),
        token: token,
        isEnabled: descriptor.isEnabled,
        size: CGSize(width: 18, height: 18),
        accessibilityLabel: descriptor.title
      )
    } else if let imageName = descriptor.imageName {
      NEChatCommonPresentation.iconView(
        imageName: imageName,
        token: token,
        renderingMode: .original,
        isEnabled: descriptor.isEnabled,
        size: CGSize(width: 18, height: 18),
        accessibilityLabel: descriptor.title
      )
    } else {
      NEChatCommonPresentation.iconView(
        imageName: descriptor.operation.assetImageName,
        token: token,
        renderingMode: .original,
        isEnabled: descriptor.isEnabled,
        size: CGSize(width: 18, height: 18),
        accessibilityLabel: descriptor.title
      )
    }
  }
}

private struct OperationTitleLayout {
  let fontSize: CGFloat
  let lineLimit: Int
  let minimumScaleFactor: CGFloat
  let allowsTightening: Bool

  init(descriptor: ChatOperationDescriptor) {
    let isPlugin = descriptor.operation == .plugin
    let baseFontSize: CGFloat = isPlugin ? 11 : 14
    let minimumScaleFactor: CGFloat = isPlugin ? 0.65 : 0.8
    let baseFont = UIFont.systemFont(ofSize: baseFontSize)
    let textWidth = (descriptor.title as NSString).size(withAttributes: [.font: baseFont]).width
    let availableWidth = MessageOperationMenu.itemWidth

    // Keep short titles in the existing two-line cell, but scale titles that
    // only miss the fixed column by a few points instead of clipping them.
    if (isPlugin || textWidth > availableWidth) && textWidth * minimumScaleFactor <= availableWidth {
      self.fontSize = baseFontSize
      self.lineLimit = 1
      self.minimumScaleFactor = minimumScaleFactor
      self.allowsTightening = true
      return
    }

    let paragraphStyle = NSMutableParagraphStyle()
    paragraphStyle.lineBreakMode = .byCharWrapping
    var fontSize = baseFontSize
    while fontSize > 9 {
      let font = UIFont.systemFont(ofSize: fontSize)
      let measuredSize = (descriptor.title as NSString).boundingRect(
        with: CGSize(width: availableWidth, height: .greatestFiniteMagnitude),
        options: [.usesLineFragmentOrigin, .usesFontLeading],
        attributes: [.font: font, .paragraphStyle: paragraphStyle],
        context: nil
      )
      if measuredSize.height <= min(32, font.lineHeight * 2) {
        break
      }
      fontSize -= 0.5
    }

    self.fontSize = fontSize
    self.lineLimit = 2
    self.minimumScaleFactor = 1
    self.allowsTightening = false
  }
}

private extension MessageOperation {
  var assetImageName: String {
    switch self {
    case .copy:
      return "op_copy"
    case .delete:
      return "op_delete"
    case .revoke:
      return "op_recall"
    case .reply:
      return "op_replay"
    case .forward:
      return "op_forward"
    case .collect:
      return "op_collect"
    case .pin:
      return "op_pin"
    case .top:
      return "op_top"
    case .untop:
      return "op_untop"
    case .selectText:
      return "op_select"
    case .multiSelect:
      return "op_select"
    case .voiceToText:
      return "op_toText"
    case .earpiece:
      return "op_earpiece"
    case .speaker:
      return "op_speaker"
    case .readReceipt:
      return "chat_read_all"
    case .resend:
      return "sendMessage_failed"
    case .plugin:
      return "op_collection"
    }
  }
}
