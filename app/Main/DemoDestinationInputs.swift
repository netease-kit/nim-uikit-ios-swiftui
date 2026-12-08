// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import Foundation
import NEChatUIKitSwiftUI
import NEConversationUIKitSwiftUI
import NEContactUIKitSwiftUI
import SwiftUI

@MainActor
struct DemoChatFactoryDependencies {
    let collection: MineCollectionInteractionViewModel
    let aiRoutes: @MainActor () -> AIRobotRouteStore
}

@MainActor
struct DemoChatDestinationActions {
    let openRoute: (NEChatSwiftUIRoute) -> Void
    let replaceChat: ((NEChatSwiftUIRoute) -> Void)?
    let openCreatedTeam: (ChatSessionContext) -> Void
    let selectMessage: (PinMessageSelection, String) -> Void
    let openP2P: (String, String) -> Void
    let close: () -> Void
    let presentMedia: (ChatMediaPreviewState) -> Void
    let teamLifecycleExit: ((String) -> Void)?
    let browser: (URL, String) -> AnyView
}

@MainActor
struct DemoLegacyDestinationActions {
    let openConversation: (ConversationRouteContext) -> Void
    let completeForwardSelection: (ConversationRouteContext) -> Void
    let completeContactSelection: (ContactSelectionResult, String?) -> Void
    let openTeamConversation: (String) -> Void
    let appendRoute: (LegacyRoute) -> Void
    let openChatRoute: (NEChatSwiftUIRoute) -> Void
    let closeAIRobot: () -> Void
}

/// Preserve the different identity and optional callbacks of both legacy hosts.
@MainActor
struct DemoLegacyChatLeafOptions {
    let identity: String
    let tokenOverride: ChatThemeToken?
    let browser: (URL, String) -> AnyView
    let replaceChat: ((NEChatSwiftUIRoute) -> Void)?
    let teamLifecycleExit: ((String) -> Void)?

    static func legacyTyped(identity: String,
                            browser: @escaping (URL, String) -> AnyView) -> Self {
        Self(identity: identity, tokenOverride: nil, browser: browser,
             replaceChat: nil, teamLifecycleExit: nil)
    }
}
