// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import Foundation
import NEChatKit

public struct NEChatSwiftUIRouteRequest: Identifiable, Equatable {
  public var id: String
  public var route: NEChatSwiftUIRoute
  public var sourceURL: String?
  public var createdAt: TimeInterval
  /// Opaque UI source occurrence. The router does not infer an account or section.
  public var presentationOriginID: UUID?

  public init(id: String = UUID().uuidString,
              route: NEChatSwiftUIRoute,
              sourceURL: String? = nil,
              createdAt: TimeInterval = Date().timeIntervalSince1970) {
    self.init(id: id, route: route, sourceURL: sourceURL, createdAt: createdAt,
              presentationOriginID: nil)
  }

  public init(id: String = UUID().uuidString,
              route: NEChatSwiftUIRoute,
              sourceURL: String? = nil,
              createdAt: TimeInterval = Date().timeIntervalSince1970,
              presentationOriginID: UUID?) {
    self.id = id
    self.route = route
    self.sourceURL = sourceURL
    self.createdAt = createdAt
    self.presentationOriginID = presentationOriginID
  }
}

/// One presentation event per router entry, independent of the legacy callbacks.
/// SDK payloads stay in the synchronous UI call; this value is not Sendable.
public enum NEChatSwiftUIRouteEmission {
  case direct(id: UUID, route: NEChatSwiftUIRoute, presentationOriginID: UUID?)
  case request(NEChatSwiftUIRouteRequest)
}

public enum NEChatSwiftUIRouteResult: Equatable {
  case handled
  case cancelled
  case failed(String)
  case value(String)
}

public struct NEChatSwiftUIRouteDiagnostic: Identifiable, Equatable {
  public var id: String
  public var routeId: String?
  public var sourceURL: String?
  public var reason: String
  public var createdAt: TimeInterval

  public init(id: String = UUID().uuidString,
              routeId: String? = nil,
              sourceURL: String? = nil,
              reason: String,
              createdAt: TimeInterval = Date().timeIntervalSince1970) {
    self.id = id
    self.routeId = routeId
    self.sourceURL = sourceURL
    self.reason = reason
    self.createdAt = createdAt
  }
}

public final class NEChatSwiftUIRouter {
  public var onRoute: ((NEChatSwiftUIRoute) -> Void)?
  public var onRouteRequest: ((NEChatSwiftUIRouteRequest) -> Void)?
  public var onDiagnostic: ((NEChatSwiftUIRouteDiagnostic) -> Void)?
  /// Opt-in synchronous UI observer. With an observer installed, callers must
  /// submit on the main actor. Legacy callbacks retain their original domain.
  /// Each entry captures its observer before invoking legacy callbacks; changing
  /// this property during a callback affects subsequent entries only.
  public var onPresentationEmission: (@MainActor (NEChatSwiftUIRouteEmission) -> Void)?
  public private(set) var isLegacyRouteRegistered = false
  public private(set) var pendingRequests = [NEChatSwiftUIRouteRequest]()
  public private(set) var diagnostics = [NEChatSwiftUIRouteDiagnostic]()

  private var completions = [String: (NEChatSwiftUIRouteResult) -> Void]()

  public init(onRoute: ((NEChatSwiftUIRoute) -> Void)? = nil,
              onRouteRequest: ((NEChatSwiftUIRouteRequest) -> Void)? = nil,
              onDiagnostic: ((NEChatSwiftUIRouteDiagnostic) -> Void)? = nil) {
    self.onRoute = onRoute
    self.onRouteRequest = onRouteRequest
    self.onDiagnostic = onDiagnostic
  }

  public func handle(_ route: NEChatSwiftUIRoute) {
    handle(route, presentationOriginID: nil)
  }

  public func handle(_ route: NEChatSwiftUIRoute, presentationOriginID: UUID?) {
    let observer = onPresentationEmission
    let emission = NEChatSwiftUIRouteEmission.direct(
      id: UUID(), route: route, presentationOriginID: presentationOriginID
    )
    onRoute?(route)
    emitPresentation(emission, to: observer)
  }

  @discardableResult
  public func enqueue(_ route: NEChatSwiftUIRoute,
                      sourceURL: String? = nil,
                      completion: ((NEChatSwiftUIRouteResult) -> Void)? = nil) -> NEChatSwiftUIRouteRequest {
    enqueue(route, sourceURL: sourceURL, presentationOriginID: nil, completion: completion)
  }

  @discardableResult
  public func enqueue(_ route: NEChatSwiftUIRoute,
                      sourceURL: String? = nil,
                      presentationOriginID: UUID?,
                      completion: ((NEChatSwiftUIRouteResult) -> Void)? = nil) -> NEChatSwiftUIRouteRequest {
    let observer = onPresentationEmission
    let request = NEChatSwiftUIRouteRequest(
      route: route, sourceURL: sourceURL, presentationOriginID: presentationOriginID
    )
    pendingRequests.append(request)
    completions[request.id] = completion
    onRoute?(route)
    onRouteRequest?(request)
    recordDiagnosticIfNeeded(for: request)
    emitPresentation(.request(request), to: observer)
    return request
  }

