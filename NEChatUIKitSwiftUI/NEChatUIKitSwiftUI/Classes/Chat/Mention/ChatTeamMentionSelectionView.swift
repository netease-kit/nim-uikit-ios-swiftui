// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import NEBaseUIKitSwiftUI
import NEChatKit
import NIMSDK
import SwiftUI

public struct ChatTeamMentionSelectionView: View {
  private let request: ChatMentionSelectionRequest
  private let token: ChatThemeToken
  private let onComplete: (ChatMentionSelectionResult?) -> Void

  @StateObject private var viewModel: ChatTeamMentionSelectionViewModel

  @MainActor
  public init(request: ChatMentionSelectionRequest,
              token: ChatThemeToken,
              onComplete: @escaping (ChatMentionSelectionResult?) -> Void) {
    self.request = request
    self.token = token
    self.onComplete = onComplete
    _viewModel = StateObject(wrappedValue: ChatTeamMentionSelectionViewModel(request: request))
  }

  public var body: some View {
    ZStack(alignment: .top) {
      token.pageBackground
        .ignoresSafeArea()

      VStack(spacing: 0) {
        NECommonNavigationBarView(
          title: NEChatUIKitSwiftUIBundle.localized("user_select", value: "Select User"),
          backAction: { onComplete(nil) },
          backIcon: NECommonNavigationIconResource(
            assetName: "arrowDown",
            bundle: NEChatUIKitSwiftUIBundle.bundle
          ),
          backgroundColor: token.navigationBackground,
          separatorColor: token.dividerColor,
          showsSeparator: false
        )
        .neCommonTheme(commonToken)

        content
      }
    }
    .navigationBarBackButtonHidden(true)
    .toolbar(.hidden, for: .navigationBar)
    .onAppear { viewModel.loadIfNeeded() }
    .neCommonTransientOverlay(
      viewModel.toast,
      placement: .top,
      topPadding: 52,
      onDismiss: { viewModel.consumeToast($0) }
    ) { toast in
      ChatToastView(toast: toast, token: token)
    }
  }

  @ViewBuilder
  private var content: some View {
    switch viewModel.phase {
    case .idle, .loading:
      if viewModel.hasLoadedMembers {
        memberList
      } else {
        NEChatCommonPresentation.loadingView(token: token)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(token.pageBackground)
      }
    case let .failed(message):
      NECommonErrorStateView(
        state: NECommonErrorState(
          textKey: "network_error",
          fallbackText: message,
          severity: .warning,
          retryable: true
        ),
        retry: { viewModel.load() }
      )
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .neCommonTheme(commonToken)
      .background(token.pageBackground)
    case .loaded:
      memberList
    }
  }

  private var memberList: some View {
    ScrollView {
      LazyVStack(spacing: 0) {
        if request.allowsAllMembers {
          memberButton(
            title: NEChatUIKitSwiftUIBundle.localized("user_select_all", value: "All"),
            avatarURL: nil,
            avatarName: nil,
            avatarImageName: token.styleMode == .fun ? "fun_at_all" : "chat_at_all",
            hashID: ChatMentionTargetState.allMembersAccountId
          ) {
            onComplete(ChatMentionSelectionResult(targets: [
              ChatMentionTargetState(
                accountId: ChatMentionTargetState.allMembersAccountId,
                isAllMembers: true
              ),
            ]))
          }
        }

        ForEach(viewModel.visibleMembers) { member in
          memberButton(
            title: member.displayName,
            avatarURL: member.avatarURL,
            avatarName: member.avatarName,
            hashID: member.accountId
          ) {
            onComplete(ChatMentionSelectionResult(targets: [
              ChatMentionTargetState(
                accountId: member.accountId,
                displayName: member.mentionDisplayName
              ),
            ]))
          }
        }

        memberLoadStatus
      }
      .padding(.bottom, 12)
    }
    .transaction { transaction in
      transaction.animation = nil
    }
    .scrollDismissesKeyboard(.immediately)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(token.panelItemBackground)
  }

  @ViewBuilder
  private var memberLoadStatus: some View {
    if viewModel.isLoadingMembers {
      HStack {
        Spacer()
        ProgressView()
          .tint(token.accentColor)
        Spacer()
      }
      .frame(minHeight: 44)
      .background(token.panelItemBackground)
    } else if let message = viewModel.memberLoadErrorMessage {
      Button {
        viewModel.load()
      } label: {
        HStack(spacing: 8) {
          Image(systemName: "arrow.clockwise")
          Text(message)
            .lineLimit(2)
        }
        .font(.system(size: 14))
        .foregroundColor(token.accentColor)
        .frame(maxWidth: .infinity, minHeight: 44)
      }
      .buttonStyle(.plain)
      .background(token.panelItemBackground)
    }
  }

