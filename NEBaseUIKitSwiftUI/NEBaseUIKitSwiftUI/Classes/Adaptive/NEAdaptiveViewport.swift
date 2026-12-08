// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import CoreGraphics
import Foundation

public enum NEAdaptiveSlot: Equatable, Sendable { case master, detail }

/// A slot's local projection, not a second owner of page or business lifecycle.
/// Safe-area consumption and publication revision are supplied by the host.
public struct NEAdaptiveViewport: Equatable, Sendable {
  public let slot: NEAdaptiveSlot
  public let frameInShell: CGRect
  public let localBounds: CGRect
  public let contentInsets: NEAdaptiveInsets
  public let isPresented: Bool
  public let isInteractive: Bool
  public let revision: UInt64

  public init(slot: NEAdaptiveSlot, frameInShell: CGRect, contentInsets: NEAdaptiveInsets,
              isPresented: Bool, isInteractive: Bool, revision: UInt64) {
    self.slot = slot; self.frameInShell = frameInShell
    localBounds = CGRect(origin: .zero, size: frameInShell.size)
    self.contentInsets = contentInsets; self.isPresented = isPresented
    self.isInteractive = isInteractive; self.revision = revision
  }
}

public extension NEAdaptiveViewport {
  /// 折叠屏展开竖屏是单列宽屏（内容列约 597pt）：页面顶部导航按钮落在系统侧边
  /// 状态区内，Swift 版此时把按钮迁移到侧栏承载；横屏分栏（主列 320/详情列 558）
  /// 不迁移，避免把按钮从可见的页内抢走。
  var migratesHeaderActionsToRail: Bool {
    localBounds.width >= 560
  }
}
