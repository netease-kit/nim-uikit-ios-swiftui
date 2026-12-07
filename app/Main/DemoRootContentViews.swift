// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import NEBaseUIKitSwiftUI
import NEChatKit
import NEChatUIKitSwiftUI
import NEContactUIKitSwiftUI
import NEConversationUIKitSwiftUI
import NETeamUIKitSwiftUI
import SwiftUI

/// The original list renderer and action host, without a legacy/chat route host.
struct DemoConversationRootContent: View {
    @EnvironmentObject private var environment: AppEnvironment
    let viewModel: ConversationListViewModel
    private let presentationActions: ConversationPresentationActions?

    init(viewModel: ConversationListViewModel) {
        self.viewModel = viewModel
        presentationActions = nil
    }

    init(viewModel: ConversationListViewModel, presentationActions: ConversationPresentationActions?) {
        self.viewModel = viewModel
        self.presentationActions = presentationActions
    }

    var body: some View {
        if presentationActions?.ownedActionOverride != nil {
            list
        } else {
            ConversationActionRouteHostView { list }
        }
    }

    private var list: some View {
        ConversationListView(viewModel: viewModel, token: environment.themeMode == .fun ? .fun : .normal)
            .conversationPresentationActions(presentationActions)
    }
}

/// A single implementation shared by legacy body construction and lazy owners.
struct DemoContactRootContent: View {
    let viewModel: ContactListViewModel
    let style: ContactStyleMode

    var body: some View {
        switch style {
        case .normal: NormalContactListView(viewModel: viewModel)
        case .fun: FunContactListView(viewModel: viewModel)
        }
    }
}

/// The legacy outer onAppear stays at its original call site. Adaptive content
/// calls this same body from its own presentation lifecycle, never both trees.
@MainActor
func installDemoTeamChatRouteHandlers() {
    NETeamUIKitSwiftUIClient.shared.onOpenPinMessages = { conversationId in
        NEChatUIKitSwiftUIClient.shared.router.enqueue(.pinMessages(conversationId: conversationId))
    }
    NETeamUIKitSwiftUIClient.shared.onOpenHistorySearch = { conversationId in
        NEChatUIKitSwiftUIClient.shared.router.enqueue(.historySearch(conversationId: conversationId))
    }
}

/// Construct this view only inside an activated slot's delayed builder.
struct AdaptiveConversationRootContent: View {
    @StateObject private var viewModel: ConversationListViewModel
    private let presentationActions: ConversationPresentationActions?

    @MainActor
    init() {
        self.init(presentationActions: nil)
    }

    @MainActor
    init(presentationActions: ConversationPresentationActions?) {
        self.presentationActions = presentationActions
        let mode: ConversationMode = IMKitClient.instance.isV2CloudConversationEnabled ? .cloud : .local
        _viewModel = StateObject(wrappedValue: ConversationListViewModel(mode: mode))
    }

    var body: some View {
        DemoConversationRootContent(viewModel: viewModel, presentationActions: presentationActions)
            .neAdaptivePageLifecycle(onAppear: installDemoTeamChatRouteHandlers,
                                    onDisappear: {})
    }
}

struct AdaptiveContactRootContent: View {
    @StateObject private var viewModel: ContactListViewModel
    private let style: ContactStyleMode

    @MainActor
    init(style: ContactStyleMode) {
        self.style = style
        var config = ContactSwiftUIConfigCenter.shared.config
        config.styleMode = style
        _viewModel = StateObject(wrappedValue: ContactListViewModel(config: config))
    }

    var body: some View {
        DemoContactRootContent(viewModel: viewModel, style: style)
    }
}
