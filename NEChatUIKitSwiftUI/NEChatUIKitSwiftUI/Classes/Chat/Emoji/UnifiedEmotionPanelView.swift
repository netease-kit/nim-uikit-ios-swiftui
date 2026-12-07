// Copyright (c) 2026 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import NEBaseUIKitSwiftUI
import SwiftUI
import UIKit

public struct UnifiedEmotionPanelView: View {
  @Binding private var selection: ChatEmotionSelection
  public let emojis: [ChatEmojiState]
  public let token: ChatThemeToken
  public let resetRevision: Int
  public let onEmojiSelect: (ChatEmojiState) -> Void
  public let onEmojiDelete: () -> Void
  public let onSend: () -> Void

  @State private var selectedPage = 0

  private static let pageCapacity = 20
  private let pageViewHeight: CGFloat = 159
  private let pageIndicatorHeight: CGFloat = 10
  private let barHeight: CGFloat = 35
  private let sendButtonSize = CGSize(width: 60, height: 32)
  private let pageHorizontalPadding: CGFloat = 8

  public init(selection: Binding<ChatEmotionSelection>,
              emojis: [ChatEmojiState],
              token: ChatThemeToken,
              resetRevision: Int = 0,
              onEmojiSelect: @escaping (ChatEmojiState) -> Void,
              onEmojiDelete: @escaping () -> Void,
              onSend: @escaping () -> Void) {
    _selection = selection
    self.emojis = emojis
    self.token = token
    self.resetRevision = resetRevision
    self.onEmojiSelect = onEmojiSelect
    self.onEmojiDelete = onEmojiDelete
    self.onSend = onSend
  }

  public var body: some View {
    VStack(spacing: 0) {
      TabView(selection: $selectedPage) {
        ForEach(Array(emojiPages.enumerated()), id: \.offset) { index, items in
          emojiPageView(items)
            .tag(index)
        }
      }
      .tabViewStyle(.page(indexDisplayMode: .never))
      .frame(height: pageViewHeight)

      pageIndicator
        .frame(height: pageIndicatorHeight)

      bottomBar
        .frame(height: barHeight)
    }
    .offset(y: token.emotionPanelVerticalOffset)
    .frame(height: token.panelMaxHeight, alignment: .top)
    .background(token.inputBackground)
    .modifier(EmotionPanelContentClippingModifier(
      clipsContent: token.emotionPanelVerticalOffset >= 0
    ))
    .transaction { transaction in
      transaction.disablesAnimations = true
      transaction.animation = nil
    }
    .onAppear {
      normalizeSelection()
    }
    .onChange(of: selectedPage) { page in
      updateSelection(forPage: page)
    }
    .onChange(of: selection) { _ in
      syncSelectedPage()
    }
    .onChange(of: emojis) { _ in
      normalizeSelection()
    }
    .onChange(of: resetRevision) { _ in
      resetToFirstPage()
    }
  }

  private var emojiPages: [[ChatEmojiState]] {
    guard !emojis.isEmpty else { return [[]] }
    return stride(from: 0, to: emojis.count, by: Self.pageCapacity).map { start in
      Array(emojis[start ..< min(start + Self.pageCapacity, emojis.count)])
    }
  }

  private var pageCount: Int {
    emojiPages.count
  }