  private func memberButton(title: String,
                            avatarURL: String?,
                            avatarName: String?,
                            avatarImageName: String? = nil,
                            hashID: String,
                            action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 12) {
        if let avatarImageName {
          NECommonIconView(
            imageName: avatarImageName,
            bundle: NEChatUIKitSwiftUIBundle.bundle,
            renderingMode: .original,
            size: CGSize(width: avatarSize, height: avatarSize),
            accessibilityLabel: title
          )
        } else {
          NECommonAvatarView(
            imageURL: NECommonAvatarDisplayResolver.url(from: avatarURL),
            initials: NECommonAvatarDisplayResolver.initials(
              displayName: avatarName,
              fallbackID: hashID
            ),
            size: avatarSize,
            cornerRadius: token.styleMode == .fun ? 8 : avatarSize / 2,
            hashID: hashID
          )
          .neCommonTheme(commonToken)
        }

        Text(title)
          .font(.system(size: 16))
          .foregroundColor(token.incomingTextColor)
          .lineLimit(1)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 16)
      .frame(height: 56)
      .background(token.panelItemBackground)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  private var avatarSize: CGFloat {
    token.styleMode == .fun ? 40 : 42
  }

  private var commonToken: NECommonThemeToken {
    NEChatCommonPresentation.commonTheme(for: token)
  }
}

struct ChatTeamMentionMemberState: Equatable, Identifiable {
  var id: String { accountId }

  var accountId: String
  var displayName: String
  var avatarURL: String?
  var avatarName: String?
  var teamNick: String?
  var friendAlias: String?
  var userNickname: String?
  var isAI: Bool

  var mentionDisplayName: String {
    if isAI {
      return displayName
    }
    for value in [teamNick, userNickname] {
      if let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
         !value.isEmpty {
        return value
      }
    }
    return accountId
  }
}

@MainActor
final class ChatTeamMentionSelectionViewModel: ObservableObject {
  enum Phase: Equatable {
    case idle
    case loading
    case loaded
    case failed(String)
  }

  @Published private(set) var phase: Phase = .idle
  @Published private(set) var visibleMembers = [ChatTeamMentionMemberState]()
  @Published private(set) var toast: ChatToastState?
  @Published private(set) var isLoadingMembers = false
  @Published private(set) var memberLoadErrorMessage: String?

  private let request: ChatMentionSelectionRequest
  private var allMembers = [ChatTeamMentionMemberState]()
  private var loadGeneration = UUID()

  init(request: ChatMentionSelectionRequest) {
    self.request = request
  }

  var hasLoadedMembers: Bool {
    !allMembers.isEmpty
  }

  var loadedMemberAccountIds: [String] {
    allMembers.map(\.accountId)
  }

  func loadIfNeeded() {
    guard phase == .idle else {
      return
    }
    load()
  }

  func load() {
    guard request.source == .teamMembers,
          V2NIMConversationIdUtil.conversationType(request.context.conversationId) == .CONVERSATION_TYPE_TEAM,
          let teamId = resolvedTeamId else {
      phase = .failed(
        NEChatUIKitSwiftUIBundle.localized(
          "operation_unavailable",
          value: "Operation unavailable"
        )
      )
      return
    }

    let generation = UUID()
    loadGeneration = generation
    isLoadingMembers = true
    memberLoadErrorMessage = nil
    phase = allMembers.isEmpty ? .loading : .loaded
    TeamRepo.shared.loadSwiftUIMemberList(
      teamId: teamId,
      teamType: .normal,
      scope: .all,
      fetchUserInfo: true,
      preserveSourceOrder: true,
      progress: { [weak self] update in
        Task { @MainActor in
          guard let self,
                self.loadGeneration == generation,
                update.teamId == teamId else {
            return
          }
          if update.phase == .failed {
            if let error = update.error {
              self.handleLoadFailure(error)
            }
            return
          }
          let teamMembers = update.members.filter { !$0.isCurrentUser }
          self.allMembers = self.makeMembers(teamMembers)
          self.visibleMembers = self.allMembers
          self.isLoadingMembers = update.phase == .loading
          self.memberLoadErrorMessage = nil
          self.phase = self.allMembers.isEmpty && self.isLoadingMembers ? .loading : .loaded
        }
      }
    ) { [weak self] snapshot, error in
      Task { @MainActor in
        guard let self, self.loadGeneration == generation else {
          return
        }
        if let error {
          self.handleLoadFailure(error)
          return
        }

        let teamMembers = snapshot?.members.filter { !$0.isCurrentUser } ?? []
        self.allMembers = self.makeMembers(teamMembers)
        self.visibleMembers = self.allMembers
        self.isLoadingMembers = false
        self.memberLoadErrorMessage = nil
        self.phase = .loaded
      }
    }
  }

