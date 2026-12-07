// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

import Combine
import Foundation
import NEChatKit
import NEBaseUIKitSwiftUI
import NIMSDK

@MainActor
public final class BotSubSessionListViewModel: ObservableObject {
  @Published public private(set) var phase: NEChatKitLoadPhase = .idle
  @Published public private(set) var rows: [BotSubSessionRowState] = []
  @Published public var query = ""
  @Published public var toast: ChatToastState?
  @Published public var renameState: BotSubSessionRenameState?
  @Published public var deleteState: BotSubSessionDeleteState?

  public let context: ChatSessionContext
  public let config: ChatSwiftUIConfig

  private let topicRepo: TopicRepo
  private let chatRepo: ChatRepo
  private let conversationRepo: ConversationRepo
  private let localConversationRepo: LocalConversationRepo
  private let networkOperationGuard: () -> Bool
  private let listenerBag = NEChatKitListenerBag()
  private var isListening = false
  private var allRows: [BotSubSessionRowState] = []
  private var loadGeneration = 0
  private var lastCreateActionTime: TimeInterval = 0
  private let pageLimit = 100
  private let summaryLength = 30
  // UI continuation identity only; original rename/delete states own requests.
  private var windowDialogContinuationEpoch = UUID()

  public init(context: ChatSessionContext,
              config: ChatSwiftUIConfig = ChatSwiftUIConfig(),
              topicRepo: TopicRepo = .shared,
              chatRepo: ChatRepo = .shared,
              conversationRepo: ConversationRepo = .shared,
              localConversationRepo: LocalConversationRepo = .shared,
              networkOperationGuard: @escaping () -> Bool = { true }) {
    self.context = context
    self.config = config
    self.topicRepo = topicRepo
    self.chatRepo = chatRepo
    self.conversationRepo = conversationRepo
    self.localConversationRepo = localConversationRepo
    self.networkOperationGuard = networkOperationGuard
  }

  deinit {
    listenerBag.cancelAll()
  }

  public var title: String {
    context.title ??
      context.sessionName ??
      context.sessionId ??
      context.conversationId
  }

