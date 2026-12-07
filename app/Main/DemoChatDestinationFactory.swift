// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import NEChatKit
import NEChatUIKitSwiftUI
import NEContactUIKitSwiftUI
import NIMSDK
import SwiftUI

/// Builds the existing legacy destinations without owning navigation or services.
@MainActor
struct DemoChatDestinationFactory {
    let dependencies: DemoChatFactoryDependencies
    let actions: DemoChatDestinationActions
    let chatIdentity: (ChatSessionContext) -> String

    @ViewBuilder
    func make(_ route: NEChatSwiftUIRoute) -> some View {
        let config = ChatSwiftUIConfigCenter.shared.current()
        let token = config.themeToken
        Group {
            switch route {
                case let .p2pChat(context):
                    DemoLegacyChatLeaf.make(
                        context: context, config: config,
                        options: DemoLegacyChatLeafOptions(
                            identity: chatIdentity(context),
                            tokenOverride: nil,
                            browser: actions.browser,
                            replaceChat: actions.replaceChat,
                            teamLifecycleExit: nil
                        )
                    )
                case let .teamChat(context):
                    DemoLegacyChatLeaf.make(
                        context: context, config: config,
                        options: DemoLegacyChatLeafOptions(
                            identity: chatIdentity(context),
                            tokenOverride: nil,
                            browser: actions.browser,
                            replaceChat: actions.replaceChat,
                            teamLifecycleExit: actions.teamLifecycleExit
                        )
                    )
                case let .botSubSessionList(context):
                    BotSubSessionListView(
                        viewModel: BotSubSessionListViewModel(
                            context: context,
                            config: config,
                            networkOperationGuard: { DemoNetworkPresentation.allowsNetworkOperation }
                        ),
                        token: token,
                        onRoute: actions.openRoute
                    )
                    .toolbar(.hidden, for: .tabBar)
                case let .botSubSessionChat(context):
                    DemoLegacyChatLeaf.make(
                        context: context, config: config,
                        options: DemoLegacyChatLeafOptions(
                            identity: chatIdentity(context),
                            tokenOverride: token,
                            browser: actions.browser,
                            replaceChat: actions.replaceChat,
                            teamLifecycleExit: nil
                        )
                    )
                case let .pinMessages(conversationId):
                    PinMessagesView(
                        viewModel: PinMessagesViewModel(conversationId: conversationId),
                        token: token,
                        onContentSelect: { row in
                            dependencies.collection.open(row)
                        },
                        onSelectMessage: { selection in
                            actions.selectMessage(selection, conversationId)
                        },
                        onCopy: { row in
                            dependencies.collection.copy(row)
                        },
                        onForward: { row in
                            dependencies.collection.forward(row)
                        },
                        onForwardMessage: { row, sourceMessage in
                            dependencies.collection.forward(row, sourceMessage: sourceMessage)
                        },
                        onOpenURL: { url, displayText, source, row in
                            dependencies.collection.openURL(
                                url,
                                displayText: displayText,
                                source: source,
                                message: row
                            )
                        },
                        onBack: actions.close,
                        canCopy: { row in
                            MineCollectionInteractionViewModel.canCopy(row)
                        },
                        canForward: { row in
                            MineCollectionInteractionViewModel.canForward(row)
                        },
                        playingAudioMessageId: dependencies.collection.playingAudioMessageId,
                        onStopAudioPlayback: dependencies.collection.stopAudioPlayback
                    )
                    .toolbar(.hidden, for: .tabBar)
                case let .historySearch(conversationId):
                    HistorySearchView(
                        viewModel: HistorySearchViewModel(
                            conversationId: conversationId,
                            fileInteractionHandler: config.fileInteractionHandler,
                            mediaPreviewHandler: config.mediaPreviewHandler
                        ),
                        token: token,
                        onSelectMessage: { selection in
                            actions.selectMessage(selection, conversationId)
                        },
                        onForward: { row in
                            dependencies.collection.forward(row)
                        },
                        onForwardMessage: { row, sourceMessage in
                            dependencies.collection.forward(row, sourceMessage: sourceMessage)
                        },
                        onForwardMessageWithToast: { row, sourceMessage, presentToast in
                            dependencies.collection.forward(
                                row,
                                sourceMessage: sourceMessage,
                                resultToastHandler: presentToast
                            )
                        },
                        onOpenURL: { url, displayText, source, row in
                            dependencies.collection.openURL(url, displayText: displayText, source: source, message: row)
                        },
                        onSaveMedia: config.mediaImageSaveHandler,
                        onBack: actions.close,
                        canForward: { row in
                            MineCollectionInteractionViewModel.canForward(row)
                        }
                    )
                    .toolbar(.hidden, for: .tabBar)
                case .collectionMessages:
                    CollectionMessagesView(
                        viewModel: CollectionMessagesViewModel(
                            networkOperationGuard: { DemoNetworkPresentation.allowsNetworkOperation }
                        ),
                        token: token,
                        onSelect: { _ in
                        },
                        onContentSelect: { row in
                            dependencies.collection.open(row)
                        },
                        onSelectMessage: { selection in
                            actions.selectMessage(selection, selection.row.conversationId ?? "")
                        },
                        onCopy: { row in
                            dependencies.collection.copy(row)
                        },
                        onForward: { row in
                            dependencies.collection.forward(row, showsSuccessToast: false)
                        },
                        onForwardMessage: { row, sourceMessage in
                            dependencies.collection.forward(row, sourceMessage: sourceMessage, showsSuccessToast: false)
                        },
                        onOpenURL: { url, displayText, source, row in
                            dependencies.collection.openURL(url, displayText: displayText, source: source, row: row)
                        },
                        onBack: actions.close,
                        canCopy: { row in
                            MineCollectionInteractionViewModel.canCopy(row)
                        },
                        canForward: { row in
                            MineCollectionInteractionViewModel.canForward(row)
                        },
                        playingAudioMessageId: dependencies.collection.playingAudioMessageId,
                        onStopAudioPlayback: dependencies.collection.stopAudioPlayback
                    )
                    .toolbar(.hidden, for: .tabBar)
                case let .readReceipt(messageId, _):
                    ReadReceiptView(
                        viewModel: ReadReceiptViewModel(messageId: messageId),
                        token: token
                    )
                    .toolbar(.hidden, for: .tabBar)
                case let .aiRobot(state):
                    AIRobotRouteContainerView(
                        initialState: state,
                        routeStore: dependencies.aiRoutes(),
                        token: token,
                        avatarSelectionHandler: config.avatarSelectionHandler,
                        configClipboardHandler: config.aiRobotConfigClipboardHandler,
                        onRoute: actions.openRoute,
                        onExit: actions.close
                    )
                    .toolbar(.hidden, for: .tabBar)
                case let .mediaPreview(preview):
                    if preview.kind == .image {
                        EmptyView()
                            .onAppear {
                                actions.presentMedia(preview)
                                actions.close()
                            }
                    } else {
                        ChatMediaPreviewView(
                            preview: preview,
                            token: token,
                            onSaveImage: config.mediaImageSaveHandler
                        )
                        .toolbar(.hidden, for: .tabBar)
                    }
                case let .filePreview(preview):
                    ChatFilePreviewView(
                        preview: preview,
                        token: token
                    )
                    .toolbar(.hidden, for: .tabBar)
                case let .textPreview(preview):
                    ChatTextPreviewView(
                        preview: preview,
                        token: token,
                        browserDestination: actions.browser
                    ) { url, displayText, textPreview in
                        dependencies.collection.openURL(
                            url,
                            displayText: displayText,
                            source: .textPreview,
                            preview: textPreview
                        )
                    }
                        .toolbar(.hidden, for: .tabBar)
                case let .multiForwardPreview(preview):
                    MultiForwardMessagesView(
                        viewModel: MultiForwardMessagesViewModel(preview: preview),
                        token: token,
                        onSelect: { row in
                            dependencies.collection.open(row)
                        },
                        onOpenURL: { url, displayText, source, row in
                            dependencies.collection.openURL(url, displayText: displayText, source: source, message: row)
                        },
                        browserDestination: actions.browser,
                        onSaveMedia: ChatSwiftUIConfigCenter.shared.current().mediaImageSaveHandler
                    )
                    .toolbar(.hidden, for: .tabBar)
                case let .locationDetail(location):
                    LocationDetailView(location: location, token: token)
                        .toolbar(.hidden, for: .tabBar)
                case let .forwardMessages(_, messageIds, merged):
                    ChatRouteUnsupportedView(
                        title: merged
                            ? NEChatUIKitSwiftUIBundle.localized("chat_forward_merged", value: "Merged Forward")
                            : NEChatUIKitSwiftUIBundle.localized("chat_forward_one_by_one", value: "Forward One by One"),
                        reason: String(format: NEChatUIKitSwiftUIBundle.localized("chat_forward_missing_state_format", value: "Forward state is missing for %d messages."), messageIds.count),
                        token: token
                    )
                    .toolbar(.hidden, for: .tabBar)
                case let .userSetting(context):
                    P2PSettingView(
                        context: context,
                        config: config,
                        token: token,
                        onPinMessageSelect: { selection in
                            actions.selectMessage(selection, context.conversationId)
                        },
                        onOpenUtilityMessageContent: { row in
                            dependencies.collection.open(row)
                        },
                        onCopy: { row in
                            dependencies.collection.copy(row)
                        },
                        onForward: { row in
                            dependencies.collection.forward(row)
                        },
                        onForwardMessage: { row, sourceMessage in
                            dependencies.collection.forward(row, sourceMessage: sourceMessage)
                        },
                        canCopy: { row in
                            MineCollectionInteractionViewModel.canCopy(row)
                        },
                        canForward: { row in
                            MineCollectionInteractionViewModel.canForward(row)
                        },
                        onOpenTeamChat: { context in
                            actions.openCreatedTeam(context)
                        }
                    )
                        .toolbar(.hidden, for: .tabBar)
                case let .userProfile(request):
                    if request.source == .selfAvatar {
                        MineView()
                            .toolbar(.hidden, for: .tabBar)
                    } else {
                        ContactUserInfoView(
                            viewModel: ContactUserInfoViewModel(
                                accountId: request.accountId,
                                isCurrentUser: request.accountId == IMKitClient.instance.account(),
                                isRobot: request.isRobot
                            ),
                            token: contactToken(for: token),
                            onOpenChat: { accountId, title in
                                actions.openP2P(accountId, title)
                            }
                        )
                        .toolbar(.hidden, for: .tabBar)
                    }
                case let .teamSetting(teamId, context):
                    if let provider = config.teamSettingViewProvider,
                       let teamSettingView = provider(teamId, context)
                    {
                        teamSettingView
                            .toolbar(.hidden, for: .tabBar)
                    } else {
                        ChatRouteUnsupportedView(
                            title: NEChatUIKitSwiftUIBundle.localized("chat_setting", value: "Chat Setting"),
                            reason: String(format: NEChatUIKitSwiftUIBundle.localized("chat_team_setting_requires_team_host_format", value: "Team setting for %@ should be handled by the Team SwiftUI module or the SwiftUI app route host."), teamId),
                            token: token
                        )
                        .toolbar(.hidden, for: .tabBar)
                    }
                case let .unsupported(url, reason):
                    ChatRouteUnsupportedView(title: url, reason: reason, token: token)
                        .toolbar(.hidden, for: .tabBar)
                default:
                    ChatRouteUnsupportedView(
                        title: route.id,
                        reason: NEChatUIKitSwiftUIBundle.localized("operation_unavailable", value: "Operation unavailable"),
                        token: token
                    )
                    .toolbar(.hidden, for: .tabBar)
                }
            }
    }

