// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import SwiftUI

public struct NECommonSelectionIndicatorView: View {
  @Environment(\.neCommonTheme) private var token
  private let isSelected: Bool
  private let isEnabled: Bool
  private let size: CGFloat

  public init(isSelected: Bool,
              isEnabled: Bool = true,
              size: CGFloat = 20) {
    self.isSelected = isSelected
    self.isEnabled = isEnabled
    self.size = size
  }

  public var body: some View {
    Image(imageName, bundle: NEBaseUIKitSwiftUIBundle.bundle)
      .renderingMode(.original)
      .resizable()
      .scaledToFit()
      .opacity(isEnabled ? 1 : 0.45)
    .frame(width: size, height: size)
    .accessibilityLabel(accessibilityLabel)
  }

  private var imageName: String {
    guard isSelected else { return "unselect" }
    return token.styleMode == .fun ? "fun_select" : "select"
  }

  private var accessibilityLabel: String {
    isSelected
      ? NEBaseUIKitSwiftUIBundle.localized("common_selected", fallback: "Selected")
      : NEBaseUIKitSwiftUIBundle.localized("common_unselected", fallback: "Not selected")
  }
}
