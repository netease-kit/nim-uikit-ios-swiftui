// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import Foundation
import NEChatKit

public final class NEContactUIKitSwiftUIClient {
  public static let shared = NEContactUIKitSwiftUIClient()

  public private(set) var config = ContactSwiftUIConfig()
  private var didReportInitialization = false

  private init() {}

  /// 初始化 Contact 组件；宿主必须调用，内部会完成初始化埋点上报。
  public func setup(config: ContactSwiftUIConfig = ContactSwiftUIConfig()) {
    self.config = config
    ContactSwiftUIConfigCenter.shared.update(config)
    reportInitializationIfNeeded()
  }

  public func updateConfig(_ config: ContactSwiftUIConfig) {
    self.config = config
    ContactSwiftUIConfigCenter.shared.update(config)
  }

  private func reportInitializationIfNeeded() {
    guard !didReportInitialization else {
      return
    }
    ChatKitClient.shared.buryDataPoints(
      "ContactUIKitSwiftUI",
      version: ChatKitClient.componentVersion(for: Bundle(for: NEContactUIKitSwiftUIClient.self),
                                             fallback: imkitVersion)
    )
    didReportInitialization = true
  }
}
