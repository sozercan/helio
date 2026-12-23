import CoreData
import Foundation
import Testing
@testable import HelioKit

@MainActor
struct MembershipTests {
  private let fixtures = AccountListSyncAuthorizationTests()

  private func withLists(_ body: (AccountListPersistence, NSManagedObjectContext, UserCollectionsStore) async throws -> Void) async throws {
    let account = fixtures.credential()
    let context = try fixtures.context()
    let lists = try #require(AccountListPersistence(account: account, credentialsManager: RedditCredentialsManager(credentials: [account]), context: context))
    let suite = "helio.membership.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    let directory = FileManager.default.temporaryDirectory.appending(path: suite)
    defer {
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: directory)
    }
    try await body(lists, context, UserCollectionsStore(directory: directory, userDefaults: defaults))
  }

  @Test func aJoinedSubredditTogglesRedditsFavoriteAndStaysJoined() async throws {
    try await withLists { lists, _, collections in
      let data = try fixtures.subreddit("apple")
      let sub = Subreddit(data: data)
      #expect(await lists.setSubscription(true, subreddit: data))
      var sent: [Bool] = []
      for favorite in [true, false] {
        await lists.toggleFavorite(sub, collections: collections) { requested, name in
          #expect(name == "apple")
          sent.append(requested)
          return true
        }
        #expect(await lists.membership(fullname: data.name) == Membership(subscribed: true, favorite: favorite))
      }
      #expect(sent == [true, false])
      #expect(collections.likedButNotSubbed.isEmpty)
    }
  }

  @Test func aFavoriteRedditRejectsIsTakenBack() async throws {
    try await withLists { lists, _, collections in
      let data = try fixtures.subreddit("apple")
      #expect(await lists.setSubscription(true, subreddit: data))
      await lists.toggleFavorite(Subreddit(data: data), collections: collections) { _, _ in false }
      #expect(await lists.membership(fullname: data.name) == Membership(subscribed: true, favorite: false))
    }
  }

  @Test func aSubredditYouHaventJoinedIsAFavoriteOnThisDevice() async throws {
    try await withLists { lists, _, collections in
      let sub = try Subreddit(data: fixtures.subreddit("apple", subscribed: false))
      for favorite in [true, false] {
        await lists.toggleFavorite(sub, collections: collections) { _, _ in
          Issue.record("nothing to tell Reddit")
          return true
        }
        #expect(collections.isLocallyFavorited(sub) == favorite)
      }
    }
  }

  @Test func removingAFavoriteStarredBeforeJoiningClearsItsLocalStar() async throws {
    try await withLists { lists, _, collections in
      let data = try fixtures.subreddit("apple")
      let sub = Subreddit(data: data)
      collections.toggleLocalFavorite(sub)
      #expect(await lists.setSubscription(true, subreddit: data))
      await lists.toggleFavorite(sub, collections: collections) { _, _ in
        Issue.record("it was never a Reddit favorite")
        return true
      }
      #expect(!collections.isLocallyFavorited(sub))
      #expect(await lists.membership(fullname: data.name) == Membership(subscribed: true, favorite: false))
    }
  }

  @Test func theSidebarListsFavoritesFromBothPlacesOnceAndLeavesOutMultiMembers() async throws {
    try await withLists { lists, context, collections in
      let favorite = try fixtures.subreddit("Zebra", favorited: true)
      let both = try fixtures.subreddit("mac", favorited: true)
      #expect(try await lists.replaceSubscriptions(with: [favorite, both, fixtures.subreddit("plain")]))
      let member = try fixtures.subreddit("member", subscribed: false, favorited: true)
      var multi = try #require(fixtures.multis([("kept", "Kept")]).first?.data)
      multi.subreddits = [MultiSub(name: "member", data: member)]
      #expect(await lists.replaceMultis(with: [multi]))
      collections.toggleLocalFavorite(Subreddit(data: both))
      collections.toggleLocalFavorite(Subreddit(name: "Apple"))
      let account = lists.credential.id
      let listed = try context.performAndWait {
        let request = CachedSub.fetchRequest()
        request.predicate = CachedSub.joinedCommunities(credentialID: account)
        let joined = try context.fetch(request)
        #expect(Set(joined.compactMap(\.display_name)) == ["Zebra", "mac", "plain"])
        return FavoriteSubreddit.list(joined: joined, local: collections.likedButNotSubbed).map { ($0.name.name, $0.membership.subscribed) }
      }
      #expect(listed.map(\.0) == ["Apple", "mac", "Zebra"])
      #expect(listed.map(\.1) == [false, true, true])
    }
  }
}
