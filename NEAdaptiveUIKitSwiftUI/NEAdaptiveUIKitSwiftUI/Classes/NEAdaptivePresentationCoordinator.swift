// Copyright (c) 2026 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be found in
// the LICENSE file.

import Combine
import Foundation

/// A destination identity owned by the host application. The component never
/// creates chat/contact/business pages; the host maps `id` to its own View.
public struct NEAdaptiveRoute: Hashable, Identifiable {
  public enum Kind: String, Hashable {
    case page
    case chat
    case utility
  }

  public let id: String
  public let title: String
  public let sectionID: String
  public let kind: Kind

  public init(id: String, title: String, sectionID: String, kind: Kind = .page) {
    self.id = id
    self.title = title
    self.sectionID = sectionID
    self.kind = kind
  }
}

/// A page-level source lease. Register it on appear, release it on disappear;
/// async callbacks can check `isSourceCurrent` before presenting.
public struct NEAdaptiveSource: Hashable, Identifiable {
  public let id: UUID
  public let sectionID: String
  public let routeID: String

  public init(id: UUID = UUID(), sectionID: String, routeID: String) {
    self.id = id
    self.sectionID = sectionID
    self.routeID = routeID
  }
}

/// A single accepted presentation from a source. Consume it when the target
/// page is closed; it is never reused for another presentation.
public struct NEAdaptiveReceipt: Hashable, Identifiable {
  public let id: UUID
  public let sourceID: UUID
  public let sectionID: String
  public let routeID: String

  public init(id: UUID = UUID(), sourceID: UUID, sectionID: String, routeID: String) {
    self.id = id
    self.sourceID = sourceID
    self.sectionID = sectionID
    self.routeID = routeID
  }
}

/// Shared-detail presentation state for the SwiftUI adaptive host.
///
/// It is intentionally presentation-only: no SDK entity, subscription, chat
/// ViewModel, or business route is stored here. The host supplies destination
/// views by route id and owns the actual page lifecycle.
@MainActor
public final class NEAdaptivePresentationCoordinator: ObservableObject {
  @Published public private(set) var selectedSectionID: String
  @Published public private(set) var detailRoutes: [NEAdaptiveRoute]
  @Published public private(set) var returnSectionID: String?

  private var activeSources: [UUID: NEAdaptiveSource] = [:]
  private var receipts: [UUID: NEAdaptiveReceipt] = [:]

  /// Section to select when a route is opened from another section, e.g.
  /// contact profile -> chat. `nil` keeps the source section.
  public let crossSectionTargetID: String?

  public init(selectedSectionID: String,
              crossSectionTargetID: String? = nil,
              detailRoutes: [NEAdaptiveRoute] = []) {
    self.selectedSectionID = selectedSectionID
    self.crossSectionTargetID = crossSectionTargetID
    self.detailRoutes = detailRoutes
    self.returnSectionID = detailRoutes.first?.sectionID
  }

  public var showsDetail: Bool { !detailRoutes.isEmpty }
  public var topRoute: NEAdaptiveRoute? { detailRoutes.last }

  /// Section switches clear the shared detail, matching the adaptive shell's
  /// "section root has no stale detail" contract.
  public func selectSection(_ sectionID: String) {
    guard sectionID != selectedSectionID else { return }
    selectedSectionID = sectionID
    detailRoutes = []
    returnSectionID = nil
    activeSources.removeAll()
    receipts.removeAll()
  }

  /// Open a page in the shared detail column. `switchToCrossSection` only has
  /// an effect when `crossSectionTargetID` is configured.
  public func open(_ route: NEAdaptiveRoute, switchToCrossSection: Bool = false) {
    if detailRoutes.last?.id == route.id { return }
    detailRoutes.append(route)
    if switchToCrossSection, let target = crossSectionTargetID,
       target != selectedSectionID {
      selectedSectionID = target
      returnSectionID = target
    } else if returnSectionID == nil {
      returnSectionID = route.sectionID
    }
  }

