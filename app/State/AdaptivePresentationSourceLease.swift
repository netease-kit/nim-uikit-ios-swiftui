// Copyright (c) 2026 NetEase. All rights reserved.

import Foundation
import NEChatUIKitSwiftUI

struct DemoSourceLeaseID: Equatable, Hashable { let rawValue: UUID }
struct DemoSourceCaptureToken: Equatable {
  let id: UUID
  let leaseID: DemoSourceLeaseID
  let hostID: UUID
  let loginGeneration: UUID
}
struct DemoSourceReceipt: Equatable {
  let id: UUID
  let intentID: UUID
  let leaseID: DemoSourceLeaseID
  let hostID: UUID
  let loginGeneration: UUID
}
enum DemoSourceDisposition: Equatable { case remain, detachAfterAdmission }
enum DemoSourceActivity { case interactive, hidden, removed }
enum DemoSourceDelivery {
  case direct
  case request(sourceURL: String?, completion: ((NEChatSwiftUIRouteResult) -> Void)?)
}
enum DemoSourceSubmissionRejection: Equatable {
  case inactive, invalidCapture, unsupportedRoute, pendingUnavailable
}
enum DemoSourceSubmission: Equatable {
  case reserved(DemoSourceReceipt)
  case rejected(DemoSourceSubmissionRejection)
}
enum DemoSourceReceiptState: Equatable {
  case reserved, queued, admitted, terminal(DemoPresentationResult)
}
struct DemoSourceReceiptSnapshot: Equatable {
  let receipt: DemoSourceReceipt
  let requestID: String?
  let state: DemoSourceReceiptState
}
enum DemoSourceReceiptEvent: Equatable {
  case admitted(DemoSourceReceipt)
  case terminal(DemoSourceReceipt, DemoPresentationResult)
}