  public var shouldShowSearchEmpty: Bool {
    phase == .empty && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  public func onAppear() {
    attachListeners()
    guard allRows.isEmpty else {
      return
    }
    load(reset: true)
  }

  public func onDisappear() {
    topicRepo.swiftUIMarkBotSubSessionsRead(conversationId: context.conversationId) { _ in }
  }

  public func load(reset: Bool = true) {
    if reset {
      phase = rows.isEmpty ? .loading : .refreshing
    } else if rows.isEmpty {
      phase = .loading
    }

    let generation = nextLoadGeneration()
    topicRepo.swiftUIBotSubSessionRows(
      conversationId: context.conversationId,
      keyword: "",
      pageLimit: pageLimit,
      summaryLength: summaryLength,
      localizer: { key, value in NEChatUIKitSwiftUIBundle.localized(key, value: value) }
    ) { [weak self] rows, error in
      Task { @MainActor in
        guard let self, self.loadGeneration == generation else {
          return
        }
        self.applyLoadResult(rows: rows, error: error)
      }
    }
  }

  public func updateQuery(_ value: String) {
    query = value
    applyFilter()
  }

  public func routeForCreate() -> NEChatSwiftUIRoute? {
    let now = Date().timeIntervalSince1970
    guard now - lastCreateActionTime >= 0.5 else {
      return nil
    }
    lastCreateActionTime = now

    guard networkOperationGuard() else {
      toast = ChatToastState(
        message: NEChatUIKitSwiftUIBundle.localized("bot_sub_session_offline_create", value: "You are offline. Cannot create a conversation now"),
        style: .warning
      )
      return nil
    }

    return .botSubSessionChat(chatContext(topic: nil))
  }

  public func routeForTopic(_ row: BotSubSessionRowState) -> NEChatSwiftUIRoute {
    .botSubSessionChat(chatContext(topic: row.topic))
  }

  public func routeForSetting() -> NEChatSwiftUIRoute {
    .userSetting(context)
  }

  public func beginRename(row: BotSubSessionRowState) {
    windowDialogContinuationEpoch = UUID()
    renameState = BotSubSessionRenameState(row: row, name: row.title)
  }

  @discardableResult
  func beginWindowRename(row: BotSubSessionRowState, actionIsCurrent: @MainActor () -> Bool) -> Bool {
    beginWindowDialog(row: row, kind: .rename, actionIsCurrent: actionIsCurrent)
  }

  @discardableResult
  func beginWindowDelete(row: BotSubSessionRowState, actionIsCurrent: @MainActor () -> Bool) -> Bool {
    beginWindowDialog(row: row, kind: .delete, actionIsCurrent: actionIsCurrent)
  }

  private enum WindowDialogOpening { case rename, delete }

  private func beginWindowDialog(row: BotSubSessionRowState, kind: WindowDialogOpening,
                                 actionIsCurrent: @MainActor () -> Bool) -> Bool {
    guard actionIsCurrent(), renameState == nil, deleteState == nil else { return false }
    switch kind {
    case .rename: beginRename(row: row)
    case .delete: beginDelete(row: row)
    }
    return true
  }

  public func updateRenameName(_ value: String) {
    setRenameName(value, windowOrigin: nil)
  }

  private func setRenameName(_ value: String, windowOrigin: ChatToastOrigin?) {
    if let windowOrigin {
      guard renameState?.presentationOccurrenceID == windowOrigin.dialogOccurrenceID,
            windowDialogContinuationEpoch == windowOrigin.continuationEpoch,
            value.count <= 20 else { return }
      renameState?.name = value
    } else {
      renameState?.name = NECommonTextLimit.limitedUTF16(value, limit: 20)
    }
    renameState?.error = nil
  }

  func updateWindowRenameName(_ value: String, origin: ChatToastOrigin) {
    setRenameName(value, windowOrigin: origin)
  }

  public func cancelRename() {
    windowDialogContinuationEpoch = UUID()
    renameState = nil
  }

  public func submitRename() {
    performRename(windowUI: nil, actionIsCurrent: { true })
  }

  func submitWindowRename(_ windowUI: BotSubSessionWindowRequestUI,
                          actionIsCurrent: @MainActor () -> Bool) {
    performRename(windowUI: windowUI, actionIsCurrent: actionIsCurrent)
  }

  private func performRename(windowUI: BotSubSessionWindowRequestUI?,
                             actionIsCurrent: @MainActor () -> Bool) {
    guard var state = renameState else { return }
    if let windowUI {
      guard matchesWindowRename(windowUI), actionIsCurrent() else { return }
    }
    let name = state.name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else {
      if let windowUI {
        publishWindowToast(BotSubSessionWindowUIStrings.emptyName, style: .warning,
          ui: windowUI, isCurrentSource: actionIsCurrent)
      } else {
        state.error = NEChatUIKitSwiftUIBundle.localized("bot_sub_session_input_name", value: "Please enter a name")
        renameState = state
      }
      return
    }
    // Only the new owned UI path prevents repeated commits. Legacy remains unchanged.
    if windowUI != nil, state.isSaving { return }
    guard networkOperationGuard() else {
      if let windowUI {
        publishWindowToast(BotSubSessionWindowUIStrings.networkError, style: .warning,
          ui: windowUI, isCurrentSource: actionIsCurrent)
      } else {
        let message = NEChatUIKitSwiftUIBundle.localized(
          "bot_sub_session_network_error", value: "Network error. Please check your network settings")
        state.error = message
        renameState = state
        toast = ChatToastState(message: message, style: .warning)
      }
      return
    }
    if let windowUI {
      guard matchesWindowRename(windowUI), actionIsCurrent() else { return }
    }
    state.name = name
    state.isSaving = true
    renameState = state
    topicRepo.swiftUIUpdateBotSubSessionName(topic: state.row.topic, name: name) { [weak self] _, error in
      Task { @MainActor in
        guard let self else { return }
        if let error {
          if let windowUI {
            guard self.renameState?.presentationOccurrenceID == windowUI.origin.dialogOccurrenceID,
                  self.windowDialogContinuationEpoch == windowUI.origin.continuationEpoch else { return }
            self.renameState?.isSaving = false
            if self.isCurrentWindowRename(windowUI) {
              self.publishWindowToast(BotSubSessionWindowUIStrings.renameFailed, style: .error, ui: windowUI)
            }
          } else {
            self.renameState?.isSaving = false
            self.renameState?.error = NEChatErrorMessageMapper.message(
              for: error, fallbackKey: "bot_sub_session_rename_failed",
              fallbackValue: "Failed to rename. Please try again")
          }
          return
        }
        if let windowUI {
          if self.renameState?.presentationOccurrenceID == windowUI.origin.dialogOccurrenceID,
             self.windowDialogContinuationEpoch == windowUI.origin.continuationEpoch {
            self.renameState?.isSaving = false
          }
          if self.isCurrentWindowRename(windowUI) {
            self.cancelWindowRename(origin: windowUI.origin)
          }
        } else {
          self.renameState = nil
          self.toast = ChatToastState(
            message: NEChatUIKitSwiftUIBundle.localized("bot_sub_session_rename_success", value: "Renamed"),
            style: .success)
        }
        self.load(reset: false)
      }
    }
  }

  public func beginDelete(row: BotSubSessionRowState) {
    windowDialogContinuationEpoch = UUID()
    deleteState = BotSubSessionDeleteState(row: row)
  }

  public func cancelDelete() {
    windowDialogContinuationEpoch = UUID()
    deleteState = nil
  }

  public func confirmDelete() {
    performDelete(windowUI: nil, actionIsCurrent: { true })
  }

  func confirmWindowDelete(_ windowUI: BotSubSessionWindowRequestUI,
                           actionIsCurrent: @MainActor () -> Bool) {
    performDelete(windowUI: windowUI, actionIsCurrent: actionIsCurrent)
  }

  private func performDelete(windowUI: BotSubSessionWindowRequestUI?,
                             actionIsCurrent: @MainActor () -> Bool) {
    guard var state = deleteState else { return }
    if let windowUI {
      guard state.presentationOccurrenceID == windowUI.origin.dialogOccurrenceID,
            windowDialogContinuationEpoch == windowUI.origin.continuationEpoch,
            actionIsCurrent() else { return }
      // Commit withdraws only this UI request; the original epoch continues to the result.
      consumeWindowToast(origin: windowUI.origin)
      deleteState = nil
    } else {
      state.isDeleting = true
      deleteState = state
    }
    topicRepo.swiftUIRemoveBotSubSession(topic: state.row.topic) { [weak self] error in
      Task { @MainActor in
        guard let self else { return }
        if let error {
          if let windowUI {
            if self.isCurrentWindowContinuation(windowUI) {
              self.publishWindowToast(BotSubSessionWindowUIStrings.deleteFailed, style: .error, ui: windowUI)
            }
          } else {
            self.deleteState?.isDeleting = false
            self.toast = NEChatErrorMessageMapper.toast(
              for: error, fallbackKey: "bot_sub_session_delete_failed",
              fallbackValue: "Failed to delete. Please try again")
          }
          return
        }
        self.allRows.removeAll { $0.id == state.row.id }
        self.applyFilter()
        if windowUI == nil {
          self.deleteState = nil
          self.toast = ChatToastState(
            message: NEChatUIKitSwiftUIBundle.localized("bot_sub_session_delete_success", value: "Deleted"),
            style: .success)
        }
        self.load(reset: false)
      }
    }
  }

  func windowDialogOrigin(occurrenceID: UUID, sourceOccurrenceID: UUID) -> ChatToastOrigin? {
    guard renameState?.presentationOccurrenceID == occurrenceID ||
      deleteState?.presentationOccurrenceID == occurrenceID else { return nil }
    return .init(dialogOccurrenceID: occurrenceID, sourceOccurrenceID: sourceOccurrenceID,
      continuationEpoch: windowDialogContinuationEpoch)
  }

  func isCurrentWindowToast(_ toast: ChatToastState, sourceOccurrenceID: UUID) -> Bool {
    guard let target = toast.presentationTarget,
          target.origin.sourceOccurrenceID == sourceOccurrenceID,
          target.origin.continuationEpoch == windowDialogContinuationEpoch else { return false }
    switch target {
    case .window:
      return renameState?.presentationOccurrenceID == target.origin.dialogOccurrenceID
    case let .sourceCenter(_, endsRenameFocus):
      return !endsRenameFocus || renameState?.presentationOccurrenceID == target.origin.dialogOccurrenceID
    }
  }

  func cancelWindowRename(origin: ChatToastOrigin) {
    guard renameState?.presentationOccurrenceID == origin.dialogOccurrenceID,
          windowDialogContinuationEpoch == origin.continuationEpoch else { return }
    consumeWindowToast(origin: origin)
    cancelRename()
  }

  func cancelWindowDelete(origin: ChatToastOrigin) {
    guard deleteState?.presentationOccurrenceID == origin.dialogOccurrenceID,
          windowDialogContinuationEpoch == origin.continuationEpoch else { return }
    consumeWindowToast(origin: origin)
    cancelDelete()
  }

  /// Called only by the original owned List lifecycle hide, including before a modal mounts.
  func withdrawWindowDialogRequests() {
    if let toast, toast.presentationTarget?.origin.continuationEpoch == windowDialogContinuationEpoch {
      consumeToast(toast)
    }
    windowDialogContinuationEpoch = UUID()
    renameState = nil
    deleteState = nil
  }

  private func consumeWindowToast(origin: ChatToastOrigin) {
    guard let toast, toast.presentationTarget?.origin == origin else { return }
    consumeToast(toast)
  }

  private func isCurrentWindowContinuation(_ ui: BotSubSessionWindowRequestUI) -> Bool {
    windowDialogContinuationEpoch == ui.origin.continuationEpoch && ui.isCurrentSource()
  }

  private func matchesWindowRename(_ ui: BotSubSessionWindowRequestUI) -> Bool {
    renameState?.presentationOccurrenceID == ui.origin.dialogOccurrenceID &&
      windowDialogContinuationEpoch == ui.origin.continuationEpoch
  }

  private func isCurrentWindowRename(_ ui: BotSubSessionWindowRequestUI) -> Bool {
    matchesWindowRename(ui) && ui.isCurrentSource()
  }

  private func publishWindowToast(_ message: String, style: ChatToastState.Style,
                                  ui: BotSubSessionWindowRequestUI) {
    publishWindowToast(message, style: style, ui: ui, isCurrentSource: ui.isCurrentSource)
  }

  private func publishWindowToast(_ message: String, style: ChatToastState.Style,
                                  ui: BotSubSessionWindowRequestUI,
                                  isCurrentSource: @MainActor () -> Bool) {
    guard windowDialogContinuationEpoch == ui.origin.continuationEpoch, isCurrentSource() else { return }
    var value = ChatToastState(message: message, style: style)
    value.presentationTarget = ui.toastTarget
    toast = value
  }

  public func consumeToast(_ toast: ChatToastState) {
    guard self.toast?.id == toast.id else {
      return
    }
    self.toast = nil
  }

  public func showCurrentTopicRemovedToast() {
    toast = ChatToastState(
      message: NEChatUIKitSwiftUIBundle.localized(
        "bot_sub_session_removed",
        value: "The current topic has been deleted."
      ),
      style: .warning
    )
  }

  public func allowsNetworkOperation() -> Bool {
    networkOperationGuard()
  }

  private func attachListeners() {
    guard !isListening else {
      return
    }
    isListening = true

    topicRepo.addTopicEventListener(
      NETopicEvent(
        topicAdded: { [weak self] topic in
          Task { @MainActor in
            self?.handleTopicAdded(topic)
          }
        },
        topicsRemoved: { [weak self] topics in
          Task { @MainActor in
            self?.handleTopicsRemoved(topics)
          }
        },
        topicUpdated: { [weak self] topic in
          Task { @MainActor in
            self?.handleTopicUpdated(topic)
          }
        }
      )
    ).store(in: listenerBag)

    chatRepo.addChatEventListener(
      NEChatEvent(
        receiveMessages: { [weak self] messages in
          Task { @MainActor in
            self?.handleReceivedMessages(messages)
          }
        },
        messageRevokeNotifications: { [weak self] notifications in
          Task { @MainActor in
            self?.handleRevokeNotifications(notifications)
          }
        }
      )
    ).store(in: listenerBag)

    conversationRepo.addConversationEventListener(
      NEConversationEvent(
        conversationReadTimeUpdated: { [weak self] conversationId, _ in
          Task { @MainActor in
            self?.handleConversationReadTimeUpdated(conversationId)
          }
        }
      )
    ).store(in: listenerBag)

    localConversationRepo.addLocalConversationEventListener(
      NELocalConversationEvent(
        conversationReadTimeUpdated: { [weak self] conversationId, _ in
          Task { @MainActor in
            self?.handleConversationReadTimeUpdated(conversationId)
          }
        }
      )
    ).store(in: listenerBag)
  }

  private func handleTopicAdded(_ topic: V2NIMTopic) {
    guard topic.conversationId == context.conversationId else {
      return
    }
    load(reset: false)
  }

  private func handleTopicsRemoved(_ topics: [V2NIMTopicRefer]) {
    let removedTopicIds = Set(
      topics
        .filter { $0.conversationId == context.conversationId }
        .map(\.topicId)
    )
    guard !removedTopicIds.isEmpty else {
      return
    }

    rows.removeAll { row in
      removedTopicIds.contains(row.topic.topicId)
    }
    allRows.removeAll { row in
      removedTopicIds.contains(row.topic.topicId)
    }
    phase = rows.isEmpty ? .empty : .loaded
  }

  private func handleTopicUpdated(_ topic: V2NIMTopic) {
    guard topic.conversationId == context.conversationId else {
      return
    }
    load(reset: false)
  }

  private func handleReceivedMessages(_ messages: [V2NIMMessage]) {
    let topicIds = topicIdsForCurrentRows(from: messages)
    guard !topicIds.isEmpty else {
      return
    }
    refreshRows(topicIds: topicIds, refreshUnread: true)
  }

  private func handleRevokeNotifications(_ notifications: [V2NIMMessageRevokeNotification]) {
    let refers = notifications.compactMap { notification -> V2NIMMessageRefer? in
      guard let refer = notification.messageRefer,
            refer.conversationId == context.conversationId else {
        return nil
      }
      return refer
    }
    guard !refers.isEmpty else {
      return
    }

    chatRepo.getMessageListByRefers(refers) { [weak self] messages, _ in
      Task { @MainActor in
        guard let self else {
          return
        }
        let topicIds = self.topicIdsForCurrentRows(from: messages ?? [])
        self.refreshRows(topicIds: topicIds, refreshUnread: false)
      }
    }
  }

  private func handleConversationReadTimeUpdated(_ conversationId: String) {
    guard conversationId == context.conversationId else {
      return
    }
    refreshUnreadState()
  }

  private func topicIdsForCurrentRows(from messages: [V2NIMMessage]) -> Set<UInt64> {
    let currentIds = Set(allRows.map { $0.topic.topicId })
    return Set(messages.compactMap { message -> UInt64? in
      guard message.conversationId == context.conversationId,
            let topicId = message.topicRefer?.topicId,
            currentIds.contains(topicId) else {
        return nil
      }
      return topicId
    })
  }

  private func refreshRows(topicIds: Set<UInt64>, refreshUnread: Bool) {
    guard !topicIds.isEmpty else {
      return
    }
    let shouldShowRefreshing = rows.isEmpty
    if refreshUnread || shouldShowRefreshing {
      load(reset: shouldShowRefreshing)
      return
    }
    load(reset: false)
  }

  private func refreshUnreadState() {
    topicRepo.swiftUILoadBotSubSessionReadTime(conversationId: context.conversationId) { [weak self] readTime, _ in
      Task { @MainActor in
        guard let self else {
          return
        }
        self.updateUnreadState(readTime: readTime)
      }
    }
  }

  private func updateUnreadState(readTime: TimeInterval) {
    let updated = allRows.map { row -> BotSubSessionRowState in
      let summary = row.botSubSessionSummary
      var next = row
      next.hasUnread = topicRepo.swiftUIBotSubSessionHasUnread(summary: summary, conversationReadTime: readTime)
      return next
    }
    allRows = updated.sorted { left, right in
      topicRepo.swiftUIBotSubSessionSortTime(
        topic: left.topic,
        summary: left.botSubSessionSummary
      ) > topicRepo.swiftUIBotSubSessionSortTime(
        topic: right.topic,
        summary: right.botSubSessionSummary
      )
    }
    applyFilter()
  }

  private func applyLoadResult(rows: [NEBotSubSessionRow], error: NSError?) {
    if let error {
      // A refresh failure must not hide topics that were already loaded. Keep
      // the cached rows interactive and expose the failure through the toast;
      // only an initial load without cached data should use the full error
      // state.
      if allRows.isEmpty {
        phase = .failed(
          NEChatErrorMessageMapper.errorState(
            for: error,
            fallbackKey: "bot_sub_session_load_failed",
            fallbackValue: "Load failed"
          )
        )
      } else {
        applyFilter()
      }
      toast = NEChatErrorMessageMapper.toast(
        for: error,
        fallbackKey: "bot_sub_session_load_failed",
        fallbackValue: "Load failed"
      )
      return
    }

    allRows = rows.map(Self.rowState)
    applyFilter()
  }

  private func chatContext(topic: V2NIMTopic?) -> ChatSessionContext {
    ChatSessionContext(
      kind: .botSubSession,
      conversationId: context.conversationId,
      title: topicTitle(topic),
      sessionId: context.sessionId,
      sessionName: context.sessionName,
      topic: topic
    )
  }

  private func topicTitle(_ topic: V2NIMTopic?) -> String {
    guard let topic else {
      return NEChatUIKitSwiftUIBundle.localized("bot_sub_session_new_conversation", value: "New conversation")
    }
    return topicRepo.swiftUITopicDisplayName(
      topic,
      fallback: NEChatUIKitSwiftUIBundle.localized("bot_sub_session_new_conversation", value: "New conversation")
    )
  }

  private func nextLoadGeneration() -> Int {
    loadGeneration += 1
    return loadGeneration
  }

  private func applyFilter() {
    let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let filteredRows: [BotSubSessionRowState]
    if keyword.isEmpty {
      filteredRows = allRows
    } else {
      filteredRows = allRows.filter { row in
        row.title.lowercased().contains(keyword)
      }
    }
    if rows != filteredRows {
      rows = filteredRows
    }
    phase = filteredRows.isEmpty ? .empty : .loaded
  }

  private static func rowState(from row: NEBotSubSessionRow) -> BotSubSessionRowState {
    BotSubSessionRowState(
      id: row.id,
      topic: row.topic,
      title: row.title,
      summary: row.summary?.text ?? "",
      updateTime: row.summary?.updateTime ?? TopicRepo.shared.swiftUINormalizedTimestamp(TimeInterval(row.topic.updateTime)),
      hasSummary: row.summary != nil,
      latestMessageFromSelf: row.summary?.latestMessageFromSelf ?? false,
      hasUnread: row.hasUnread
    )
  }
}
