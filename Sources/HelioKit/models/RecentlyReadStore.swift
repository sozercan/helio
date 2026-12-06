import Defaults
import Foundation
import os
import SwiftUI
import Synchronization

struct RecentlyReadEntry: Codable, Equatable, Hashable, Identifiable, Sendable {
  var id: String {
    postID
  }

  let postID: String
  let subreddit: String
  let title: String
  let author: String
  let readAt: Date
}

@Observable
final class RecentlyReadStore: @unchecked Sendable {
  static let shared = RecentlyReadStore()
  static let maxEntriesPerAccount = 200

  private static let logger = Logger(subsystem: "com.sertacozercan.helio", category: "RecentlyReadStore")
  private static let fileName = "recentlyRead.json"

  private struct State {
    var entries: [String: [RecentlyReadEntry]] = [:]
    var revision: UInt64 = 0
    var clearGeneration: UInt64 = 0
    var accountClearGenerations: [String: UInt64] = [:]
  }

  private actor PersistenceWriter {
    private let fileURL: URL
    private let logger: Logger

    init(fileURL: URL, logger: Logger) {
      self.fileURL = fileURL
      self.logger = logger
    }

    func write(_ snapshot: [String: [RecentlyReadEntry]]) {
      do {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(snapshot)
        try data.write(to: fileURL, options: [.atomic])
      } catch {
        logger.error("Failed to save recently read history: \(error.localizedDescription, privacy: .public)")
      }
    }
  }

  @ObservationIgnored private let fileURL: URL
  @ObservationIgnored private let lock = Mutex<State>(State())
  @ObservationIgnored private let writer: PersistenceWriter
  @ObservationIgnored private let persistContinuation: AsyncStream<[String: [RecentlyReadEntry]]>.Continuation

  var revision: UInt64 {
    access(keyPath: \.revision)
    return lock.withLock { $0.revision }
  }

  nonisolated static var defaultFileURL: URL {
    URL.applicationSupportDirectory
      .appending(path: "Helio/RecentlyRead", directoryHint: .isDirectory)
      .appending(path: fileName)
  }

  init(fileURL: URL = RecentlyReadStore.defaultFileURL) {
    self.fileURL = fileURL
    let writer = PersistenceWriter(fileURL: fileURL, logger: Self.logger)
    self.writer = writer
    let (stream, continuation) = AsyncStream.makeStream(of: [String: [RecentlyReadEntry]].self)
    self.persistContinuation = continuation
    let loaded = Self.loadFromDisk(at: fileURL)
    lock.withLock { $0.entries = loaded }
    Task.detached(priority: .utility) {
      for await snapshot in stream {
        await writer.write(snapshot)
      }
    }
  }

  deinit {
    persistContinuation.finish()
  }

  func currentClearGeneration(for accountID: UUID?) -> UInt64 {
    lock.withLock { state in
      guard let accountID else { return state.clearGeneration }
      return state.clearGeneration &+ (state.accountClearGenerations[accountID.uuidString] ?? 0)
    }
  }

  func entries(for accountID: UUID?) -> [RecentlyReadEntry] {
    _ = revision
    guard let accountID else { return [] }
    return lock.withLock { $0.entries[accountID.uuidString] ?? [] }
  }

  func record(
    postID: String,
    subreddit: String,
    title: String,
    author: String,
    accountID: UUID? = Defaults[.GeneralDefSettings].redditCredentialSelectedID,
    now: Date = Date(),
    expectedClearGeneration: UInt64? = nil,
  ) {
    guard let accountID, !postID.isEmpty, !subreddit.isEmpty else { return }
    let entry = RecentlyReadEntry(
      postID: postID,
      subreddit: subreddit,
      title: title,
      author: author,
      readAt: now,
    )
    let snapshotToPersist: [String: [RecentlyReadEntry]]? = lock.withLock { state in
      let accountKey = accountID.uuidString
      if let expectedClearGeneration {
        let currentGen = state.clearGeneration &+ (state.accountClearGenerations[accountKey] ?? 0)
        guard currentGen == expectedClearGeneration else { return nil }
      }
      var list = state.entries[accountKey] ?? []
      list.removeAll { $0.postID == postID }
      let insertIndex = list.firstIndex { $0.readAt <= entry.readAt } ?? list.endIndex
      list.insert(entry, at: insertIndex)
      if list.count > Self.maxEntriesPerAccount {
        list = Array(list.prefix(Self.maxEntriesPerAccount))
      }
      state.entries[accountKey] = list
      return state.entries
    }
    if let snapshotToPersist {
      persistContinuation.yield(snapshotToPersist)
      bumpRevision()
    }
  }

