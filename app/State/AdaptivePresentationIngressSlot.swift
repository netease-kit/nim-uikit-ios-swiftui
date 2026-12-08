// Copyright (c) 2026 NetEase. All rights reserved.

import Foundation
import NEChatUIKitSwiftUI

/// One stable writer of a router's opt-in UI callback. Login adapters lease it.
@MainActor
final class DemoAdaptiveIngressSlot {
  let router: NEChatSwiftUIRouter
  private struct Binding {
    let token: UUID
    let loginGeneration: UUID
    let receive: (NEChatSwiftUIRouteEmission) -> Void
    var suspended = false
  }
  private var binding: Binding?
  private let diagnostic: (String) -> Void

  init?(router: NEChatSwiftUIRouter, diagnostic: @escaping (String) -> Void = { _ in }) {
    guard router.onPresentationEmission == nil else { return nil }
    self.router = router
    self.diagnostic = diagnostic
    router.onPresentationEmission = { [weak self, weak router] emission in
      guard let self else {
        if case let .request(request) = emission,
           router?.pendingRequests.contains(where: { $0.id == request.id }) == true {
          router?.complete(request.id, result: .failed("presentation-ingress-unbound"))
        }
        return
      }
      guard let binding = self.binding, !binding.suspended else {
        self.rejectUnbound(emission)
        return
      }
      binding.receive(emission)
    }
  }

  func bind(loginGeneration: UUID,
            receive: @escaping (NEChatSwiftUIRouteEmission) -> Void) -> UUID? {
    guard binding == nil else { return nil }
    let token = UUID()
    binding = Binding(token: token, loginGeneration: loginGeneration, receive: receive)
    return token
  }

  func suspend(token: UUID) {
    guard binding?.token == token else { return }
    binding?.suspended = true
  }

  func releaseAfterRetirement(token: UUID) {
    guard binding?.token == token, binding?.suspended == true else { return }
    binding = nil
  }

  private func rejectUnbound(_ emission: NEChatSwiftUIRouteEmission) {
    switch emission {
    case let .request(request):
      guard router.pendingRequests.contains(where: { $0.id == request.id }) else { return }
      router.complete(request.id, result: .failed("presentation-ingress-unbound-or-retiring"))
    case .direct:
      diagnostic("presentation-ingress-unbound-or-retiring")
    @unknown default:
      diagnostic("unsupported-presentation-emission")
    }
  }
}
