// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import NEBaseUIKitSwiftUI
import NEChatUIKitSwiftUI
import NIMSDK
import SwiftUI

public struct AIUserListView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.neCommonLocalBackAction) private var localBackAction
  @Environment(\.neAdaptiveNavigationContext) private var navigationContext
  @Environment(\.neAdaptivePageSourceActions) private var sourceActions
  @StateObject private var viewModel: AIUserListViewModel
  @State private var route: ContactRouteRequest?
  @State private var selectedAIUser: V2NIMAIUser?
  @State private var lifecycleID = UUID()
  private let token: ContactThemeToken
  private let onOpenChat: ((String, String) -> Void)?

  public init(viewModel: AIUserListViewModel,
              token: ContactThemeToken,
              onOpenChat: ((String, String) -> Void)? = nil) {
    _viewModel = StateObject(wrappedValue: viewModel)
    self.token = token
    self.onOpenChat = onOpenChat
  }

  public var body: some View {
    VStack(spacing: 0) {
      ContactSubpageHeaderView(
        title: NEContactUIKitSwiftUIBundle.localized("my_ai_user", value: "My AI User"),
        token: token,
        onBack: { if let localBackAction { localBackAction() } else { dismiss() } }
      )
      content
    }
    .background(token.pageBackground)
    .navigationBarBackButtonHidden(true)
    .toolbar(.hidden, for: .navigationBar)
    .neAdaptivePageLifecycle(onAppear: { viewModel.onAppear() }, onDisappear: {})
    .neAdaptivePageLifecycleScope(sourceActions == nil ? nil : activeNavigationContext.map {
      .init(occurrenceID: lifecycleID, isPresented: $0.isPresented)
    })
    .onChange(of: viewModel.pendingRoute) { pending in
      route = pending
      viewModel.consumePendingRoute()
    }
    .onChange(of: route) { route in
      if route == nil {
        selectedAIUser = nil
      }
    }
    .navigationDestination(isPresented: routeIsPresentedBinding) {
      routeDestination
        .environment(\.neCommonLocalBackAction, nil)
    }
    .neAdaptiveNavigationPage(activeNavigationContext)
  }

  private var activeNavigationContext: NEAdaptiveNavigationContext? {
    var context = navigationContext
    context?.isPresented = navigationContext?.isPresented == true && route == nil
    return context
  }

  private var childNavigationContext: NEAdaptiveNavigationContext? {
    var context = navigationContext
    context?.depth += 1
    // 子页由自己的 mounted 决定可见性；父页被 push 覆盖后 mounted 会变 false。
    context?.isPresented = true
    return context
  }

  private var routeIsPresentedBinding: Binding<Bool> {
    Binding(
      get: { route != nil },
      set: { isPresented in
        if !isPresented {
          route = nil
        }
      }
    )
  }

  @ViewBuilder
  private var routeDestination: some View {
    if let route,
       case .userInfo(let accountId, let isCurrentUser) = route.kind {
      ContactUserInfoView(
        viewModel: ContactUserInfoViewModel(
          accountId: accountId,
          isCurrentUser: isCurrentUser,
          aiUser: selectedAIUser
        ),
        token: token,
        clipboardService: NECommonClipboardServiceCenter.shared.current(),
        onOpenChat: onOpenChat, navigationContext: childNavigationContext,
        onOpenBotSubSessionList: nil
      )
      .toolbar(.hidden, for: .tabBar)
    } else {
      EmptyView()
    }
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
        NECommonEmptyStateView(state: NECommonEmptyState(titleKey: "no_ai_user", fallbackTitle: NEContactUIKitSwiftUIBundle.localized("no_ai_user", value: "No AI User"), imageKind: .user))
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .neCommonTheme(NEContactCommonPresentation.commonTheme(for: token))
      } else {
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(viewModel.rows) { row in
              ContactRowView(entry: row, token: token)
                .onTapGesture {
                  selectedAIUser = row.aiUser
                  if let accountId = row.accountId {
                    route = ContactRouteRequest(kind: .userInfo(accountId: accountId, isCurrentUser: false))
                  } else {
                    viewModel.select(row)
                  }
                }
            }
          }
        }
      }
    }
  }
}
