// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import Foundation
import Combine
import NEChatKit

public final class NEAISearchSwiftUIClient: NSObject, ObservableObject, XKitService {
  public static let shared = NEAISearchSwiftUIClient()

  @Published public var activeRoute: AIWordSearchRoute?
  @Published public var toastMessage: String?
  /// Mounted column presenters. While one is on screen it owns the route, so
  /// the window-level presenter must not render a second copy.
  @Published public private(set) var columnHostCount = 0

  public let serviceName: String = NEAISearchPlugin
  /// 模块注册事件使用组件版本，与组件初始化埋点的版本口径保持一致。
  public let versionName: String = ChatKitClient.componentVersion(for: Bundle(for: NEAISearchSwiftUIClient.self),
                                                                 fallback: imkitVersion)
  public let appKey: String = IMKitClient.instance.appKey()
  private let setupLock = NSLock()
  private var didSetup = false

  override private init() {
    super.init()
  }

  /// 初始化 AI 搜索插件；宿主必须调用，内部会完成初始化埋点上报。
  public func setupInit() {
    setupLock.lock()
    let shouldSetup = !didSetup
    if shouldSetup {
      didSetup = true
    }
    setupLock.unlock()
    guard shouldSetup else {
      return
    }

    IMKitPluginManager.shared.registerSwiftPlugin(serviceName, self)
    XKitServiceManager.getInstance().registerService(serviceName, service: self)
    ChatKitClient.shared.buryDataPoints(
      "AISearchKitSwiftUI",
      version: ChatKitClient.componentVersion(for: Bundle(for: NEAISearchSwiftUIClient.self),
                                             fallback: imkitVersion)
    )
  }

  public func open(query: String,
                   source: AIWordSearchSource = .messageMenu,
                   conversationId: String? = nil,
                   messageClientId: String? = nil) {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard NEChatDetectNetworkTool.shareInstance.manager?.isReachable != false else {
      showToast(NEAISearchSwiftUIBundle.localized(NEAISearchLocalizableKey.networkError, value: "Network error"))
      return
    }
    guard !trimmed.isEmpty else {
      showToast(NEAISearchSwiftUIBundle.localized(NEAISearchLocalizableKey.notSupported, value: "Not supported"))
      return
    }

    updateOnMain {
      self.activeRoute = AIWordSearchRoute(
        query: trimmed,
        source: source,
        conversationId: conversationId,
        messageClientId: messageClientId
      )
    }
  }

  public func registerColumnHost() {
    updateOnMain { self.columnHostCount += 1 }
  }

  public func unregisterColumnHost() {
    updateOnMain { self.columnHostCount = max(0, self.columnHostCount - 1) }
  }

  public func dismissActiveRoute() {
    updateOnMain {
      self.activeRoute = nil
    }
  }

  /// Closes this presentation only while it is still the current route.
  public func dismissRoute(ifCurrentID expectedID: String) {
    updateOnMain {
      guard self.activeRoute?.id == expectedID else {
        return
      }
      self.activeRoute = nil
    }
  }

  public func showToast(_ message: String) {
    updateOnMain {
      self.toastMessage = message
    }
  }

  public func consumeToast() {
    updateOnMain {
      self.toastMessage = nil
    }
  }

  private func updateOnMain(_ update: @escaping () -> Void) {
    if Thread.isMainThread {
      update()
    } else {
      DispatchQueue.main.async(execute: update)
    }
  }
}

extension NEAISearchSwiftUIClient: IMKitSwiftPluginService {
  public func registerSwiftPlugin(_ text: String) -> OperationItem? {
    OperationItem(
      text: NEAISearchSwiftUIBundle.localized(NEAISearchLocalizableKey.operationAIWordSearch, value: "AI Search"),
      imageName: NEAISearchSwiftUIConstants.operationIconName,
      imageResource: NEAISearchSwiftUIBundle.imageResource(named: NEAISearchSwiftUIConstants.operationIconName),
      type: .plugin
    ) { [weak self] in
      self?.open(query: text, source: .messageMenu)
    }
  }
}
