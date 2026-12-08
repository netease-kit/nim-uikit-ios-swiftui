// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import NEChatKit
import NEBaseUIKitSwiftUI
import SwiftUI

public struct TeamMemberListView: View {
  @Environment(\.dismiss) private var dismiss
  @StateObject private var viewModel: TeamMemberListViewModel
  @State private var pushedRoute: NETeamSwiftUIRoute?
  @State private var pushedMemberProfile: TeamMemberProfileRequest?
  @State private var topVisibleMemberID: String?
  @State private var memberOrderSnapshot = [String]()
  @State private var searchStartVisibleMemberID: String?
  @State private var appliedSearchKeyword = ""
  @State private var isApplyingSearchChange = false
  private let token: NETeamThemeToken
  private let scope: NETeamSwiftUIMemberListScope
  private let style: NETeamSwiftUIStyleMode
  private let teamType: NETeamSwiftUITeamType
  private let config: NETeamSwiftUIConfig
  private let onBack: (() -> Void)?

  public init(teamId: String,
              scope: NETeamSwiftUIMemberListScope = .all,
              style: NETeamSwiftUIStyleMode = .normal,
              teamType: NETeamSwiftUITeamType = .normal,
              token: NETeamThemeToken? = nil,
              config: NETeamSwiftUIConfig? = nil,
              onBack: (() -> Void)? = nil) {
    let resolvedConfig = config ?? NETeamSwiftUIConfigCenter.shared.current()
    _viewModel = StateObject(wrappedValue: TeamMemberListViewModel(teamId: teamId, scope: scope, teamType: teamType))
    self.token = token ?? Self.resolvedToken(style: style, config: resolvedConfig, hasExplicitConfig: config != nil)
    self.scope = scope
    self.style = style
    self.teamType = teamType
    self.config = resolvedConfig
    self.onBack = onBack
  }