  @discardableResult
  public func handle(url: String, parameters: [String: Any]? = nil) -> NEChatSwiftUIRoute {
    handle(url: url, parameters: parameters, presentationOriginID: nil)
  }

  @discardableResult
  public func handle(url: String,
                     parameters: [String: Any]? = nil,
                     presentationOriginID: UUID?) -> NEChatSwiftUIRoute {
    let route = NEChatSwiftUIRoutePayloadAdapter.route(for: url, parameters: parameters)
    handle(route, presentationOriginID: presentationOriginID)
    if case let .unsupported(_, reason) = route {
      recordDiagnostic(routeId: route.id, sourceURL: url, reason: reason)
    }
    return route
  }

  @discardableResult
  public func enqueue(url: String,
                      parameters: [String: Any]? = nil,
                      completion: ((NEChatSwiftUIRouteResult) -> Void)? = nil) -> NEChatSwiftUIRouteRequest {
    enqueue(url: url, parameters: parameters, presentationOriginID: nil, completion: completion)
  }

  @discardableResult
  public func enqueue(url: String,
                      parameters: [String: Any]? = nil,
                      presentationOriginID: UUID?,
                      completion: ((NEChatSwiftUIRouteResult) -> Void)? = nil) -> NEChatSwiftUIRouteRequest {
    let route = NEChatSwiftUIRoutePayloadAdapter.route(for: url, parameters: parameters)
    return enqueue(route, sourceURL: url, presentationOriginID: presentationOriginID,
                   completion: completion)
  }

  public func complete(_ requestId: String,
                       result: NEChatSwiftUIRouteResult = .handled) {
    let sourceURL = pendingRequests.first { $0.id == requestId }?.sourceURL
    pendingRequests.removeAll { $0.id == requestId }
    let completion = completions.removeValue(forKey: requestId)
    completion?(result)
    if case let .failed(reason) = result {
      recordDiagnostic(routeId: requestId, sourceURL: sourceURL, reason: reason)
    }
  }

  public func cancel(_ requestId: String) {
    complete(requestId, result: .cancelled)
  }

  public func clearPending(result: NEChatSwiftUIRouteResult = .cancelled) {
    let requestIds = pendingRequests.map(\.id)
    pendingRequests.removeAll()
    requestIds.forEach { requestId in
      let completion = completions.removeValue(forKey: requestId)
      completion?(result)
      if case let .failed(reason) = result {
        recordDiagnostic(routeId: requestId, sourceURL: nil, reason: reason)
      }
    }
  }

  public func clearDiagnostics() {
    diagnostics.removeAll()
  }

  @discardableResult
  public func registerLegacyRoutes() -> Bool {
    guard !isLegacyRouteRegistered else {
      return false
    }

    isLegacyRouteRegistered = true
    NEChatSwiftUIRoutePayloadAdapter.supportedPatterns.forEach { pattern in
      Router.shared.register(pattern) { [weak self] params in
        self?.enqueue(url: pattern, parameters: params)
      }
    }
    return true
  }

  private func emitPresentation(
    _ emission: NEChatSwiftUIRouteEmission,
    to observer: (@MainActor (NEChatSwiftUIRouteEmission) -> Void)?
  ) {
    guard let observer else { return }
    guard Thread.isMainThread else {
      let reason = "Presentation routing requires the main actor"
      switch emission {
      case let .direct(_, route, _):
        recordDiagnostic(routeId: route.id, sourceURL: nil, reason: reason)
      case let .request(request):
        // A legacy callback may already have completed or cancelled this entry.
        guard pendingRequests.contains(where: { $0.id == request.id }) else { return }
        complete(request.id, result: .failed(reason))
      }
      return
    }
    MainActor.assumeIsolated {
      observer(emission)
    }
  }

  private func recordDiagnosticIfNeeded(for request: NEChatSwiftUIRouteRequest) {
    if case let .unsupported(url, reason) = request.route {
      recordDiagnostic(
        routeId: request.id,
        sourceURL: request.sourceURL ?? url,
        reason: reason
      )
    }
  }

  private func recordDiagnostic(routeId: String?,
                                sourceURL: String?,
                                reason: String) {
    let diagnostic = NEChatSwiftUIRouteDiagnostic(
      routeId: routeId,
      sourceURL: sourceURL,
      reason: reason
    )
    diagnostics.append(diagnostic)
    NEChatSwiftUILogger.log("route diagnostic reason=\(reason), url=\(sourceURL ?? "")")
    onDiagnostic?(diagnostic)
  }
}