  func consumeToast(_ toast: ChatToastState) {
    if self.toast?.id == toast.id {
      self.toast = nil
    }
  }

  private func makeAIMembers() -> [ChatTeamMentionMemberState] {
    guard IMKitConfigCenter.shared.enableAIUser else {
      return []
    }
    return NEAIUserManager.shared.getAIChatUserList().compactMap { aiUser in
      guard let accountId = nonEmpty(aiUser.accountId) else {
        return nil
      }
      let displayName = nonEmpty(aiUser.name) ?? accountId
      return ChatTeamMentionMemberState(
        accountId: accountId,
        displayName: displayName,
        avatarURL: aiUser.avatar,
        avatarName: displayName,
        teamNick: nil,
        friendAlias: nil,
        userNickname: aiUser.name,
        isAI: true
      )
    }
  }

  private func makeMembers(_ teamMembers: [NETeamSwiftUIMemberState]) -> [ChatTeamMentionMemberState] {
    let teamMemberByAccountId = Dictionary(
      teamMembers.map { ($0.accountId, $0) },
      uniquingKeysWith: { first, _ in first }
    )
    let aiMembers = makeAIMembers().map { aiMember -> ChatTeamMentionMemberState in
      guard let teamMember = teamMemberByAccountId[aiMember.accountId] else {
        return aiMember
      }
      var member = aiMember
      member.teamNick = teamMember.teamNick
      member.friendAlias = teamMember.friendAlias
      member.userNickname = nonEmpty(aiMember.userNickname) ?? teamMember.userNickname
      member.avatarURL = nonEmpty(aiMember.avatarURL) ?? teamMember.avatarURL
      member.avatarName = nonEmpty(aiMember.avatarName) ?? teamMember.avatarName
      return member
    }
    let aiAccountIds = Set(aiMembers.map(\.accountId))
    let nonAIMembers = teamMembers
      .filter { !aiAccountIds.contains($0.accountId) }
      .map(makeMember)
    return aiMembers + nonAIMembers
  }

  private func makeMember(_ member: NETeamSwiftUIMemberState) -> ChatTeamMentionMemberState {
    ChatTeamMentionMemberState(
      accountId: member.accountId,
      displayName: member.displayName,
      avatarURL: member.avatarURL,
      avatarName: member.avatarName ?? member.accountId,
      teamNick: member.teamNick,
      friendAlias: member.friendAlias,
      userNickname: member.userNickname,
      isAI: false
    )
  }

  private func fail(_ error: NSError) {
    let message = nonEmpty(error.localizedDescription) ?? NEChatUIKitSwiftUIBundle.localized(
      "network_error",
      value: "Network error"
    )
    phase = .failed(message)
    toast = ChatToastState(message: message, style: .error)
  }

  private func handleLoadFailure(_ error: NSError) {
    let message = nonEmpty(error.localizedDescription) ?? NEChatUIKitSwiftUIBundle.localized(
      "network_error",
      value: "Network error"
    )
    isLoadingMembers = false
    memberLoadErrorMessage = message
    if allMembers.isEmpty {
      fail(error)
    } else {
      phase = .loaded
      toast = ChatToastState(message: message, style: .error)
    }
  }

  private var resolvedTeamId: String? {
    nonEmpty(request.context.sessionId) ??
      nonEmpty(V2NIMConversationIdUtil.conversationTargetId(request.context.conversationId))
  }

  private func nonEmpty(_ value: String?) -> String? {
    guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
          !value.isEmpty else {
      return nil
    }
    return value
  }
}

struct NEChatVisibleMemberFrame: Equatable {
  let accountId: String
  let frame: CGRect
}

struct NEChatVisibleMemberFramePreferenceKey: PreferenceKey {
  static var defaultValue = [NEChatVisibleMemberFrame]()

  static func reduce(value: inout [NEChatVisibleMemberFrame],
                     nextValue: () -> [NEChatVisibleMemberFrame]) {
    value.append(contentsOf: nextValue())
  }
}

extension View {
  func neChatVisibleMemberFrame(accountId: String,
                                coordinateSpace: String) -> some View {
    background {
      GeometryReader { geometry in
        Color.clear.preference(
          key: NEChatVisibleMemberFramePreferenceKey.self,
          value: [NEChatVisibleMemberFrame(
            accountId: accountId,
            frame: geometry.frame(in: .named(coordinateSpace))
          )]
        )
      }
    }
  }
}
