// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import SwiftUI

/// Exactly two permanent subviews: master then detail. Visibility is projected
/// by the shell; this Layout never creates or reparents business content.
public struct NEAdaptiveShellLayout: Layout {
  public let decision: NEAdaptiveLayoutDecision
  public init(decision: NEAdaptiveLayoutDecision) { self.decision = decision }

  public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let natural = CGSize(width: max(decision.railFrame.maxX, decision.contentFrame.maxX),
                         height: max(decision.railFrame.maxY, decision.fallbackTabFrame.maxY, decision.contentFrame.maxY))
    return CGSize(width: proposal.width ?? natural.width, height: proposal.height ?? natural.height)
  }

  public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    guard subviews.count == 2 else { return }
    for (index, frame) in [decision.masterFrame, decision.detailFrame].enumerated() {
      // Decision is root-local zero-origin. Add the incoming Layout origin once.
      subviews[index].place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
        anchor: UnitPoint(x: 0, y: 0), proposal: ProposedViewSize(width: frame.width, height: frame.height))
    }
  }
}