  public var body: some View {
    ZStack(alignment: .top) {
      memberListToken.pageBackground
        .ignoresSafeArea()
      VStack(spacing: 0) {
        NETeamCommonPresentation.navigationBar(
          title: navigationTitle,
          token: memberListToken,
          backAction: closeCurrentView,
          trailingWidth: 44,
          showsSeparator: false
        ) {
          Color.clear.frame(width: 44, height: 32)
        }

        content
      }
    }
    .navigationBarBackButtonHidden(true)
    .toolbar(.hidden, for: .navigationBar)
    .onAppear {
      viewModel.refreshIfNeeded()
    }
    .navigationDestination(isPresented: pushedRouteIsPresentedBinding) {
      pushedRouteDestination.neAdaptiveChildNavigationPage()
    }
    .navigationDestination(isPresented: pushedMemberProfileIsPresentedBinding) {
      pushedMemberProfileDestination.neAdaptiveChildNavigationPage()
    }
    .onChange(of: viewModel.state.route?.id) { _ in
      syncRoutePresentation()
    }
    .neCommonConfirmationDialog(
      removeManagerDialogState,
      onAction: handleRemoveManagerDialogAction,
      onDismiss: {
        viewModel.dismissRemoveManager()
      }
    )
    .neCommonConfirmationDialog(
      removeMemberDialogState,
      onAction: handleRemoveMemberDialogAction,
      onDismiss: {
        viewModel.dismissRemoveMember()
      }
    )
    .neCommonBlockingLoadingOverlay(
      NETeamCommonPresentation.blockingLoading(
        id: "teamMemberInviteLoading",
        isPresented: viewModel.state.isInviting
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
      let members = viewModel.state.visibleMembers
      loadedContent(members: members)
    }
  }

  private func loadedContent(members: [NETeamSwiftUIMemberState]) -> some View {
    VStack(spacing: 10) {
      // Swift 的管理员列表（NEBaseTeamManagerListController）只有添加行 + 管理员行，
      // 没有搜索框；成员列表才带搜索。
      if scope != .managers {
        searchField
      }
      ZStack(alignment: .top) {
        memberList(members: members)
        if members.isEmpty,
           !viewModel.state.isLoadingMembers,
           viewModel.state.memberLoadErrorMessage == nil {
          emptyView
            .padding(.top, scope == .managers ? 80 : 0)
            .allowsHitTesting(false)
        }
      }
    }
    .padding(.top, scope == .managers ? 0 : 8)
  }

  private func memberList(members: [NETeamSwiftUIMemberState]) -> some View {
    let lastMemberID = members.last?.id
    return ScrollViewReader { proxy in
      List {
        if showsManagerAddRow {
          managerAddListRow
        }
        ForEach(members) { member in
          memberListRow(member, isLast: member.id == lastMemberID)
            .neTeamVisibleMemberFrame(
              accountId: member.accountId,
              coordinateSpace: Self.memberScrollSpace
            )
        }
        memberLoadStatusRow
      }
      .listStyle(.plain)
      .environment(\.defaultMinListRowHeight, 0)
      .scrollDismissesKeyboard(.immediately)
      .scrollContentBackground(.hidden)
      .background(memberListToken.pageBackground)
      .coordinateSpace(name: Self.memberScrollSpace)
      .onPreferenceChange(NETeamVisibleMemberFramePreferenceKey.self) { frames in
        updateTopVisibleMember(with: frames)
      }
      .onChange(of: members.map(\.accountId)) { accountIds in
        if !isApplyingSearchChange {
          restoreMemberAnchorIfNeeded(
            previousAccountIds: memberOrderSnapshot,
            currentAccountIds: accountIds,
            visibleAccountIds: Set(members.map(\.accountId)),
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
          targetID = members.first?.accountId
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
          memberOrderSnapshot = members.map(\.accountId)
        }
        appliedSearchKeyword = viewModel.state.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
      }
      .transaction { transaction in
        transaction.animation = nil
      }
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

  @ViewBuilder
  private var memberLoadStatusRow: some View {
    if viewModel.state.isLoadingMembers {
      HStack {
        Spacer()
        ProgressView()
          .tint(memberListToken.accent)
        Spacer()
      }
      .frame(minHeight: 44)
      .listRowSeparator(.hidden)
      .listRowBackground(memberListToken.rowBackground)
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
        .foregroundStyle(memberListToken.accent)
        .frame(maxWidth: .infinity, minHeight: 44)
      }
      .buttonStyle(.plain)
      .listRowSeparator(.hidden)
      .listRowBackground(memberListToken.rowBackground)
    }
  }

  private var showsManagerAddRow: Bool {
    scope == .managers && viewModel.state.canManageManagers
  }

  private var managerAddListRow: some View {
    Button {
      viewModel.openManagerSelection()
      syncRoutePresentation()
    } label: {
      HStack(spacing: 8) {
        Text(NETeamUIKitSwiftUIBundle.localized(NETeamLocalizableKey.addManager, value: "Promote Member"))
          .font(.system(size: 16))
          .foregroundStyle(memberListToken.primaryText)
          .lineLimit(1)
          .truncationMode(.tail)
        Spacer(minLength: 8)
        NETeamCommonPresentation.chevron(token: memberListToken, isEnabled: true)
      }
      .padding(.leading, managerAddHorizontalInset)
      .padding(.trailing, managerAddHorizontalInset)
      .frame(maxWidth: .infinity, minHeight: managerAddRowHeight, alignment: .center)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
    .listRowSeparator(.hidden)
    .listRowBackground(memberListToken.rowBackground)
    .accessibilityIdentifier(managerAddRowAccessibilityID(id: "addManager"))
  }

  private func managerAddRowAccessibilityID(id: String) -> String {
    id
  }

  private func memberListRow(_ member: NETeamSwiftUIMemberState,
                             isLast: Bool) -> some View {
    VStack(spacing: 0) {
      TeamMemberRowView(
        member: member,
        token: memberListToken,
        showsOwnerBadge: !viewModel.state.kind.isDiscuss,
        style: style,
        teamType: teamType,
        displayScope: NETeamMemberDisplayScope(listScope: scope),
        config: config,
        searchKeyword: viewModel.state.searchText,
        onTap: {
          openMemberProfile(member)
        }
      ) {
        managerTrailingAction(for: member)
      }

      if !isLast {
        memberListSeparator
      }
    }
    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
    .listRowSeparator(.hidden)
    .listRowBackground(memberListToken.rowBackground)
  }

  @ViewBuilder
  private var memberListSeparator: some View {
    if style == .fun {
      NETeamCommonPresentation.separator(token: memberListToken, leadingInset: 20)
    }
  }

  @ViewBuilder
  private var pushedRouteDestination: some View {
    if let route = pushedRoute {
      TeamRouteDestinationView(
        route: route,
        token: token,
        style: style,
        config: config,
        onBack: closePushedRoute
      ) { completedRoute in
        if case .memberSelect = completedRoute {
          viewModel.managerSelectionDidComplete()
        } else {
          viewModel.dismissRoute(reload: true)
        }
      }
    } else {
      EmptyView()
    }
  }

  private var pushedRouteIsPresentedBinding: Binding<Bool> {
    Binding(
      get: { pushedRoute != nil },
      set: { isPresented in
        if !isPresented {
          closePushedRoute()
        }
      }
    )
  }

  @ViewBuilder
  private var pushedMemberProfileDestination: some View {
    if let request = pushedMemberProfile,
       let view = config.memberProfilePushViewProvider?(request, style) {
      view
        .environment(\.neCommonLocalBackAction, {
          pushedMemberProfile = nil
        })
    } else {
      EmptyView()
    }
  }

  private var pushedMemberProfileIsPresentedBinding: Binding<Bool> {
    Binding(
      get: { pushedMemberProfile != nil },
      set: { isPresented in
        if !isPresented {
          pushedMemberProfile = nil
        }
      }
    )
  }

  private func syncRoutePresentation() {
    guard let route = viewModel.state.route else {
      pushedRoute = nil
      return
    }
    pushedRoute = route
  }

  private func closePushedRoute() {
    guard pushedRoute != nil || viewModel.state.route != nil else {
      return
    }
    pushedRoute = nil
    viewModel.dismissRoute()
  }

  private func closeCurrentView() {
    if let onBack {
      onBack()
    } else {
      dismiss()
    }
  }

  private func openMemberProfile(_ member: NETeamSwiftUIMemberState) {
    let request = TeamMemberProfileRequest(
      teamId: viewModel.teamId,
      accountId: member.accountId,
      isCurrentUser: member.isCurrentUser,
      source: scope == .managers ? .managerList : .memberList,
      teamType: teamType
    )
    if config.memberProfilePushViewProvider != nil {
      pushedMemberProfile = request
    } else {
      viewModel.openMemberProfile(member)
    }
  }

  private var navigationTitle: String {
    switch scope {
    case .managers:
      return NETeamUIKitSwiftUIBundle.localized(NETeamLocalizableKey.groupManager, value: "Group Manager")
    case .all:
      return viewModel.state.kind.isDiscuss
        ? NETeamUIKitSwiftUIBundle.localized(NETeamLocalizableKey.discussMember, value: "Temp Group Member")
        : NETeamUIKitSwiftUIBundle.localized(NETeamLocalizableKey.members, value: "Members")
    @unknown default:
      return NETeamUIKitSwiftUIBundle.localized(NETeamLocalizableKey.members, value: "Members")
    }
  }

  @ViewBuilder
  private func managerTrailingAction(for member: NETeamSwiftUIMemberState) -> some View {
    if scope == .managers, viewModel.state.canManageManagers {
      Button(role: .destructive) {
        viewModel.requestRemoveManager(member)
      } label: {
        removeActionLabel
      }
      .buttonStyle(.plain)
    } else if scope == .all, viewModel.state.canRemove(member) {
      Button(role: .destructive) {
        viewModel.requestRemoveMember(member)
      } label: {
        removeActionLabel
      }
      .buttonStyle(.plain)
    }
  }

  private var removeActionLabel: some View {
    Text(NETeamUIKitSwiftUIBundle.localized(NETeamLocalizableKey.teamMemberRemove, value: "Remove"))
      .font(.system(size: style == .fun ? 14 : 12))
      .foregroundStyle(style == .fun ? Color(hex: 0x505D75) : memberListToken.destructive)
      .lineLimit(1)
      .frame(width: removeActionWidth, height: 22)
      .background(
        Group {
          if style == .normal {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
              .stroke(memberListToken.destructive, lineWidth: 1)
          }
        }
      )
  }

  private var searchField: some View {
    NETeamCommonPresentation.searchField(
      text: Binding(
        get: { viewModel.state.searchText },
        set: { viewModel.updateSearchText($0) }
      ),
      placeholder: NETeamUIKitSwiftUIBundle.localized(NETeamLocalizableKey.search, value: "Search"),
      token: memberListToken,
      height: 32
    )
    .padding(.horizontal, 20)
  }

  private var emptyView: some View {
    NETeamCommonPresentation.inlineEmptyView(
      title: viewModel.state.isSearching
        ? NETeamUIKitSwiftUIBundle.localized(NETeamLocalizableKey.noResult, value: "No results")
        : emptyMessage,
      imageKind: .user,
      token: memberListToken
    )
  }

  private var memberListToken: NETeamThemeToken {
    var adjustedToken = token
    if style == .normal {
      adjustedToken.pageBackground = .white
    }
    if style == .fun {
      adjustedToken.searchBackground = .white
      adjustedToken.separator = Color(hex: 0xE4E9F2)
    }
    return adjustedToken
  }

  private var removeActionWidth: CGFloat {
    if style == .fun {
      return isEnglish ? 60 : 40
    }
    return isEnglish ? 60 : 40
  }

  private var managerAddHorizontalInset: CGFloat {
    style == .fun ? 16 : 36
  }

  /// Swift 两种皮肤的管理员添加行都是 46（FunTeamManagerListController:50-57）。
  private var managerAddRowHeight: CGFloat { 46 }

  private var isEnglish: Bool {
    let languageCode = Locale.current.languageCode?.lowercased() ?? ""
    return languageCode.hasPrefix("en")
  }

  private var emptyMessage: String {
    scope == .managers
      ? NETeamUIKitSwiftUIBundle.localized(NETeamLocalizableKey.noManagerMember, value: "No managers")
      : NETeamUIKitSwiftUIBundle.localized(NETeamLocalizableKey.noResult, value: "No results")
  }

  private var removeManagerDialogState: NECommonDialogState? {
    guard viewModel.state.pendingRemoveManager != nil else {
      return nil
    }
    return removeDialogState(
      id: "teamRemoveManager",
      message: NETeamUIKitSwiftUIBundle.localized(NETeamLocalizableKey.removeManagerTip, value: "Less permission after demotion.")
    )
  }

  private var removeMemberDialogState: NECommonDialogState? {
    guard viewModel.state.pendingRemoveMember != nil else {
      return nil
    }
    return removeDialogState(
      id: "teamRemoveMember",
      message: NETeamUIKitSwiftUIBundle.localized(NETeamLocalizableKey.removeMemberTip, value: "This member will leave group after remove")
    )
  }

  private func removeDialogState(id: String, message: String) -> NECommonDialogState {
    NECommonDialogState(
      id: id,
      title: NETeamUIKitSwiftUIBundle.localized(NETeamLocalizableKey.removeManagerTitle, value: "Remove or not?"),
      message: message,
      presentationStyle: .alert,
      actions: [
        NECommonDialogAction(
          id: "cancel",
          title: NETeamUIKitSwiftUIBundle.localized("cancel", value: "Cancel"),
          role: .cancel
        ),
        NECommonDialogAction(
          id: "confirm",
          title: NETeamUIKitSwiftUIBundle.localized("sure", value: "OK"),
          role: .normal
        ),
      ]
    )
  }

  private func handleRemoveManagerDialogAction(_ action: NECommonDialogAction) {
    switch action.id {
    case "confirm":
      viewModel.confirmRemoveManager()
    default:
      viewModel.dismissRemoveManager()
    }
  }

  private func handleRemoveMemberDialogAction(_ action: NECommonDialogAction) {
    switch action.id {
    case "confirm":
      viewModel.confirmRemoveMember()
    default:
      viewModel.dismissRemoveMember()
    }
  }

  private static func resolvedToken(style: NETeamSwiftUIStyleMode,
                                    config: NETeamSwiftUIConfig,
                                    hasExplicitConfig: Bool) -> NETeamThemeToken {
    if hasExplicitConfig || config.styleMode != .normal || config.styleMode == style {
      return config.themeToken
    }
    return style == .fun ? FunTeamThemeToken.default : NormalTeamThemeToken.default
  }

  private static let memberScrollSpace = "teamMemberList"
}
