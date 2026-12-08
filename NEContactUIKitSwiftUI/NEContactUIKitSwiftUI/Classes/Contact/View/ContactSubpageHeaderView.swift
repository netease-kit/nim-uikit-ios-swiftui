// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import NEBaseUIKitSwiftUI
import SwiftUI

public struct ContactSubpageHeaderView<Trailing: View>: View {
  var title: String
  var token: ContactThemeToken
  var onBack: (() -> Void)?
  private let adaptiveActions: [NEAdaptiveNavigationAction]?
  @ViewBuilder var trailing: () -> Trailing

  public init(title: String,
              token: ContactThemeToken,
              onBack: (() -> Void)? = nil,
              @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }) {
    self.init(title: title, token: token, onBack: onBack, adaptiveActions: nil, trailing: trailing)
  }

  public init(title: String, token: ContactThemeToken, onBack: (() -> Void)? = nil,
              adaptiveActions: [NEAdaptiveNavigationAction]?,
              @ViewBuilder trailing: @escaping () -> Trailing) {
    self.title = title
    self.token = token
    self.onBack = onBack
    self.adaptiveActions = adaptiveActions
    self.trailing = trailing
  }

  @ViewBuilder public var body: some View {
    let bar = NECommonNavigationBarView(
      title: title,
      backAction: onBack,
      trailingWidth: 60,
      backgroundColor: token.navigationBackground,
      separatorColor: token.rowSeparatorColor,
      showsSeparator: false
    ) {
      trailing()
    }
    if let adaptiveActions {
      bar.neAdaptiveCustomNavigationActions(adaptiveActions)
        .neCommonTheme(NEContactCommonPresentation.commonTheme(for: token))
    } else {
      bar.neCommonTheme(NEContactCommonPresentation.commonTheme(for: token))
    }
  }
}
