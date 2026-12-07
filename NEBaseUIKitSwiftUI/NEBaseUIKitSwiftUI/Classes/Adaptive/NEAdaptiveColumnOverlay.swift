// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import SwiftUI

/// Where the overlay's content sits inside its column.
public enum NEAdaptiveColumnOverlayDetent: Equatable, Sendable {
  /// Anchored to the column's bottom edge. `maxHeight` caps the content; a nil
  /// cap only limits it to the column's own height.
  case bottom(maxHeight: CGFloat?)
  /// Covers the whole column, like a pushed page rendered in place.
  case fill
}

/// One presented overlay. The shell asks the center for the topmost dismiss so
/// the rail's back closes the overlay before it pops the page that owns it.
public struct NEAdaptiveColumnOverlayRegistration {
  public let id: UUID
  public let dismiss: @MainActor () -> Void
  /// The overlay page's trailing rail action, mirroring Swift's
  /// `id.sureButton` projection. Supplying one replaces the underlying page's
  /// actions while the overlay is open, as the Swift column-overlay page does.
  public let railAction: NEAdaptiveNavigationAction?

  public init(id: UUID, dismiss: @escaping @MainActor () -> Void,
              railAction: NEAdaptiveNavigationAction? = nil) {
    self.id = id; self.dismiss = dismiss; self.railAction = railAction
  }
}

/// Page-local custom modal ownership (bottom sheets/action sheets rendered with
/// `.overlay`). The shell uses it for rail back even when there is no column
/// overlay, so rail back closes the sheet before leaving the page.
@MainActor
public final class NECommonPageModalCenter: ObservableObject {
  public static let shared = NECommonPageModalCenter()

  @Published public private(set) var isActive = false
  public private(set) var dismissAction: (() -> Void)?

  private init() {}

  public func activate(dismiss: @escaping () -> Void) {
    dismissAction = dismiss
    if !isActive { isActive = true }
  }

  public func deactivate() {
    dismissAction = nil
    if isActive { isActive = false }
  }

  public func dismissFromOutside() {
    dismissAction?()
  }
}

/// Column-local overlay ownership. It holds no page state: callers keep the
/// page mounted and only publish/withdraw a dismiss closure.
@MainActor
public final class NEAdaptiveColumnOverlayCenter: ObservableObject {
  /// 当前 shell 的覆盖中心。window overlay（聊天页）在 shell 之外呈现，
  /// 需要把它的覆盖页注册到同一个中心，侧栏返回才能逐层关闭。
  public static weak var current: NEAdaptiveColumnOverlayCenter?

  @Published private(set) var registrations = [NEAdaptiveColumnOverlayRegistration]()

  public init() {}

  public var isPresented: Bool { !registrations.isEmpty }

  public var top: NEAdaptiveColumnOverlayRegistration? { registrations.last }

  /// Registration is idempotent per id so re-renders cannot stack dismissals.
  public func register(_ registration: NEAdaptiveColumnOverlayRegistration) {
    if let index = registrations.firstIndex(where: { $0.id == registration.id }) {
      registrations[index] = registration
    } else {
      registrations.append(registration)
    }
  }

  public func unregister(id: UUID) {
    registrations.removeAll { $0.id == id }
  }

  /// 关闭当前列所有覆盖页（切换会话等场景：旧会话的覆盖页不能继续盖住新会话）。
  @discardableResult
  public func dismissAll() -> Int {
    var count = 0
    while dismissTop() { count += 1 }
    return count
  }

  /// Closes only the topmost overlay. Returns false when nothing was open, so
  /// the caller can fall through to the page's own back action.
  @discardableResult
  public func dismissTop() -> Bool {
    guard let registration = registrations.popLast() else { return false }
    registration.dismiss()
    return true
  }
}

/// Pure folding rule so the height contract is testable without a render.
public enum NEAdaptiveColumnOverlayLayout {
  public static func cap(columnHeight: CGFloat, detent: NEAdaptiveColumnOverlayDetent) -> CGFloat {
    let height = max(0, columnHeight)
    switch detent {
    case .fill: return height
    case let .bottom(maxHeight): return min(max(0, maxHeight ?? height), height)
    }
  }
}

