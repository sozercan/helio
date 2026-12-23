import CoreData
import Foundation
import os

extension RedditAPI {
  func fetchAllSubs(account: RedditCredential) async -> Result<[SubredditData], RequestFailure> {
    var subs: [SubredditData] = []
    var after: String?
    repeat {
      let result: PageResult<SubredditData> = await fetchPage("\(RedditAPI.redditApiURLBase)/subreddits/mine/subscriber.json", params: FetchSubsPayload(limit: 100, after: after), account: account)
      switch result {
      case let .success(page):
        guard page.skipped == 0 else { return .failure(.unreadable) }
        subs += page.items.filter { $0.subreddit_type != "user" }
        after = page.after.flatMap { $0.isEmpty ? nil : $0 }
      case let .failure(error):
        Logger(subsystem: "com.sertacozercan.helio", category: "AccountListSync")
          .error("Failed to fetch subscriptions: \(error.logKind, privacy: .public)")
        return .failure(error)
      }
    } while after != nil
    return .success(subs)
  }

  @MainActor
  @discardableResult
  func updateSubsInCoreData(
    with subs: [ListingChild<SubredditData>],
    account: RedditCredential,
    credentialsManager: RedditCredentialsManager = .shared,
    context: NSManagedObjectContext? = nil,
  ) async -> Bool {
    guard let persistence = AccountListPersistence(account: account, credentialsManager: credentialsManager, context: context) else { return false }
    return await persistence.replaceSubscriptions(with: subs.compactMap(\.data))
  }

  @discardableResult
  func fetchSubsAndSyncCoreData(account: RedditCredential) async -> Bool {
    guard let persistence = await MainActor.run(body: { AccountListPersistence(account: account) }) else { return false }
    let snapshot = await persistence.captureSnapshot()
    guard case let .success(subs) = await fetchAllSubs(account: persistence.credential) else { return false }
    return await persistence.replaceSubscriptions(with: subs, snapshot: snapshot)
  }

  struct FetchSubsPayload: Codable {
    var limit: Int
    var after: String?
    var count = 0
    var raw_json = 1
  }
}
