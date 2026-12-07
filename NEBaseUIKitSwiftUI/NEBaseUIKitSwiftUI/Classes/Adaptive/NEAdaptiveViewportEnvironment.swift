// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import SwiftUI

private struct NEAdaptiveViewportKey: EnvironmentKey {
  static let defaultValue: NEAdaptiveViewport? = nil
}

public extension EnvironmentValues {
  var neAdaptiveViewport: NEAdaptiveViewport? {
    get { self[NEAdaptiveViewportKey.self] }
    set { self[NEAdaptiveViewportKey.self] = newValue }
  }
}

public extension View {
  /// Publishing a viewport does not load, pause or exit a business session.
  func neAdaptiveViewport(_ viewport: NEAdaptiveViewport?) -> some View {
    environment(\.neAdaptiveViewport, viewport)
  }
}