  private func emojiPageView(_ items: [ChatEmojiState]) -> some View {
    let columns = Array(repeating: GridItem(.flexible(minimum: 43), spacing: 0), count: 7)
    return LazyVGrid(columns: columns, spacing: 3) {
      ForEach(items) { emoji in
        Button {
          onEmojiSelect(emoji)
        } label: {
          emojiContent(emoji)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("id.emoji.\(emoji.id)")
        .accessibilityLabel(emoji.accessibilityLabel)
      }

      ForEach(0 ..< max(0, Self.pageCapacity - items.count - 1), id: \.self) { _ in
        Color.clear.frame(height: 43)
      }

      Button(action: onEmojiDelete) {
        deleteContent
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("id.emoji.delete")
      .accessibilityLabel(NEChatUIKitSwiftUIBundle.localized("delete", value: "Delete"))
    }
    .padding(.horizontal, pageHorizontalPadding)
    .padding(.top, 14)
    .padding(.bottom, 10)
    .frame(height: pageViewHeight, alignment: .top)
  }

  @ViewBuilder
  private func emojiContent(_ emoji: ChatEmojiState) -> some View {
    if let imageName = emoji.imageName,
       let image = MessageEmoticonCatalog.shared.image(named: imageName) {
      image
        .resizable()
        .scaledToFit()
        .frame(width: 30, height: 30)
        .frame(height: 43)
        .frame(maxWidth: .infinity)
    } else {
      Text(emoji.text)
        .font(.system(size: 18, weight: .medium))
        .lineLimit(1)
        .frame(height: 43)
        .frame(maxWidth: .infinity)
    }
  }

  @ViewBuilder
  private var deleteContent: some View {
    if let image = MessageEmoticonCatalog.shared.image(named: "Emoji/emoji_del_normal@2x.png") {
      image
        .resizable()
        .scaledToFit()
        .frame(width: 28, height: 22)
        .frame(height: 43)
        .frame(maxWidth: .infinity)
    } else {
      Image(systemName: "delete.left")
        .font(.system(size: 18, weight: .medium))
        .foregroundColor(token.secondaryTextColor)
        .frame(height: 43)
        .frame(maxWidth: .infinity)
    }
  }

  private var pageIndicator: some View {
    let currentPage = min(selection.page, pageCount - 1)
    return GeometryReader { geometry in
      ScrollViewReader { proxy in
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 5) {
            ForEach(0 ..< pageCount, id: \.self) { index in
              Circle()
                .fill(index == currentPage ? token.accentColor : token.secondaryTextColor.opacity(0.25))
                .frame(width: 5, height: 5)
                .id(pageIndicatorID(index))
                .accessibilityIdentifier("id.emoji.page.\(index)")
                .accessibilityValue(index == currentPage
                  ? NEChatUIKitSwiftUIBundle.localized("selected", value: "Selected")
                  : "")
            }
          }
          .frame(minWidth: geometry.size.width)
        }
        .onAppear {
          proxy.scrollTo(pageIndicatorID(currentPage), anchor: .center)
        }
        .onChange(of: currentPage) { page in
          withAnimation(nil) {
            proxy.scrollTo(pageIndicatorID(page), anchor: .center)
          }
        }
      }
    }
  }

  private func pageIndicatorID(_ page: Int) -> String {
    "emoji.\(page)"
  }

  private var bottomBar: some View {
    HStack(spacing: 0) {
      Spacer(minLength: 0)
      Button(action: onSend) {
        Text(NEChatUIKitSwiftUIBundle.localized("chat_send", value: "Send"))
          .font(.system(size: 14))
          .foregroundColor(token.primaryButtonTextColor)
          .frame(width: sendButtonSize.width, height: sendButtonSize.height)
          .background(token.accentColor)
          .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("id.emoji.send")
      .padding(.trailing, 8)
    }
    .padding(.horizontal, 10)
  }

  private func normalizeSelection() {
    let normalizedPage = max(0, min(selection.page, pageCount - 1))
    if selection.page != normalizedPage {
      selection = ChatEmotionSelection(page: normalizedPage)
    }
    if selectedPage != normalizedPage {
      selectedPage = normalizedPage
    }
  }

  private func resetToFirstPage() {
    selection = ChatEmotionSelection()
    selectedPage = 0
  }

  private func updateSelection(forPage page: Int) {
    let normalizedPage = max(0, min(page, pageCount - 1))
    if selection.page != normalizedPage {
      selection = ChatEmotionSelection(page: normalizedPage)
    }
  }

  private func syncSelectedPage() {
    let page = max(0, min(selection.page, pageCount - 1))
    if selectedPage != page {
      selectedPage = page
    }
  }
}

private struct EmotionPanelContentClippingModifier: ViewModifier {
  let clipsContent: Bool

  @ViewBuilder
  func body(content: Content) -> some View {
    if clipsContent {
      content.clipped()
    } else {
      content
    }
  }
}
