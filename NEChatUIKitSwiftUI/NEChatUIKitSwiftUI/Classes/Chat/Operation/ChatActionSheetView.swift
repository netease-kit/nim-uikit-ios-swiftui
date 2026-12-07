// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be found in
// the LICENSE file.

import SwiftUI
import NEBaseUIKitSwiftUI

/// 底部动作菜单。
/// - 普通皮肤：对齐 Swift 的 `showActionSheet`（系统 action sheet：分组卡片 + 独立取消）；
/// - Fun 皮肤：对齐 Swift 的 `showCustomActionSheet`（底部整块白色面板 + 加粗分隔 + 取消行）。
public struct ChatActionSheetView: View {
  public var actions: [NECommonDialogAction]
  public var token: ChatThemeToken
  public var onSelect: (NECommonDialogAction) -> Void
  public var onCancel: () -> Void

  public init(actions: [NECommonDialogAction],
              token: ChatThemeToken,
              onSelect: @escaping (NECommonDialogAction) -> Void,
              onCancel: @escaping () -> Void) {
    self.actions = actions
    self.token = token
    self.onSelect = onSelect
    self.onCancel = onCancel
  }

  private var rows: [NECommonDialogAction] {
    actions.filter { $0.role != .cancel }
  }

  private var cancelRow: NECommonDialogAction? {
    actions.first { $0.role == .cancel }
  }

  private var isFun: Bool {
    token.styleMode == .fun
  }

  public var body: some View {
    ZStack(alignment: .bottom) {
      Color.black.opacity(0.25)
        .ignoresSafeArea()
        .onTapGesture(perform: onCancel)

      if isFun {
        funSheet
      } else {
        systemSheet
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    .ignoresSafeArea(edges: .bottom)
    .onAppear { NECommonModalLayer.shared.activate(dismiss: onCancel) }
    .onDisappear { NECommonModalLayer.shared.deactivate() }
    .transition(.opacity)
  }

  // MARK: - 普通皮肤（系统 action sheet 样式）

  private var systemSheet: some View {
    VStack(spacing: 8) {
      VStack(spacing: 0) {
        ForEach(rows, id: \.id) { action in
          systemActionRow(action)
          if action.id != rows.last?.id {
            separator
          }
        }
      }
      .background(token.floatingPanelBackground)
      .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

      if let cancelRow {
        Button {
          onSelect(cancelRow)
        } label: {
          Text(cancelRow.title)
            .font(.system(size: 20, weight: .semibold))
            .foregroundColor(Color(hex: 0x007AFF))
            .frame(maxWidth: .infinity)
            .frame(height: 57)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(token.floatingPanelBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
      }
    }
    .padding(.horizontal, 8)
    .padding(.bottom, 8)
  }

  /// iOS action sheet 的动作行：蓝色 20pt 文本，行高 57。
  private func systemActionRow(_ action: NECommonDialogAction) -> some View {
    Button {
      onSelect(action)
    } label: {
      Text(action.title)
        .font(.system(size: 20))
        .foregroundColor(action.role == .destructive ? token.warningColor : Color(hex: 0x007AFF))
        .frame(maxWidth: .infinity, alignment: .center)
        .frame(height: 57)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!action.isEnabled)
  }

  // MARK: - Fun 皮肤（Swift FunCustomActionSheet）

  private var funSheet: some View {
    VStack(spacing: 0) {
      ForEach(rows, id: \.id) { action in
        actionRow(action, height: 51)
        separator
      }

      // 取消前的加粗分隔
      Rectangle()
        .fill(Color(hex: 0xEFF1F2))
        .frame(height: 6)

      if let cancelRow {
        Button {
          onSelect(cancelRow)
        } label: {
          Text(cancelRow.title)
            .font(.system(size: 16))
            .foregroundColor(token.incomingTextColor)
            .frame(maxWidth: .infinity)
            .frame(height: 51)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
    }
    .frame(maxWidth: .infinity)
    .background(token.floatingPanelBackground)
    .clipShape(FunTopRoundedShape(radius: 12))
  }

  private func actionRow(_ action: NECommonDialogAction, height: CGFloat) -> some View {
    Button {
      onSelect(action)
    } label: {
      Text(action.title)
        .font(.system(size: 16))
        .foregroundColor(action.role == .destructive ? token.warningColor : token.incomingTextColor)
        .frame(maxWidth: .infinity, alignment: .center)
        .frame(height: height)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!action.isEnabled)
  }

  private var separator: some View {
    Rectangle()
      .fill(Color(hex: 0xDBE0E8))
      .frame(height: 0.5)
      .padding(.leading, 16)
  }
}

private struct FunTopRoundedShape: Shape {
  var radius: CGFloat

  func path(in rect: CGRect) -> Path {
    Path(UIBezierPath(roundedRect: rect,
                      byRoundingCorners: [.topLeft, .topRight],
                      cornerRadii: CGSize(width: radius, height: radius)).cgPath)
  }
}
