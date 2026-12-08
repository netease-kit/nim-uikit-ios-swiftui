// Copyright (c) 2026 NetEase. All rights reserved.

import Foundation

/// A single module-internal UI port. Existing public callbacks keep their
/// business-ID domain and are used only when this port is absent.
enum ChatTimelinePresentationEvent {
  case loadOlder(anchorID: String?)
  case visibleAnchor(String?)
  case visibleRows(Set<String>)
  case operation(MessageOperation, targetID: String)
}
