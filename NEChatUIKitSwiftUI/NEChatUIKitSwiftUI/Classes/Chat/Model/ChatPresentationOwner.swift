// Copyright (c) 2026 NetEase. All rights reserved.

import Foundation

/// A UI presentation occurrence. Geometry and message anchors never change it.
public struct ChatPresentationOwner: Equatable, Sendable {
  public let loginGeneration: UUID
  public let occurrenceID: UUID

  public init(loginGeneration: UUID, occurrenceID: UUID) {
    self.loginGeneration = loginGeneration
    self.occurrenceID = occurrenceID
  }
}

public struct ChatPresentationVisibility: Equatable, Sendable {
  public let shellVisible: Bool
  public let contentVisible: Bool
  public let isInteractive: Bool

  public init(shellVisible: Bool, contentVisible: Bool, isInteractive: Bool) {
    self.shellVisible = shellVisible
    self.contentVisible = contentVisible
    self.isInteractive = isInteractive
  }
}

enum ChatPresentationVisibilityChange {
  case shell(Bool)
  case content(Bool)
  case interactivity(Bool)
}

/// UI ownership only. The VM remains the authority for conversation lifecycle.
struct ChatPresentationOwnership: Equatable {
  enum Phase: Equatable { case legacy, owned, ending, ended }
  private(set) var phase: Phase = .legacy
  private(set) var owner: ChatPresentationOwner?
  private(set) var isMounted = false
  private(set) var didBeginCore = false
  private var hasShellInput = false
  private var hasInteractivityInput = false
  private(set) var visibility = ChatPresentationVisibility(
    shellVisible: true, contentVisible: true, isInteractive: true
  )

  var acceptsCallbacks: Bool { phase == .legacy || phase == .owned }
  var permitsVisibility: Bool {
    phase == .legacy || (phase == .owned && isMounted &&
      visibility.shellVisible && visibility.contentVisible)
  }

  mutating func begin(_ token: ChatPresentationOwner) -> Bool {
    switch phase {
    case .legacy:
      owner = token
      phase = .owned
      return true
    case .owned: return owner == token
    case .ending, .ended: return false
    }
  }

  mutating func mount(_ token: ChatPresentationOwner,
                      initialVisibility: ChatPresentationVisibility? = nil) -> Bool {
    guard phase == .owned, owner == token else { return false }
    if !didBeginCore, let initialVisibility {
      visibility = ChatPresentationVisibility(
        shellVisible: hasShellInput ? visibility.shellVisible : initialVisibility.shellVisible,
        contentVisible: initialVisibility.contentVisible,
        isInteractive: hasInteractivityInput ? visibility.isInteractive : initialVisibility.isInteractive
      )
      hasShellInput = true
      hasInteractivityInput = true
    }
    isMounted = true
    return true
  }

  mutating func unmount(_ token: ChatPresentationOwner) -> Bool {
    guard phase == .owned, owner == token else { return false }
    isMounted = false
    return true
  }

  mutating func didEnterCore() {
    guard phase == .owned else { return }
    didBeginCore = true
  }

  mutating func update(_ value: ChatPresentationVisibility, owner token: ChatPresentationOwner) -> Bool {
    guard phase == .owned, owner == token else { return false }
    visibility = value
    hasShellInput = true
    hasInteractivityInput = true
    return true
  }

  mutating func update(_ change: ChatPresentationVisibilityChange,
                       owner token: ChatPresentationOwner) -> Bool {
    guard phase == .owned, owner == token else { return false }
    switch change {
    case let .shell(value):
      visibility = ChatPresentationVisibility(
        shellVisible: value, contentVisible: visibility.contentVisible,
        isInteractive: visibility.isInteractive
      )
      hasShellInput = true
    case let .content(value):
      visibility = ChatPresentationVisibility(
        shellVisible: visibility.shellVisible, contentVisible: value,
        isInteractive: visibility.isInteractive
      )
    case let .interactivity(value):
      visibility = ChatPresentationVisibility(
        shellVisible: visibility.shellVisible, contentVisible: visibility.contentVisible,
        isInteractive: value
      )
      hasInteractivityInput = true
    }
    return true
  }

  mutating func startEnding(_ token: ChatPresentationOwner) -> Bool {
    guard phase == .owned, owner == token else { return false }
    phase = .ending
    return true
  }

  mutating func finishEnding() {
    guard phase == .ending else { return }
    isMounted = false
    visibility = ChatPresentationVisibility(
      shellVisible: false, contentVisible: false, isInteractive: false
    )
    phase = .ended
  }
}
