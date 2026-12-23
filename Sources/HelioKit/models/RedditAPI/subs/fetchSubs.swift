import Alamofire
import CoreData
import Foundation
import os

extension RedditAPI {
  func fetchAllSubs(after: String? = nil, accumulatedSubs: [ListingChild<SubredditData>]? = nil, account: RedditCredential) async -> [ListingChild<SubredditData>]? {
    if let after, after.isEmpty, let accumulatedSubs {
      return accumulatedSubs
    }

    let params = FetchSubsPayload(limit: 100, after: after)

    switch await self.doRequest("\(RedditAPI.redditApiURLBase)/subreddits/mine/subscriber.json", method: .get, params: params, paramsLocation: .queryString, decodable: Listing<SubredditData>.self, account: account) {
    case let .success(data):
      if let skipped = data.data?.skippedChildren, skipped > 0 {
        return nil
      }
      var newAccumulatedSubs = accumulatedSubs ?? []
      if let fetchedSubs = data.data?.children {
        newAccumulatedSubs += fetchedSubs.filter { $0.data?.subreddit_type != "user" }
      }

      if let dataAfter = data.data?.after, !dataAfter.isEmpty {
        return await fetchAllSubs(after: dataAfter, accumulatedSubs: newAccumulatedSubs, account: account)
      } else {
        return newAccumulatedSubs
      }
    case let .failure(error):
      Logger(subsystem: "com.sertacozercan.helio", category: "AccountListSync")
        .error("Failed to fetch subscriptions: \(error.localizedDescription)")
      return nil
    }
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
    guard let fetchedSubs = await fetchAllSubs(account: persistence.credential) else { return false }
    return await persistence.replaceSubscriptions(with: fetchedSubs.compactMap(\.data), snapshot: snapshot)
  }

  struct FetchSubsPayload: Codable {
    var limit: Int
    var after: String?
    var count = 0
    var raw_json = 1
  }
}
