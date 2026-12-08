// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import SwiftUI

struct AIWordSearchColumnPresentationContext {
  var maximumPanelHeight: CGFloat?
  var showsCancelButton = true
}

private struct AIWordSearchColumnPresentationContextKey: EnvironmentKey {
  static let defaultValue = AIWordSearchColumnPresentationContext()
}

extension EnvironmentValues {
  var aiWordSearchColumnPresentation: AIWordSearchColumnPresentationContext {
    get { self[AIWordSearchColumnPresentationContextKey.self] }
    set { self[AIWordSearchColumnPresentationContextKey.self] = newValue }
  }
}
