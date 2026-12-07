// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import NEBaseUIKitSwiftUI
import NEChatUIKitSwiftUI
import NIMSDK
import SwiftUI

public struct ContactTeamListView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.neCommonLocalBackAction) private var localBackAction
  @Environment(\.neAdaptiveNavigationContext) private var navigationContext
  @Environment(\.neAdaptivePageSourceActions) private var sourceActions
  @Environment(\.neChatOwnedPresentationActions) private var ownedActions
  @StateObject private var viewModel: ContactTeamListViewModel
  @State private var sourceHostID = UUID()
  @State private var sourceLifecycleID = UUID()
  private let token: ContactThemeToken
  private let onOpenTeamChat: (String, String) -> Void

  public init(viewModel: ContactTeamListViewModel,
              token: ContactThemeToken,
              onOpenTeamChat: @escaping (String, String) -> Void) {
    _viewModel = StateObject(wrappedValue: viewModel)
    self.token = token
    self.onOpenTeamChat = onOpenTeamChat
  }

  public var body: some View {
    VStack(spacing: 0) {
      ContactSubpageHeaderView(
        title: NEContactUIKitSwiftUIBundle.localized("my_teams", value: "My Groups"),
        token: token,
        onBack: { if let localBackAction { localBackAction() } else { dismiss() } }
      )
      content
    }
    .background(token.pageBackground)
    .navigationBarBackButtonHidden(true)
    .toolbar(.hidden, for: .navigationBar)
    .neAdaptivePageLifecycle(onAppear: {
      viewModel.onAppear()
      sourceHostID = UUID()
      sourceActions?.appear(sourceHostID)
    }, onDisappear: { sourceActions?.hide(sourceHostID) })
    .neAdaptivePageLifecycleScope(sourceActions == nil ? nil : navigationContext.map {
      .init(occurrenceID: sourceLifecycleID, isPresented: $0.isPresented)
    })
  }

  @ViewBuilder
  private var content: some View {
    switch viewModel.phase {
    case .idle, .loading:
      NECommonLoadingView(title: NEChatUIKitSwiftUIBundle.localized("loading", value: "Loading"))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .neCommonTheme(NEContactCommonPresentation.commonTheme(for: token))
    case .failed(let message):
      NECommonErrorStateView(state: NECommonErrorState(textKey: "network_error", fallbackText: message, severity: .warning, retryable: true), retry: { viewModel.load() })
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .neCommonTheme(NEContactCommonPresentation.commonTheme(for: token))
    case .loaded:
      if viewModel.rows.isEmpty {
        NECommonEmptyStateView(state: NECommonEmptyState(titleKey: "team_empty", fallbackTitle: NEContactUIKitSwiftUIBundle.localized("team_empty", value: "No Group"), imageKind: .user))
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .neCommonTheme(NEContactCommonPresentation.commonTheme(for: token))
      } else {
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(viewModel.rows) { row in
              ContactRowView(entry: row, token: token)
                .onTapGesture {
                  guard let teamId = row.accountId else { return }
                  openTeamChat(teamID: teamId, title: row.title)
                }
            }
          }
        }
      }
    }
  }

  private func openTeamChat(teamID: String, title: String) {
    guard let ownedActions else { onOpenTeamChat(teamID, title); return }
    guard let source = sourceActions?.capture(sourceHostID) else { return }
    defer { source.finish() }
    guard source.isCurrent(),
          let conversationID = V2NIMConversationIdUtil.teamConversationId(teamID) else { return }
    _ = ownedActions.open(source, .teamChat(.init(kind: .team,
      conversationId: conversationID, title: title, sessionId: teamID, sessionName: title)))
  }
}
