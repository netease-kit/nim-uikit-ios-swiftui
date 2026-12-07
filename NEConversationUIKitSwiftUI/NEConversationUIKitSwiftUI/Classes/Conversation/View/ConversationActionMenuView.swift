// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import NEChatKit
import NEBaseUIKitSwiftUI
import SwiftUI

struct ConversationActionMenuView: View {
  let token: ConversationThemeToken
  let showScanQREntry: Bool
  let onSelect: (ConversationAction) -> Void

  private var actions: [ConversationAction] {
    var actions: [ConversationAction] = [.addFriend]
    if IMKitConfigCenter.shared.enableTeam {
      actions.append(contentsOf: [.joinTeam, .createDiscussion, .createSeniorTeam])
    }
    if showScanQREntry {
      actions.append(.scanQR)
    }
    return actions
  }

  var body: some View {
    ZStack(alignment: .topTrailing) {
      if token.styleMode == .fun {
        // FunPopListView places an 11pt rotated square above the menu's
        // top-right edge as its pointer.
        Rectangle()
          .fill(token.popoverBackground)
          .frame(width: 11, height: 11)
          .rotationEffect(.degrees(45))
          .offset(x: -19, y: -5)
      }

      VStack(alignment: .leading, spacing: 0) {
        ForEach(actions) { action in
          Button {
            onSelect(action)
          } label: {
            HStack(spacing: 6) {
              Image(ConversationImageResource.menuImageName(for: action, style: token.styleMode),
                    bundle: NEConversationUIKitSwiftUIBundle.bundle)
                .renderingMode(.original)
                .resizable()
                .scaledToFit()
                .frame(width: iconSize, height: iconSize)

              Text(title(for: action))
                .font(.system(size: 14))
                .foregroundColor(token.popoverTextColor)
                .lineLimit(1)
                .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, minHeight: token.popoverItemHeight, alignment: .leading)
            .padding(.leading, 15)
            .padding(.trailing, 4)
          }
          .buttonStyle(.plain)
        }
      }
      .frame(width: menuWidth)
      .padding(.vertical, 8)
      .background(token.popoverBackground,
                  in: RoundedRectangle(cornerRadius: 8, style: .continuous))
      .shadow(color: NEUIKitSwiftUIStyle.ColorToken.operationBorder.opacity(0.25),
              radius: 7,
              x: 0,
              y: 4)
    }
  }

  private var iconSize: CGFloat {
    // UIKit assets are 28px (@2x) for normal and 32px (@2x) for Fun.
    token.styleMode == .fun ? 16 : 14
  }

  private func title(for action: ConversationAction) -> String {
    switch action {
    case .addFriend:
      return NEConversationUIKitSwiftUIBundle.localized("add_friend", value: "Add Contacts")
    case .joinTeam:
      return NEBaseUIKitSwiftUIBundle.localized("join_team", fallback: "Join Team")
    case .createDiscussion:
      return NEConversationUIKitSwiftUIBundle.localized("create_discussion_group", value: "Create Discussion")
    case .createSeniorTeam:
      return NEConversationUIKitSwiftUIBundle.localized("create_senior_group", value: "Create Group")
    case .scanQR:
      return NEConversationUIKitSwiftUIBundle.localized("scan_qr", value: "Scan QR")
    }
  }

  private var menuWidth: CGFloat {
    NEAppLanguageUtil.getCurrentLanguage() == .english ? 180 : 122
  }
}