private struct NEAdaptiveColumnOverlayMaximumHeightKey: EnvironmentKey {
  static let defaultValue: CGFloat? = nil
}

public extension EnvironmentValues {
  /// The current column overlay's height cap, so a bottom sheet can size itself
  /// to `min(its design height, column height)` exactly as Swift does.
  var neAdaptiveColumnOverlayMaximumHeight: CGFloat? {
    get { self[NEAdaptiveColumnOverlayMaximumHeightKey.self] }
    set { self[NEAdaptiveColumnOverlayMaximumHeightKey.self] = newValue }
  }
}

private struct NEAdaptiveColumnOverlayCenterKey: EnvironmentKey {
  static let defaultValue: NEAdaptiveColumnOverlayCenter? = nil
}

public extension EnvironmentValues {
  /// The shell installs one center; pages inside its slots register overlays.
  var neAdaptiveColumnOverlayCenter: NEAdaptiveColumnOverlayCenter? {
    get { self[NEAdaptiveColumnOverlayCenterKey.self] }
    set { self[NEAdaptiveColumnOverlayCenterKey.self] = newValue }
  }
}

public extension View {
  /// Presents `content` inside this page's column only: the dim never reaches
  /// the rail, the height folds to `detent`, the page underneath stays mounted
  /// and the shell's rail back closes this overlay first.
  ///
  /// Use it on a page root that the adaptive shell already framed, not on a
  /// window-level container.
  @MainActor
  func neAdaptiveColumnOverlay<OverlayContent: View>(
    isPresented: Binding<Bool>,
    id: UUID? = nil,
    detent: NEAdaptiveColumnOverlayDetent = .bottom(maxHeight: nil),
    dimOpacity: CGFloat = 0.5,
    dismissOnDimTap: Bool = true,
    railAction: NEAdaptiveNavigationAction? = nil,
    @ViewBuilder content: @escaping () -> OverlayContent
  ) -> some View {
    modifier(NEAdaptiveColumnOverlayModifier(isPresented: isPresented, explicitID: id,
      detent: detent, dimOpacity: dimOpacity, dismissOnDimTap: dismissOnDimTap,
      railAction: railAction, content: content))
  }
}

private struct NEAdaptiveColumnOverlayInput: Equatable {
  let isPresented: Bool
  let id: UUID
  let railActionID: String?
  let railActionTitle: String?
  let railActionEnabled: Bool
}

@MainActor
private struct NEAdaptiveColumnOverlayModifier<OverlayContent: View>: ViewModifier {
  @Environment(\.neAdaptiveColumnOverlayCenter) private var center
  @Environment(\.neAdaptiveViewport) private var viewport
  @Binding var isPresented: Bool
  // A fresh default UUID per render would leave stale registrations behind;
  // callers that do not pass one get a stable per-occurrence identity.
  let explicitID: UUID?
  let detent: NEAdaptiveColumnOverlayDetent
  let dimOpacity: CGFloat
  let dismissOnDimTap: Bool
  let railAction: NEAdaptiveNavigationAction?
  let content: () -> OverlayContent

  @State private var occurrenceID = UUID()
  @State private var holdsChatFocusGate = false

  private var id: UUID { explicitID ?? occurrenceID }

  private var input: NEAdaptiveColumnOverlayInput {
    NEAdaptiveColumnOverlayInput(isPresented: isPresented, id: id,
      railActionID: railAction?.id, railActionTitle: railAction?.label.title,
      railActionEnabled: railAction?.isEnabled ?? false)
  }

  func body(content page: Content) -> some View {
    page
      .overlay {
        GeometryReader { geometry in
          if isPresented {
            overlay(size: presentedSize(geometry.size))
              .transition(.opacity)
          }
        }
      }
      .animation(.easeInOut(duration: 0.25), value: isPresented)
      .onAppear {
        syncRegistration()
        syncChatFocusGate()
        dismissChatKeyboardIfNeeded()
      }
      .onChange(of: input) { input in
        syncRegistration()
        syncChatFocusGate()
        if input.isPresented { dismissChatKeyboardIfNeeded() }
      }
      .onDisappear {
        center?.unregister(id: id)
        releaseChatFocusGate()
      }
  }

