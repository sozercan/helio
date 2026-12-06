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

  @ObservationIgnored private let fileURL: URL
  @ObservationIgnored private let lock = Mutex<[String: [RecentlyReadEntry]]>([:])
  private(set) var revision: UInt64 = 0

  nonisolated static var defaultFileURL: URL {
    URL.applicationSupportDirectory
      .appending(path: "Helio/RecentlyRead", directoryHint: .isDirectory)
      .appending(path: fileName)
  }

  init(fileURL: URL = RecentlyReadStore.defaultFileURL) {
    self.fileURL = fileURL
    let loaded = Self.loadFromDisk(at: fileURL)
    lock.withLock { $0 = loaded }
  }

  func entries(for accountID: UUID?) -> [RecentlyReadEntry] {
    _ = revision
    guard let accountID else { return [] }
    return lock.withLock { $0[accountID.uuidString] ?? [] }
  }

  func record(
    postID: String,
    subreddit: String,
    title: String,
    author: String,
    accountID: UUID? = Defaults[.GeneralDefSettings].redditCredentialSelectedID,
    now: Date = Date(),
  ) {
    guard let accountID, !postID.isEmpty, !subreddit.isEmpty else { return }
    let entry = RecentlyReadEntry(
      postID: postID,
      subreddit: subreddit,
      title: title,
      author: author,
      readAt: now,
    )
    let snapshot: [String: [RecentlyReadEntry]] = lock.withLock { store in
      var list = store[accountID.uuidString] ?? []
      list.removeAll { $0.postID == postID }
      list.insert(entry, at: 0)
      if list.count > Self.maxEntriesPerAccount {
        list = Array(list.prefix(Self.maxEntriesPerAccount))
      }
      store[accountID.uuidString] = list
      return store
    }
    bumpRevision()
    persist(snapshot)
  }

  func remove(postID: String, accountID: UUID? = Defaults[.GeneralDefSettings].redditCredentialSelectedID) {
    guard let accountID else { return }
    let snapshot: [String: [RecentlyReadEntry]]? = lock.withLock { store in
      guard var list = store[accountID.uuidString] else { return nil }
      let originalCount = list.count
      list.removeAll { $0.postID == postID }
      guard list.count != originalCount else { return nil }
      store[accountID.uuidString] = list
      return store
    }
    guard let snapshot else { return }
    bumpRevision()
    persist(snapshot)
  }

  func clear(accountID: UUID?) {
    guard let accountID else { return }
    let snapshot: [String: [RecentlyReadEntry]] = lock.withLock { store in
      store.removeValue(forKey: accountID.uuidString)
      return store
    }
    bumpRevision()
    persist(snapshot)
  }

  func clearAll() {
    let snapshot: [String: [RecentlyReadEntry]] = lock.withLock { store in
      store.removeAll()
      return store
    }
    bumpRevision()
    persist(snapshot)
  }

  private func bumpRevision() {
    if Thread.isMainThread {
      revision &+= 1
    } else {
      Task { @MainActor [weak self] in
        self?.revision &+= 1
      }
    }
  }

  private func persist(_ snapshot: [String: [RecentlyReadEntry]]) {
    let url = fileURL
    do {
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      let data = try JSONEncoder().encode(snapshot)
      try data.write(to: url, options: [.atomic])
    } catch {
      Self.logger.error("Failed to save recently read history: \(error.localizedDescription, privacy: .public)")
    }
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
              let sub = Subreddit(id: entry.subreddit)
              let post = Post(id: entry.postID, sub: sub)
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