    private func contactToken(for token: ChatThemeToken) -> ContactThemeToken {
        token.styleMode == .fun ? .fun : .normal
    }
}

/// Both legacy route domains share this one Chat VM/View construction point.
@MainActor
enum DemoLegacyChatLeaf {
    static func make(context: ChatSessionContext, config: ChatSwiftUIConfig,
                     options: DemoLegacyChatLeafOptions) -> some View {
        DemoChatLeaf.make(
            viewModel: ChatSessionViewModel(context: context, config: config),
            token: options.tokenOverride,
            browser: options.browser, replaceChat: options.replaceChat,
            botSubSessionRemoved: nil, teamLifecycleExit: options.teamLifecycleExit,
            owner: nil, shellPresented: true, isInteractive: true, commands: nil
        )
        .id(options.identity)
        .toolbar(.hidden, for: .tabBar)
    }
}

struct ChatRouteUnsupportedView: View {
    var title: String
    var reason: String
    var token: ChatThemeToken

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.circle")
                .font(.system(size: 30))
                .foregroundColor(token.warningColor)
                .accessibilityLabel(title)
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(token.incomingTextColor)
                .multilineTextAlignment(.center)
            Text(reason)
                .font(.system(size: 14))
                .foregroundColor(token.secondaryTextColor)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(token.pageBackground.ignoresSafeArea())
    }
}