  @ViewBuilder private func overlay(size: CGSize) -> some View {
    ZStack(alignment: .bottom) {
      Color.black.opacity(dimOpacity)
        .contentShape(Rectangle())
        .onTapGesture { if dismissOnDimTap { dismiss() } }
        .accessibilityIdentifier("id.adaptive.columnOverlay.dim")

      body(size: size)
    }
    .frame(width: max(0, size.width), height: max(0, size.height), alignment: .bottom)
    // Visual clipping alone does not limit descendant hit regions.
    .contentShape(Rectangle())
    .clipped()
    .accessibilityElement(children: .contain)
    .accessibilityAddTraits(.isModal)
    .accessibilityIdentifier("id.adaptive.columnOverlay")
  }

  @ViewBuilder private func body(size: CGSize) -> some View {
    let overlayContent = content()
      .environment(\.neCommonLocalBackAction, overlayLocalBackAction)
    switch detent {
    case .fill:
      overlayContent
        .frame(width: max(0, size.width), height: max(0, size.height))
    case let .bottom(maxHeight):
      let cap = NEAdaptiveColumnOverlayLayout.cap(columnHeight: size.height,
                                                  detent: .bottom(maxHeight: maxHeight))
      VStack(spacing: 0) {
        Spacer(minLength: 0)
        overlayContent
          .frame(maxWidth: max(0, size.width))
          .frame(maxHeight: cap)
          .environment(\.neAdaptiveColumnOverlayMaximumHeight, cap)
      }
      .frame(width: max(0, size.width), height: max(0, size.height), alignment: .bottom)
    }
  }

  /// 覆盖页的返回默认关闭当前列内覆盖页：页内 `dismiss()` 只作用于 SwiftUI
  /// presentation，对列内覆盖无效；侧栏/页内返回都走这里，页内仍可用更内层的
  /// `neCommonLocalBackAction` 覆盖特定子页面的返回。
  private var overlayLocalBackAction: () -> Void {
    {
      if center?.dismissTop() != true {
        dismiss()
      }
    }
  }

  /// 覆盖页按列铺满：页面内容有时被安全区裁短（嵌套覆盖页/键盘），
  /// 只按 GeometryReader 高度铺会导致底部露出版面；以列槽位高度为准补齐。
  private func presentedSize(_ size: CGSize) -> CGSize {
    guard detent == .fill, let slot = viewport?.localBounds,
          slot.height.isFinite, slot.height > size.height + 0.5 else {
      return size
    }
    return CGSize(width: size.width, height: slot.height)
  }

  /// 覆盖页出现后，聊天输入框可能在重排中把键盘抢回去；连续两次（首帧和
  /// 一次 runloop 后）释放，保证覆盖页里的输入框第一次点击就能拿到焦点。
  private func dismissChatKeyboardIfNeeded() {
    guard isPresented else { return }
    NECommonKeyboard.dismissChatInputIfFocused()
    let presentation = _isPresented
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
      guard presentation.wrappedValue else { return }
      NECommonKeyboard.dismissChatInputIfFocused()
    }
  }

  /// 覆盖页期间抑制聊天输入框焦点；覆盖页自己的输入框不受门禁影响。
  private func syncChatFocusGate() {
    if isPresented {
      guard !holdsChatFocusGate else { return }
      holdsChatFocusGate = true
      NECommonChatFocusGate.shared.acquire()
    } else {
      releaseChatFocusGate()
    }
  }

  private func releaseChatFocusGate() {
    guard holdsChatFocusGate else { return }
    holdsChatFocusGate = false
    NECommonChatFocusGate.shared.release()
  }

  private func dismiss() {
    guard isPresented else { return }
    isPresented = false
  }

  private func syncRegistration() {
    guard let center else { return }
    guard isPresented else {
      center.unregister(id: id)
      return
    }
    center.register(NEAdaptiveColumnOverlayRegistration(id: id,
      dismiss: { if isPresented { isPresented = false } }, railAction: railAction))
  }
}
