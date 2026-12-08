// Copyright (c) 2026 NetEase. All rights reserved.

import SwiftUI

/// The current page's sole optional presentation consumer. No SDK or model
/// payload is retained here beyond the existing typed request callback.
@MainActor
public struct ContactPresentationActions {
  public let open: (ContactRouteRequest) -> Void

  public init(open: @escaping (ContactRouteRequest) -> Void) { self.open = open }
}

private struct ContactPresentationActionsKey: EnvironmentKey {
  static var defaultValue: ContactPresentationActions? { nil }
}

extension EnvironmentValues {
  var contactPresentationActions: ContactPresentationActions? {
    get { self[ContactPresentationActionsKey.self] }
    set { self[ContactPresentationActionsKey.self] = newValue }
  }
}

public extension View {
  @MainActor
  func contactPresentationActions(_ actions: ContactPresentationActions?) -> some View {
    environment(\.contactPresentationActions, actions)
  }
}
