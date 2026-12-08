// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import NEChatUIKitSwiftUI
import SwiftUI

/// One initializer for both legacy construction and an already-bound owner.
/// Navigation identity and service ownership belong to the caller.
@MainActor
enum DemoChatLeaf {
    static func make(viewModel: ChatSessionViewModel, token: ChatThemeToken?,
                     browser: ((URL, String) -> AnyView)?,
                     replaceChat: ((NEChatSwiftUIRoute) -> Void)?,
                     botSubSessionRemoved: (() -> Void)?,
                     teamLifecycleExit: ((String) -> Void)?,
                     owner: ChatPresentationOwner?, shellPresented: Bool,
                     isInteractive: Bool, commands: ChatPresentationCommandChannel?) -> some View {
        ChatView(viewModel: viewModel, token: token, browserDestination: browser,
                 onReplaceChatRoute: replaceChat,
                 onBotSubSessionRemoved: botSubSessionRemoved,
                 onTeamLifecycleExit: teamLifecycleExit,
                 presentationOwner: owner, shellPresented: shellPresented,
                 isInteractive: isInteractive, presentationCommands: commands)
            // 拍照/文件/通话来源选择跟 chat 页同列呈现（对齐 Swift showBottomSheetInDetailColumn），
            // 折叠屏分栏时面板宽度=聊天列，不横跨会话列表。
            .modifier(ExampleChatSourceChoicePresenter(service: ExampleChatNativeBoundaryService.shared))
    }
}

enum DemoOwnedChatLeafRejection: Error, Equatable {
    case loginMismatch, ownerLoginMismatch, ownerNotBound, ownerEnded
    case commandOwnerMismatch, contextMismatch
}

@MainActor
struct DemoOwnedChatLeafOptions {
    var browser: ((URL, String) -> AnyView)? = nil
    var replaceChat: ((NEChatSwiftUIRoute) -> Void)? = nil
    var botSubSessionRemoved: (() -> Void)? = nil
    var teamLifecycleExit: ((String) -> Void)? = nil
}

/// An accepted reference, never a new VM or a second presentation authority.
/// The host must construct it only for its current login and mount ticket, and
/// remove the entire occurrence stack after the endpoint's end acknowledgement.
@MainActor
struct DemoOwnedChatLeaf: View {
    private let endpoint: DemoChatPresentationEndpoint
    private let options: DemoOwnedChatLeafOptions
    private let shellPresented: Bool
    private let isInteractive: Bool

    init(endpoint: DemoChatPresentationEndpoint, acceptedLogin: DemoLoginScope,
         shellPresented: Bool, isInteractive: Bool,
         options: DemoOwnedChatLeafOptions) throws {
        guard endpoint.key.login == acceptedLogin else { throw DemoOwnedChatLeafRejection.loginMismatch }
        guard endpoint.owner.loginGeneration == acceptedLogin.generation else {
            throw DemoOwnedChatLeafRejection.ownerLoginMismatch
        }
        guard endpoint.viewModel.presentationOwner == endpoint.owner else {
            throw DemoOwnedChatLeafRejection.ownerNotBound
        }
        guard !endpoint.viewModel.isPresentationEnded else { throw DemoOwnedChatLeafRejection.ownerEnded }
        guard endpoint.commands.owner == endpoint.owner else { throw DemoOwnedChatLeafRejection.commandOwnerMismatch }
        guard DemoChatKey.presentationKey(context: endpoint.viewModel.context,
                                          kind: endpoint.key.kind, login: acceptedLogin) == endpoint.key else {
            throw DemoOwnedChatLeafRejection.contextMismatch
        }
        self.endpoint = endpoint
        self.options = options
        self.shellPresented = shellPresented
        self.isInteractive = isInteractive
    }

    var body: some View {
        DemoChatLeaf.make(viewModel: endpoint.viewModel, token: endpoint.viewModel.config.themeToken,
                          browser: options.browser, replaceChat: options.replaceChat,
                          botSubSessionRemoved: options.botSubSessionRemoved,
                          teamLifecycleExit: options.teamLifecycleExit,
                          owner: endpoint.owner, shellPresented: shellPresented,
                          isInteractive: isInteractive, commands: endpoint.commands)
            .toolbar(.hidden, for: .tabBar)
    }
}
