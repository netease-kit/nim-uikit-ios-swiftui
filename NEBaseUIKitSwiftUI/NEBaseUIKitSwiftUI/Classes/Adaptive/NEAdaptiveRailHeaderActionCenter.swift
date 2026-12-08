// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import SwiftUI

/// 覆盖页（转发选择、邀请成员等）自己的返回/确定/多选，需要挂到侧栏。
public struct NEAdaptiveRailHeaderAction: Identifiable {
  public let id: String
  public let title: String
  public let systemImage: String?
  public let isEnabled: Bool
  /// 根列表（会话/通讯录）的搜索/加号；只在 rail 仍展示分区时出现。
  public let isRootPageAction: Bool
  public let action: @MainActor () -> Void

  public init(id: String, title: String, systemImage: String? = nil,
              isEnabled: Bool = true, isRootPageAction: Bool = false,
              action: @escaping @MainActor () -> Void) {
    self.id = id
    self.title = title
    self.systemImage = systemImage
    self.isEnabled = isEnabled
    self.isRootPageAction = isRootPageAction
    self.action = action
  }
}

/// 侧栏顶部动作。动作按 **归属页面 + 分区（tab）** 登记：
/// 侧栏只取当前分区的动作，切 tab/旋转后不会把别的页面的按钮带过来，
/// 也不再依赖页面的 appear/disappear 时序来清理。
public final class NEAdaptiveRailHeaderActionCenter: ObservableObject {
  public static let shared = NEAdaptiveRailHeaderActionCenter()

  private struct Entry {
    var actions: [NEAdaptiveRailHeaderAction]
    var sectionID: String?
  }

  private var entries: [String: Entry] = [:]
  @Published private(set) var revision = 0

  private init() {}

  public func set(_ actions: [NEAdaptiveRailHeaderAction], owner: String,
                  sectionID: String? = nil) {
    let previous = entries[owner]
    entries[owner] = Entry(actions: actions, sectionID: sectionID)
    let changed = previous == nil
      || previous?.sectionID != sectionID
      || previous?.actions.map(\.id) != actions.map(\.id)
      || previous?.actions.map(\.isEnabled) != actions.map(\.isEnabled)
    if changed { revision &+= 1 }
  }

  public func clear(owner: String) {
    if entries.removeValue(forKey: owner) != nil { revision &+= 1 }
  }

  /// 当前分区可用的动作：分区匹配，或未限定分区的全局动作（覆盖页/选择页）。
  public func actions(forSection sectionID: String?,
                      showsRootPageActions: Bool = true) -> [NEAdaptiveRailHeaderAction] {
    entries.values
      .filter { $0.sectionID == nil || $0.sectionID == sectionID }
      .flatMap { $0.actions }
      .filter { showsRootPageActions || !$0.isRootPageAction }
  }

  public var allActions: [NEAdaptiveRailHeaderAction] {
    actions(forSection: nil)
  }
}

private struct NEAdaptiveSectionIDKey: EnvironmentKey {
  static let defaultValue: String? = nil
}

public extension EnvironmentValues {
  /// 当前 tab/分区 id（与 NEAdaptiveRailSection.id 一致），页面注册侧栏动作时标注归属。
  var neAdaptiveSectionID: String? {
    get { self[NEAdaptiveSectionIDKey.self] }
    set { self[NEAdaptiveSectionIDKey.self] = newValue }
  }
}


/// 侧栏顶部动作的实际屏幕 frame。页面内的弹层（如会话「添加」菜单）需要
/// 锚到按钮而不是猜一个固定 top；动作迁移到 rail 后由 rail 发布，页面读取。
@MainActor
public final class NEAdaptiveRailActionFrameCenter: ObservableObject {
  public static let shared = NEAdaptiveRailActionFrameCenter()

  @Published public private(set) var revision = 0
  private var frames: [String: CGRect] = [:]

  private init() {}

  public func set(_ frame: CGRect, for id: String) {
    guard frames[id] != frame else { return }
    frames[id] = frame
    revision &+= 1
  }

  public func frame(for id: String) -> CGRect? { frames[id] }
}