  public func openChat(id: String, title: String, from sectionID: String,
                       switchToCrossSection: Bool = true) {
    open(NEAdaptiveRoute(id: id, title: title, sectionID: sectionID, kind: .chat),
         switchToCrossSection: switchToCrossSection)
  }

  public func openUtility(id: String, title: String, from sectionID: String) {
    open(NEAdaptiveRoute(id: id, title: title, sectionID: sectionID, kind: .utility))
  }

  public func openSectionChild(id: String, title: String, from sectionID: String) {
    open(NEAdaptiveRoute(id: id, title: title, sectionID: sectionID, kind: .page))
  }

  /// NavigationStack writes back its path here. An empty path restores the
  /// return section; nested pops keep the current detail.
  public func setDetailRoutes(_ routes: [NEAdaptiveRoute]) {
    detailRoutes = routes
    if routes.isEmpty {
      if let returnSectionID {
        selectedSectionID = returnSectionID
      }
      self.returnSectionID = nil
    }
  }

  @discardableResult
  public func registerSource(sectionID: String, routeID: String) -> NEAdaptiveSource {
    let source = NEAdaptiveSource(sectionID: sectionID, routeID: routeID)
    activeSources[source.id] = source
    return source
  }

  public func releaseSource(_ source: NEAdaptiveSource) {
    activeSources.removeValue(forKey: source.id)
    receipts = receipts.filter { $0.value.sourceID != source.id }
  }

  public func isSourceCurrent(_ source: NEAdaptiveSource) -> Bool {
    activeSources[source.id] == source
  }

  public func isReceiptCurrent(_ receipt: NEAdaptiveReceipt) -> Bool {
    receipts[receipt.id] == receipt
  }

  @discardableResult
  public func consumeReceipt(_ receipt: NEAdaptiveReceipt) -> Bool {
    receipts.removeValue(forKey: receipt.id) != nil
  }

  /// Single-shot source capture used by the source-aware open overloads.
  private func capture(_ source: NEAdaptiveSource) -> NEAdaptiveSource? {
    guard activeSources[source.id] == source else { return nil }
    activeSources.removeValue(forKey: source.id)
    return source
  }

  @discardableResult
  public func openChat(id: String, title: String, from source: NEAdaptiveSource,
                       switchToCrossSection: Bool = true) -> NEAdaptiveReceipt? {
    guard let captured = capture(source) else { return nil }
    openChat(id: id, title: title, from: captured.sectionID,
             switchToCrossSection: switchToCrossSection)
    let receipt = NEAdaptiveReceipt(sourceID: captured.id,
                                    sectionID: captured.sectionID, routeID: id)
    receipts[receipt.id] = receipt
    return receipt
  }

  @discardableResult
  public func openUtility(id: String, title: String, from source: NEAdaptiveSource) -> NEAdaptiveReceipt? {
    guard let captured = capture(source) else { return nil }
    openUtility(id: id, title: title, from: captured.sectionID)
    let receipt = NEAdaptiveReceipt(sourceID: captured.id,
                                    sectionID: captured.sectionID, routeID: id)
    receipts[receipt.id] = receipt
    return receipt
  }

  @discardableResult
  public func openSectionChild(id: String, title: String, from source: NEAdaptiveSource) -> NEAdaptiveReceipt? {
    guard let captured = capture(source) else { return nil }
    openSectionChild(id: id, title: title, from: captured.sectionID)
    let receipt = NEAdaptiveReceipt(sourceID: captured.id,
                                    sectionID: captured.sectionID, routeID: id)
    receipts[receipt.id] = receipt
    return receipt
  }

  @discardableResult
  public func closeTop() -> Bool {
    guard !detailRoutes.isEmpty else { return false }
    let origin = returnSectionID
    detailRoutes.removeLast()
    if detailRoutes.isEmpty {
      if let origin {
        selectedSectionID = origin
      }
      returnSectionID = nil
    }
    return true
  }

  public func closeAll() {
    detailRoutes = []
    if let returnSectionID {
      selectedSectionID = returnSectionID
    }
    returnSectionID = nil
    receipts.removeAll()
  }
}
