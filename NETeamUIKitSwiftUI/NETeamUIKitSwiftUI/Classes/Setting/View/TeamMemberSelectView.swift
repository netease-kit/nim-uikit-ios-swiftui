// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import NEChatKit
import NEBaseUIKitSwiftUI
import SwiftUI

public struct TeamMemberSelectView: View {
  @Environment(\.dismiss) private var dismiss
  @StateObject private var viewModel: TeamMemberSelectViewModel
  @State private var topVisibleMemberID: String?
  @State private var memberOrderSnapshot = [String]()
  @State private var searchStartVisibleMemberID: String?
  @State private var appliedSearchKeyword = ""
  @State private var isApplyingSearchChange = false
  private let token: NETeamThemeToken
  private let style: NETeamSwiftUIStyleMode
  private let teamType: NETeamSwiftUITeamType
  private let config: NETeamSwiftUIConfig
  private let onSubmit: () -> Void

  public init(teamId: String,
              style: NETeamSwiftUIStyleMode = .normal,
              teamType: NETeamSwiftUITeamType = .normal,
              token: NETeamThemeToken? = nil,
              config: NETeamSwiftUIConfig? = nil,
              onSubmit: @escaping () -> Void = {}) {
    let resolvedConfig = config ?? NETeamSwiftUIConfigCenter.shared.current()
    _viewModel = StateObject(wrappedValue: TeamMemberSelectViewModel(teamId: teamId, teamType: teamType))
    self.token = token ?? Self.resolvedToken(style: style, config: resolvedConfig, hasExplicitConfig: config != nil)
    self.style = style
    self.teamType = teamType
    self.config = resolvedConfig
    self.onSubmit = onSubmit
  }

  public var body: some View {
    ZStack(alignment: .top) {
      token.pageBackground
        .ignoresSafeArea()
      VStack(spacing: 0) {
        NETeamCommonPresentation.navigationBar(
          title: NETeamUIKitSwiftUIBundle.localized(NETeamLocalizableKey.teamMemberSelect, value: "Select Member"),
          token: token,
          backAction: {
            dismiss()
          },
          trailingWidth: 90,
          showsSeparator: false,
          adaptiveActions: [
            NEAdaptiveNavigationAction(
              label: NECommonNavigationAction(id: "confirm", title: confirmTitle),
              isEnabled: !viewModel.state.isSubmitting
                && !viewModel.state.isLoadingMembers
                && viewModel.state.memberLoadErrorMessage == nil,
              perform: { viewModel.submit() }
            )
          ]
        ) {
          Button {
            guard !viewModel.state.isSubmitting,
                  !viewModel.state.isLoadingMembers,
                  viewModel.state.memberLoadErrorMessage == nil else {
              return
            }
            viewModel.submit()
          } label: {
            Text(confirmTitle)
              .font(.system(size: 16))
              .foregroundColor(token.accent)
              .lineLimit(1)
              .minimumScaleFactor(0.8)
              .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
          }
          .buttonStyle(.plain)
          .disabled(
            viewModel.state.isSubmitting
              || viewModel.state.isLoadingMembers
              || viewModel.state.memberLoadErrorMessage != nil
          )
          .opacity(
            viewModel.state.isSubmitting
              || viewModel.state.isLoadingMembers
              || viewModel.state.memberLoadErrorMessage != nil ? 0.45 : 1
          )
          .accessibilityIdentifier("confirm")
        }

        content
      }
    }
    .navigationBarBackButtonHidden(true)
    .toolbar(.hidden, for: .navigationBar)
    .onAppear {
      viewModel.refreshIfNeeded()
    }
    .onChange(of: viewModel.state.didSubmit) { didSubmit in
      guard didSubmit else {
        return
      }
      onSubmit()
      dismiss()
    }
    .neCommonBlockingLoadingOverlay(
      NETeamCommonPresentation.blockingLoading(
        id: "teamMemberSelectSubmitting",
        isPresented: viewModel.state.isSubmitting
      )
    )
    .neCommonToastOverlay(
      NETeamCommonPresentation.toast(viewModel.state.toast),
      placement: .top,
      topPadding: 10,
      onDismiss: { _ in viewModel.consumeToast() }
    )
  }

  @ViewBuilder
  private var content: some View {
    switch viewModel.state.phase {
    case .idle, .loading:
      NETeamCommonPresentation.loadingView()
    case .failed(let message):
      NETeamCommonPresentation.errorView(message) {
        viewModel.load()
      }
    case .loaded:
      VStack(spacing: 10) {
        searchField
        ZStack(alignment: .top) {
          memberList
          if viewModel.state.visibleMembers.isEmpty,
             !viewModel.state.isLoadingMembers,
             viewModel.state.memberLoadErrorMessage == nil {
            emptyView
              .allowsHitTesting(false)
          }
        }
      }
      .padding(.top, 10)
    }
  }

