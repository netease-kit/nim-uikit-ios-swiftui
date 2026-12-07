// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import Combine

/// Observation storage for an opt-in managed Chat presentation. The projected
/// publisher retains its Published type; the VM owns the observation policy.
///
/// Before adoption this preserves Published's willSet behavior. Managed getters
/// read committed state. During reentrant notification, a publisher snapshot can
/// lag that getter; after synchronous delivery drains they agree again.
@MainActor
@propertyWrapper
public final class ChatPresentationPublished<Value> {
  @Published private var snapshot: Value
  private var committed: Value?
  private var pendingSnapshots = [Value]()
  private var isDelivering = false
  private var observationBatchDepth = 0
  private var legacyPublicationDepth = 0
  private var committedWriteRevision: UInt64 = 0
  private var adoptionProjection: ((Value) -> Value)?
  private var notify: (() -> Void)?

  public init(wrappedValue: Value) {
    snapshot = wrappedValue
  }

  public var wrappedValue: Value {
    get { committed ?? snapshot }
    set {
      guard case .some = committed else {
        legacyPublicationDepth += 1
        defer {
          // Adoption can occur in either objectWillChange or Published's
          // willSet delivery. A later owned write (especially end cleanup)
          // takes precedence over this older legacy publication frame.
          if case .some = committed, committedWriteRevision == 0 {
            let inherited = adoptionProjection?(newValue) ?? newValue
            committed = .some(inherited)
            if adoptionProjection != nil, legacyPublicationDepth == 1 {
              pendingSnapshots.append(inherited)
            }
          }
          legacyPublicationDepth -= 1
          if legacyPublicationDepth == 0 { adoptionProjection = nil }
          deliverSnapshotsIfPossible()
        }
        notify?()
        snapshot = newValue
        return
      }
      committed = .some(newValue)
      committedWriteRevision &+= 1
      pendingSnapshots.append(newValue)
      deliverSnapshotsIfPossible()
    }
  }

  public var projectedValue: Published<Value>.Publisher { $snapshot }

  func bindNotification(_ notify: @escaping () -> Void) {
    self.notify = notify
  }

  func enableCommittedObservation() {
    if committed == nil { committed = .some(snapshot) }
  }

  /// A one-time representation migration, not a later domain mutation. While
  /// adopting in legacy willSet delivery, inherit the in-flight full value and
  /// project it at the outer frame boundary. Real owned writes/end still win.
  func enableCommittedObservation(projecting projection: @escaping (Value) -> Value) {
    guard committed == nil else { return }
    let adopted = projection(snapshot)
    committed = .some(adopted)
    if legacyPublicationDepth > 0 {
      adoptionProjection = projection
    } else {
      pendingSnapshots.append(adopted)
    }
    deliverSnapshotsIfPossible()
  }

  /// Mutations remain synchronous. Only their observation delivery is batched.
  func withObservationBatch<Result>(_ operation: () -> Result) -> Result {
    observationBatchDepth += 1
    defer {
      observationBatchDepth -= 1
      deliverSnapshotsIfPossible()
    }
    return operation()
  }

  private func deliverSnapshotsIfPossible() {
    guard !isDelivering, observationBatchDepth == 0, legacyPublicationDepth == 0 else { return }
    isDelivering = true
    defer { isDelivering = false }
    while !pendingSnapshots.isEmpty {
      let next = pendingSnapshots.removeFirst()
      notify?()
      snapshot = next
    }
  }
}
