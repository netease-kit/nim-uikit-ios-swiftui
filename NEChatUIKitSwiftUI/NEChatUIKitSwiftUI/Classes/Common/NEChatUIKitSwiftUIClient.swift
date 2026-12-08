// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import Foundation
import NEChatKit

public final class NEChatUIKitSwiftUIClient {
  public static let shared = NEChatUIKitSwiftUIClient()

  public private(set) var config = ChatSwiftUIConfig()
  public private(set) var router = NEChatSwiftUIRouter()
  private var didReportInitialization = false
  private var pushRoutePayloadBeforeSendRestore: (() -> Void)?

  private init() {}

  /// 初始化 Chat 组件；宿主必须调用，内部会完成初始化埋点上报。
  public func setup(config: ChatSwiftUIConfig = ChatSwiftUIConfig(),
                    router: NEChatSwiftUIRouter = NEChatSwiftUIRouter(),
                    registerLegacyRoutes: Bool = false) {
    self.config = config
    self.router = router
    ChatSwiftUIConfigCenter.shared.update(config)
    reportInitializationIfNeeded()
    if registerLegacyRoutes {
      router.registerLegacyRoutes()
    }
  }

  public func updateConfig(_ config: ChatSwiftUIConfig) {
    self.config = config
    ChatSwiftUIConfigCenter.shared.update(config)
  }

  public func installPushRoutePayloadBeforeSend(chatRepo: ChatRepo = .shared,
                                                currentAccountProvider: @escaping () -> String? = {
                                                  IMKitClient.instance.account()
                                                }) {
    uninstallPushRoutePayloadBeforeSend()

    let previousDecorator = ChatKitClient.shared.beforeSendDecorator
    ChatKitClient.shared.beforeSendDecorator = { sendParams in
      if let previousDecorator {
        guard let decorated = previousDecorator(sendParams) else {
          return nil
        }
        return chatRepo.swiftUIApplyPushRoutePayload(
          to: decorated,
          currentAccountId: currentAccountProvider()
        )
      }
      return chatRepo.swiftUIApplyPushRoutePayload(
        to: sendParams,
        currentAccountId: currentAccountProvider()
      )
    }

    pushRoutePayloadBeforeSendRestore = {
      ChatKitClient.shared.beforeSendDecorator = previousDecorator
    }
  }

  public func uninstallPushRoutePayloadBeforeSend() {
    guard let restore = pushRoutePayloadBeforeSendRestore else {
      return
    }
    restore()
    pushRoutePayloadBeforeSendRestore = nil
  }

  private func reportInitializationIfNeeded() {
    guard !didReportInitialization else {
      return
    }
    ChatKitClient.shared.buryDataPoints(
      "ChatUIKitSwiftUI",
      version: ChatKitClient.componentVersion(for: Bundle(for: NEChatUIKitSwiftUIClient.self),
                                             fallback: imkitVersion)
    )
    didReportInitialization = true
  }
}