  private var memberList: some View {
    ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(spacing: 0) {
          ForEach(viewModel.state.visibleMembers) { member in
            Button {
              viewModel.toggle(member)
            } label: {
              TeamMemberRowView(
                member: member,
                token: token,
                showsOwnerBadge: false,
                style: style,
                teamType: teamType,
                displayScope: .selection,
                config: config,
                searchKeyword: viewModel.state.searchText
              ) {
                NETeamCommonPresentation.selectionIndicator(
                  isSelected: viewModel.state.selectedAccountIds.contains(member.accountId),
                  token: token
                )
              }
            }
            .buttonStyle(.plain)
            .neTeamVisibleMemberFrame(
              accountId: member.accountId,
              coordinateSpace: Self.memberScrollSpace
            )
            if member.id != viewModel.state.visibleMembers.last?.id {
              NETeamCommonPresentation.separator(token: token, leadingInset: 68)
            }
          }
          memberLoadStatusView
        }
        .padding(.bottom, 12)
      }
      .coordinateSpace(name: Self.memberScrollSpace)
      .onPreferenceChange(NETeamVisibleMemberFramePreferenceKey.self) { frames in
        updateTopVisibleMember(with: frames)
      }
      .onChange(of: viewModel.state.visibleMembers.map(\.accountId)) { accountIds in
        if !isApplyingSearchChange {
          restoreMemberAnchorIfNeeded(
            previousAccountIds: memberOrderSnapshot,
            currentAccountIds: accountIds,
            visibleAccountIds: Set(viewModel.state.visibleMembers.map(\.accountId)),
            proxy: proxy
          )
        }
        memberOrderSnapshot = accountIds
      }
      .onChange(of: viewModel.state.searchText) { searchText in
        let normalizedKeyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalizedKeyword != appliedSearchKeyword else { return }
        let wasSearching = !appliedSearchKeyword.isEmpty
        let isSearching = !normalizedKeyword.isEmpty
        isApplyingSearchChange = true
        if !wasSearching, isSearching {
          searchStartVisibleMemberID = topVisibleMemberID ?? viewModel.state.members.first?.accountId
        }
        let targetID: String?
        if wasSearching, !isSearching {
          targetID = searchStartVisibleMemberID
          searchStartVisibleMemberID = nil
        } else {
          targetID = viewModel.state.visibleMembers.first?.accountId
        }
        appliedSearchKeyword = normalizedKeyword
        DispatchQueue.main.async {
          if let targetID {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
              proxy.scrollTo(targetID, anchor: .top)
            }
          }
          isApplyingSearchChange = false
        }
      }
      .onAppear {
        if memberOrderSnapshot.isEmpty {
          memberOrderSnapshot = viewModel.state.visibleMembers.map(\.accountId)
        }
        appliedSearchKeyword = viewModel.state.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
      }
      .transaction { transaction in
        transaction.animation = nil
      }
      .scrollDismissesKeyboard(.immediately)
    }
  }

  @ViewBuilder
  private var memberLoadStatusView: some View {
    if viewModel.state.isLoadingMembers {
      ProgressView()
        .tint(token.accent)
        .frame(maxWidth: .infinity, minHeight: 44)
    } else if let message = viewModel.state.memberLoadErrorMessage {
      Button {
        viewModel.load()
      } label: {
        HStack(spacing: 8) {
          Image(systemName: "arrow.clockwise")
          Text(message)
            .lineLimit(2)
        }
        .font(.system(size: 14))
        .foregroundStyle(token.accent)
        .frame(maxWidth: .infinity, minHeight: 44)
      }
      .buttonStyle(.plain)
    }
  }

  private func updateTopVisibleMember(with frames: [NETeamVisibleMemberFrame]) {
    topVisibleMemberID = frames
      .filter { $0.frame.maxY > 0 }
      .min { $0.frame.minY < $1.frame.minY }?
      .accountId
  }

  private func restoreMemberAnchorIfNeeded(previousAccountIds: [String],
                                           currentAccountIds: [String],
                                           visibleAccountIds: Set<String>,
                                           proxy: ScrollViewProxy) {
    guard let anchor = topVisibleMemberID,
          visibleAccountIds.contains(anchor),
          let previousIndex = previousAccountIds.firstIndex(of: anchor),
          let currentIndex = currentAccountIds.firstIndex(of: anchor) else {
      return
    }
    guard previousIndex != currentIndex else {
      return
    }
    DispatchQueue.main.async {
      guard !isApplyingSearchChange else { return }
      var transaction = Transaction()
      transaction.disablesAnimations = true
      withTransaction(transaction) {
        proxy.scrollTo(anchor, anchor: .top)
      }
    }
  }

  private var searchField: some View {
    NETeamCommonPresentation.searchField(
      text: Binding(
        get: { viewModel.state.searchText },
        set: { viewModel.updateSearchText($0) }
      ),
      placeholder: NETeamUIKitSwiftUIBundle.localized(NETeamLocalizableKey.searchMember, value: "Search Member"),
      token: token
    )
    .padding(.horizontal, 16)
  }

  private var emptyView: some View {
    NETeamCommonPresentation.inlineEmptyView(
      title: viewModel.state.isSearching
        ? NETeamUIKitSwiftUIBundle.localized(NETeamLocalizableKey.noResult, value: "No results")
        : NETeamUIKitSwiftUIBundle.localized(NETeamLocalizableKey.memberSelectNoMember, value: "No member"),
      imageKind: .user,
      token: token
    )
  }

  private var confirmTitle: String {
    let count = viewModel.state.selectedAccountIds.count
    // 单选场景人数恒为 1，不展示计数；多选保持「确定(n)」。
    guard viewModel.state.selectionLimit > 1, count > 0 else {
      return NETeamUIKitSwiftUIBundle.localized("sure", value: "OK")
    }
    return "\(NETeamUIKitSwiftUIBundle.localized("sure", value: "OK"))(\(count))"
  }

  private static func resolvedToken(style: NETeamSwiftUIStyleMode,
                                    config: NETeamSwiftUIConfig,
                                    hasExplicitConfig: Bool) -> NETeamThemeToken {
    if hasExplicitConfig || config.styleMode != .normal || config.styleMode == style {
      return config.themeToken
    }
    return style == .fun ? FunTeamThemeToken.default : NormalTeamThemeToken.default
  }

  private static let memberScrollSpace = "teamMemberSelect"
}