  func remove(postID: String, accountID: UUID? = Defaults[.GeneralDefSettings].redditCredentialSelectedID) {
    guard let accountID else { return }
    let snapshotToPersist: [String: [RecentlyReadEntry]]? = lock.withLock { state in
      let accountKey = accountID.uuidString
      guard var list = state.entries[accountKey] else { return nil }
      let originalCount = list.count
      list.removeAll { $0.postID == postID }
      guard list.count != originalCount else { return nil }
      state.entries[accountKey] = list
      return state.entries
    }
    if let snapshotToPersist {
      persistContinuation.yield(snapshotToPersist)
      bumpRevision()
    }
  }

  func clear(accountID: UUID?) {
    guard let accountID else { return }
    let snapshotToPersist = lock.withLock { state -> [String: [RecentlyReadEntry]] in
      let accountKey = accountID.uuidString
      state.entries.removeValue(forKey: accountKey)
      state.accountClearGenerations[accountKey, default: 0] &+= 1
      return state.entries
    }
    persistContinuation.yield(snapshotToPersist)
    bumpRevision()
  }

  func clearAll() {
    let snapshotToPersist = lock.withLock { state -> [String: [RecentlyReadEntry]] in
      state.entries.removeAll()
      state.clearGeneration &+= 1
      return state.entries
    }
    persistContinuation.yield(snapshotToPersist)
    bumpRevision()
  }

  private func bumpRevision() {
    if Thread.isMainThread {
      withMutation(keyPath: \.revision) {
        lock.withLock { $0.revision &+= 1 }
      }
    } else {
      Task { @MainActor [weak self] in
        guard let self else { return }
        self.withMutation(keyPath: \.revision) {
          self.lock.withLock { $0.revision &+= 1 }
        }
      }
    }
  }

  func flushPersistenceForTesting() async {
    let snapshot = lock.withLock { $0.entries }
    await writer.write(snapshot)
  }

  private static func loadFromDisk(at url: URL) -> [String: [RecentlyReadEntry]] {
    guard let data = try? Data(contentsOf: url),
          let decoded = try? JSONDecoder().decode([String: [RecentlyReadEntry]].self, from: data)
    else { return [:] }
    return decoded
  }
}

struct RecentlyReadView: View {
  @Environment(\.nav) private var nav
  @Environment(\.navColumn) private var navColumn
  @Environment(\.useTheme) private var theme
  @Default(.GeneralDefSettings) private var generalDefSettings
  @State private var store = RecentlyReadStore.shared

  private var accountID: UUID? {
    generalDefSettings.redditCredentialSelectedID
  }

  private var entries: [RecentlyReadEntry] {
    store.entries(for: accountID)
  }

  var body: some View {
    Group {
      if entries.isEmpty {
        ContentUnavailableView(
          "No Recently Read Posts",
          systemImage: "clock.arrow.circlepath",
          description: Text("Posts you open on this account will appear here."),
        )
      } else {
        List {
          ForEach(entries) { entry in
            Button {
              let post = Post(id: entry.postID, subID: entry.subreddit)
              nav.to(.reddit(.post(post)), from: navColumn)
            } label: {
              VStack(alignment: .leading, spacing: 4) {
                Text(entry.title.isEmpty ? "Post \(entry.postID)" : entry.title)
                  .font(.body.weight(.medium))
                  .foregroundStyle(theme.postLinks.theme.titleText.color())
                  .lineLimit(2)
                HStack(spacing: 6) {
                  Text("r/\(entry.subreddit)")
                  if !entry.author.isEmpty {
                    Text("·")
                    Text("u/\(entry.author)")
                  }
                  Text("·")
                  Text(entry.readAt, style: .relative)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
              }
              .padding(.vertical, 2)
            }
            .swipeActions {
              Button("Remove", role: .destructive) {
                store.remove(postID: entry.postID, accountID: accountID)
              }
            }
          }
        }
        .themedListBG(theme.lists.bg)
      }
    }
    .navigationTitle("Recently Read")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      if !entries.isEmpty {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Clear", role: .destructive) {
            store.clear(accountID: accountID)
          }
        }
      }
    }
  }
}
