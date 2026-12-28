import CoreData
import Defaults
import Foundation
import Synchronization
import Testing
@testable import HelioKit

@MainActor
struct AccountListSyncAuthorizationTests {
  func credential(_ grant: String = "placeholder-current-grant") -> RedditCredential {
    RedditCredential(apiAppID: "placeholder-client-id", refreshToken: grant, userName: "placeholder-user")
  }

  private func subscriptions(_ entries: [(String, String)]) throws -> [ListingChild<SubredditData>] {
    try entries.map { id, title in
      let json: [String: Any] = ["kind": "t5", "data": ["id": id, "name": "t5_\(id)", "url": "/r/\(id)/", "title": title, "public_description": ""]]
      return try JSONDecoder().decode(ListingChild<SubredditData>.self, from: JSONSerialization.data(withJSONObject: json))
    }
  }

  func multis(_ entries: [(String, String)]) throws -> [RedditAPI.MultiContainerResponse] {
    try entries.map { id, title in
      let json: [String: Any] = ["kind": "LabeledMulti", "data": ["name": id, "path": "/user/placeholder-user/m/\(id)", "display_name": title, "subreddits": []]]
      return try JSONDecoder().decode(RedditAPI.MultiContainerResponse.self, from: JSONSerialization.data(withJSONObject: json))
    }
  }

  static let model: NSManagedObjectModel = {
    func entity(_ name: String, type: NSManagedObject.Type, strings: [String], booleans: [String]) -> NSEntityDescription {
      let entity = NSEntityDescription()
      entity.name = name
      entity.managedObjectClassName = NSStringFromClass(type)
      entity.properties = strings.map { attribute($0, type: .stringAttributeType) }
        + booleans.map { attribute($0, type: .booleanAttributeType, defaultValue: false) }
        + [attribute("helioCredentialID", type: .UUIDAttributeType)]
      return entity
    }
    func attribute(_ name: String, type: NSAttributeType, defaultValue: Any? = nil) -> NSAttributeDescription {
      let attribute = NSAttributeDescription()
      attribute.name = name
      attribute.attributeType = type
      attribute.isOptional = true
      attribute.defaultValue = defaultValue
      return attribute
    }
    let sub = entity("CachedSub", type: CachedSub.self, strings: [
      "banner_background_color", "banner_background_image", "banner_img", "community_icon", "display_name", "header_img", "icon_img", "key_color", "name", "primary_color", "title", "url", "user_flair_background_color", "uuid",
    ], booleans: [
      "allow_galleries", "allow_images", "allow_videos", "over18", "restrict_commenting", "user_has_favorited", "user_is_banned", "user_is_moderator", "user_is_subscriber",
    ])
    sub.properties.append(attribute("subscribers", type: .doubleAttributeType, defaultValue: 0))
    let multi = entity("CachedMulti", type: CachedMulti.self, strings: ["display_name", "icon_url", "key_color", "name", "path", "uuid"], booleans: ["over_18"])
    let subreddits = NSRelationshipDescription()
    subreddits.name = "subreddits"
    subreddits.destinationEntity = sub
    subreddits.maxCount = 0
    subreddits.deleteRule = .nullifyDeleteRule
    let membership = NSRelationshipDescription()
    membership.name = "multis"
    membership.destinationEntity = multi
    membership.maxCount = 0
    membership.deleteRule = .nullifyDeleteRule
    membership.inverseRelationship = subreddits
    subreddits.inverseRelationship = membership
    sub.properties.append(membership)
    multi.properties.append(subreddits)
    let model = NSManagedObjectModel()
    model.entities = [sub, multi]
    return model
  }()

  func context() throws -> NSManagedObjectContext {
    let coordinator = NSPersistentStoreCoordinator(managedObjectModel: Self.model)
    try coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil)
    let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
    context.persistentStoreCoordinator = coordinator
    return context
  }

  func savedLists(in context: NSManagedObjectContext, account: RedditCredential) throws -> (subs: [String: String], multis: [String: String]) {
    let reader = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
    reader.persistentStoreCoordinator = context.persistentStoreCoordinator
    return try reader.performAndWait {
      let subs = CachedSub.fetchRequest()
      subs.predicate = NSPredicate(format: "helioCredentialID == %@", account.id as CVarArg)
      let multis = CachedMulti.fetchRequest()
      multis.predicate = subs.predicate
      return try (
        Dictionary(uniqueKeysWithValues: reader.fetch(subs).map { ($0.uuid ?? "", $0.title ?? "") }),
        Dictionary(uniqueKeysWithValues: reader.fetch(multis).map { ($0.uuid ?? "", $0.display_name ?? "") }),
      )
    }
  }

  @Test(arguments: [false, true])
  func sameUUIDReauthorizationRejectsStaleSubscriptionWrites(emptyResponse: Bool) async throws {
    let old = credential("placeholder-old-grant")
    var replacement = old
    replacement.replaceGrant("placeholder-replacement-grant")
    let manager = RedditCredentialsManager(credentials: [replacement])
    let context = try context()
    let api = RedditAPI()
    let latest = try subscriptions([("shared", "Replacement title"), ("new", "Replacement only")])
    let seeded = await api.updateSubsInCoreData(with: latest, account: replacement, credentialsManager: manager, context: context)
    #expect(seeded)
    let before = try savedLists(in: context, account: replacement).subs

    let stale = try subscriptions(emptyResponse ? [] : [("shared", "Stale title"), ("old", "Stale only")])
    let accepted = await api.updateSubsInCoreData(with: stale, account: old, credentialsManager: manager, context: context)
    #expect(!accepted)
    #expect(try savedLists(in: context, account: replacement).subs == before)
    #expect(!context.performAndWait { context.hasChanges })
  }

  @Test(arguments: [false, true])
  func sameUUIDReauthorizationRejectsStaleMultiWrites(emptyResponse: Bool) async throws {
    let old = credential("placeholder-old-grant")
    var replacement = old
    replacement.replaceGrant("placeholder-replacement-grant")
    let manager = RedditCredentialsManager(credentials: [replacement])
    let context = try context()
    let api = RedditAPI()
    let latest = try multis([("shared", "Replacement title"), ("new", "Replacement only")])
    let seeded = await api.updateMultisInCoreData(with: latest, account: replacement, credentialsManager: manager, context: context)
    #expect(seeded)
    let before = try savedLists(in: context, account: replacement).multis
    let stale = try multis(emptyResponse ? [] : [("shared", "Stale title"), ("old", "Stale only")])
    let accepted = await api.updateMultisInCoreData(with: stale, account: old, credentialsManager: manager, context: context)
    #expect(!accepted)
    #expect(try savedLists(in: context, account: replacement).multis == before)
    #expect(!context.performAndWait { context.hasChanges })
  }

  @Test(arguments: [false, true])
  func removedOrRevokedGrantsCannotDeleteLists(revoked: Bool) async throws {
    let old = credential()
    let context = try context()
    let api = RedditAPI()
    let original = RedditCredentialsManager(credentials: [old])
    let subsSeeded = try await api.updateSubsInCoreData(with: subscriptions([("kept", "Kept")]), account: old, credentialsManager: original, context: context)
    let multisSeeded = try await api.updateMultisInCoreData(with: multis([("kept", "Kept")]), account: old, credentialsManager: original, context: context)
    #expect(subsSeeded && multisSeeded)
    var cleared = old
    cleared.signOut()
    let manager = RedditCredentialsManager(credentials: revoked ? [cleared] : [])
    let before = try savedLists(in: context, account: old)
    let subsAccepted = await api.updateSubsInCoreData(with: [], account: old, credentialsManager: manager, context: context)
    let multisAccepted = await api.updateMultisInCoreData(with: [], account: old, credentialsManager: manager, context: context)
    #expect(!subsAccepted && !multisAccepted)
    let after = try savedLists(in: context, account: old)
    #expect(after.subs == before.subs && after.multis == before.multis)
  }

  @Test func aNonselectedCurrentGrantStillUpdatesAndDeletesListsAfterTokenRenewal() async throws {
    let selected = credential("placeholder-selected-grant")
    let captured = credential("placeholder-background-grant")
    var renewed = captured
    renewed.replaceToken(.init(token: "placeholder-renewed-access-token", expiration: 3600, lastRefresh: Date()))
    let manager = RedditCredentialsManager(credentials: [selected, renewed])
    #expect(manager.selectedCredential?.id == selected.id)
    let context = try context()
    let api = RedditAPI()
    for account in [selected, captured] {
      let subsSeeded = try await api.updateSubsInCoreData(with: subscriptions([("shared", "Before"), ("removed", "Removed")]), account: account, credentialsManager: manager, context: context)
      let multisSeeded = try await api.updateMultisInCoreData(with: multis([("shared", "Before"), ("removed", "Removed")]), account: account, credentialsManager: manager, context: context)
      #expect(subsSeeded && multisSeeded)
    }
    let selectedBefore = try savedLists(in: context, account: selected)
    let subsAccepted = try await api.updateSubsInCoreData(with: subscriptions([("shared", "After"), ("new", "New")]), account: captured, credentialsManager: manager, context: context)
    let multisAccepted = try await api.updateMultisInCoreData(with: multis([("shared", "After"), ("new", "New")]), account: captured, credentialsManager: manager, context: context)
    #expect(subsAccepted && multisAccepted)
    let saved = try savedLists(in: context, account: captured)
    #expect(saved.subs == ["t5_shared": "After", "t5_new": "New"])
    #expect(saved.multis == ["/user/placeholder-user/m/shared": "After", "/user/placeholder-user/m/new": "New"])
    let selectedAfter = try savedLists(in: context, account: selected)
    #expect(selectedAfter.subs == selectedBefore.subs && selectedAfter.multis == selectedBefore.multis)
  }

  @Test func syncCompletionRechecksGrantMembershipBeforeAdvancingTimestamp() {
    let captured = credential("placeholder-old-grant")
    let key = captured.id.uuidString
    defer { Defaults[.subsSyncedAt].removeValue(forKey: key) }
    let original = RedditCredentialsManager(credentials: [captured])
    let previous = Date(timeIntervalSince1970: 1)
    let originalAccepted = original.markSubscriptionsSynced(for: captured, at: previous)
    #expect(originalAccepted)
    var replacement = captured
    replacement.replaceGrant("placeholder-replacement-grant")
    let manager = RedditCredentialsManager(credentials: [replacement])
    let staleAccepted = manager.markSubscriptionsSynced(for: captured, at: Date(timeIntervalSince1970: 2))
    #expect(!staleAccepted)
    #expect(Defaults[.subsSyncedAt][key] == previous)
    let removedAccepted = RedditCredentialsManager(credentials: []).markSubscriptionsSynced(for: captured)
    #expect(!removedAccepted)
    #expect(Defaults[.subsSyncedAt][key] == previous)
    let current = Date(timeIntervalSince1970: 3)
    let nonselected = RedditCredentialsManager(credentials: [credential("placeholder-selected-grant"), replacement])
    let currentAccepted = nonselected.markSubscriptionsSynced(for: replacement, at: current)
    #expect(currentAccepted)
    #expect(Defaults[.subsSyncedAt][key] == current)
  }

  func subreddit(_ id: String, subscribed: Bool = true, favorited: Bool = false) throws -> SubredditData {
    var data = try #require(subscriptions([(id, id)]).first?.data)
    data.display_name = id
    data.user_is_subscriber = subscribed
    data.user_has_favorited = favorited
    return data
  }

  func savedSubscription(in context: NSManagedObjectContext, account: RedditCredential, fullname: String) throws -> SubredditData? {
    let reader = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
    reader.persistentStoreCoordinator = context.persistentStoreCoordinator
    return try reader.performAndWait {
      let request = CachedSub.fetchRequest()
      request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
        NSPredicate(format: "helioCredentialID == %@", account.id as CVarArg),
        NSPredicate(format: "uuid == %@", fullname),
      ])
      return try reader.fetch(request).first.map { SubredditData(entity: $0) }
    }
  }

  @Test(arguments: [false, true])
  func persistenceRejectsLocalWritesFromAReplacedGrant(replacedClient: Bool) async throws {
    let captured = credential("placeholder-old-grant")
    var current = captured
    if replacedClient {
      current.replaceGrant("placeholder-current-grant", appID: "placeholder-replacement-client")
    } else {
      current.replaceGrant("placeholder-current-grant")
    }
    let manager = RedditCredentialsManager(credentials: [current])
    let context = try context()
    let currentLists = try #require(AccountListPersistence(account: current, credentialsManager: manager, context: context))
    let staleLists = try #require(AccountListPersistence(account: captured, credentialsManager: manager, context: context))
    let data = try subreddit("kept")
    let accepted1 = await currentLists.replaceSubscriptions(with: [data])
    #expect(accepted1)
    let accepted2 = await staleLists.setSubscription(false, subreddit: data)
    #expect(!accepted2)
    let accepted3 = try await staleLists.setSubscription(true, subreddit: subreddit("stale-only"))
    #expect(!accepted3)
    let accepted4 = await staleLists.setFavorite(true, fullname: data.name)
    #expect(!accepted4)
    let saved = try #require(try savedSubscription(in: context, account: current, fullname: data.name))
    #expect(saved.user_is_subscriber == true && saved.user_has_favorited == false)
    #expect(try savedLists(in: context, account: current).subs.count == 1)
    #expect(!context.performAndWait { context.hasChanges })
  }

  @Test(arguments: [false, true])
  func localWritesRejectRemovedAndRevokedGrants(revoked: Bool) async throws {
    let captured = credential()
    let context = try context()
    let original = RedditCredentialsManager(credentials: [captured])
    let originalLists = try #require(AccountListPersistence(account: captured, credentialsManager: original, context: context))
    let data = try subreddit("kept")
    let accepted5 = await originalLists.setSubscription(true, subreddit: data)
    #expect(accepted5)
    var cleared = captured
    cleared.signOut()
    let manager = RedditCredentialsManager(credentials: revoked ? [cleared] : [])
    let staleLists = try #require(AccountListPersistence(account: captured, credentialsManager: manager, context: context))
    let accepted6 = await staleLists.setSubscription(false, subreddit: data, expecting: true)
    #expect(!accepted6)
    let accepted7 = await staleLists.setFavorite(true, fullname: data.name)
    #expect(!accepted7)
    #expect(try savedSubscription(in: context, account: captured, fullname: data.name)?.user_is_subscriber == true)
    #expect(AccountListPersistence(account: cleared, credentialsManager: manager, context: context) == nil)
    #expect(!context.performAndWait { context.hasChanges })
  }

  @Test func subscriptionsDeduplicateAndReplaceOnlyTheCapturedAccountsRows() async throws {
    let first = credential("placeholder-first-grant")
    let second = credential("placeholder-second-grant")
    let manager = RedditCredentialsManager(credentials: [first, second])
    let context = try context()
    let firstLists = try #require(AccountListPersistence(account: first, credentialsManager: manager, context: context))
    let secondLists = try #require(AccountListPersistence(account: second, credentialsManager: manager, context: context))
    let kept = try subreddit("kept")
    let accepted8 = try await firstLists.replaceSubscriptions(with: [kept, subreddit("removed")])
    #expect(accepted8)
    let accepted9 = await secondLists.replaceSubscriptions(with: [kept])
    #expect(accepted9)
    try context.performAndWait {
      _ = CachedSub(data: kept, context: context, credentialID: first.id)
      try context.save()
    }
    var updated = kept
    updated.title = "Updated"
    updated.user_has_favorited = true
    let accepted10 = try await firstLists.replaceSubscriptions(with: [updated, updated, subreddit("inserted")])
    #expect(accepted10)
    #expect(try savedLists(in: context, account: first).subs == ["t5_kept": "Updated", "t5_inserted": "inserted"])
    #expect(try savedSubscription(in: context, account: first, fullname: kept.name)?.user_has_favorited == true)
    #expect(try savedLists(in: context, account: second).subs == ["t5_kept": "kept"])
    let accepted11 = await firstLists.replaceSubscriptions(with: [])
    #expect(accepted11)
    #expect(try savedLists(in: context, account: first).subs.isEmpty)
    #expect(try savedLists(in: context, account: second).subs.count == 1)
  }

  @Test func multiMembersUseCapturedAccountAfterTokenRenewal() async throws {
    let selected = credential("placeholder-selected-grant")
    let captured = credential("placeholder-background-grant")
    var renewed = captured
    renewed.replaceToken(.init(token: "placeholder-renewed-token", expiration: 3600, lastRefresh: Date()))
    let manager = RedditCredentialsManager(credentials: [selected, renewed])
    let context = try context()
    let selectedLists = try #require(AccountListPersistence(account: selected, credentialsManager: manager, context: context))
    let capturedLists = try #require(AccountListPersistence(account: captured, credentialsManager: manager, context: context))
    let shared = try subreddit("shared")
    let accepted12 = await selectedLists.replaceSubscriptions(with: [shared])
    #expect(accepted12)
    let accepted13 = await capturedLists.replaceSubscriptions(with: [shared])
    #expect(accepted13)
    let multiOnly = try subreddit("multi-only", subscribed: false)
    var multi = try #require(multis([("kept", "Before")]).first?.data)
    multi.subreddits = [MultiSub(name: "shared", data: shared), MultiSub(name: "multi-only", data: multiOnly)]
    let accepted14 = await capturedLists.replaceMultis(with: [multi])
    #expect(accepted14)
    let reader = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
    reader.persistentStoreCoordinator = context.persistentStoreCoordinator
    let members = try reader.performAndWait {
      let request = CachedMulti.fetchRequest()
      request.predicate = NSPredicate(format: "helioCredentialID == %@", captured.id as CVarArg)
      return try reader.fetch(request).first?.subsArray.map { ($0.uuid, $0.helioCredentialID) } ?? []
    }
    #expect(Set(members.compactMap(\.0)) == [shared.name, multiOnly.name])
    #expect(members.allSatisfy { $0.1 == captured.id })
    #expect(try savedLists(in: context, account: selected).subs == ["t5_shared": "shared"])
    let accepted15 = await capturedLists.setSubscription(true, subreddit: multiOnly)
    #expect(accepted15)
    #expect(try savedSubscription(in: context, account: captured, fullname: multiOnly.name)?.user_is_subscriber == true)
  }

  @Test func localWritesSaveExplicitStateAndGuardRollback() async throws {
    let selected = credential("placeholder-selected-grant")
    let captured = credential("placeholder-background-grant")
    var renewed = captured
    renewed.replaceToken(.init(token: "placeholder-renewed-token", expiration: 3600, lastRefresh: Date()))
    let manager = RedditCredentialsManager(credentials: [selected, renewed])
    let context = try context()
    let selectedLists = try #require(AccountListPersistence(account: selected, credentialsManager: manager, context: context))
    let lists = try #require(AccountListPersistence(account: captured, credentialsManager: manager, context: context))
    let data = try subreddit("shared", favorited: true)
    let accepted16 = await selectedLists.setSubscription(true, subreddit: data)
    #expect(accepted16)
    let accepted17 = await lists.setSubscription(true, subreddit: data)
    #expect(accepted17)
    let accepted18 = await lists.setFavorite(false, fullname: data.name)
    #expect(accepted18)
    let accepted19 = await lists.setFavorite(true, fullname: data.name, expecting: false)
    #expect(accepted19)
    var staleSnapshot = data
    staleSnapshot.user_has_favorited = false
    let accepted20 = await lists.setSubscription(true, subreddit: staleSnapshot)
    #expect(accepted20)
    let accepted21 = await lists.setFavorite(false, fullname: data.name, expecting: false)
    #expect(!accepted21)
    #expect(try savedSubscription(in: context, account: captured, fullname: data.name)?.user_has_favorited == true)
    let accepted22 = await lists.setSubscription(false, subreddit: data)
    #expect(accepted22)
    let accepted23 = await lists.setFavorite(false, fullname: data.name)
    #expect(!accepted23)
    let accepted24 = await lists.setSubscription(false, subreddit: data, expecting: true)
    #expect(!accepted24)
    let accepted25 = await lists.setSubscription(true, subreddit: data, expecting: false)
    #expect(accepted25)
    #expect(try savedSubscription(in: context, account: captured, fullname: data.name)?.user_is_subscriber == true)
    #expect(try savedSubscription(in: context, account: selected, fullname: data.name)?.user_has_favorited == true)
    #expect(!context.performAndWait { context.hasChanges })
  }

  @Test func directMultiReplacementSavesUpdatesInsertsAndDeletes() async throws {
    let account = credential()
    let manager = RedditCredentialsManager(credentials: [account])
    let context = try context()
    let lists = try #require(AccountListPersistence(account: account, credentialsManager: manager, context: context))
    let before = try multis([("kept", "Before"), ("removed", "Removed")]).compactMap(\.data)
    let accepted26 = await lists.replaceMultis(with: before)
    #expect(accepted26)
    let after = try multis([("kept", "After"), ("inserted", "Inserted")]).compactMap(\.data)
    let accepted27 = await lists.replaceMultis(with: after)
    #expect(accepted27)
    #expect(try savedLists(in: context, account: account).multis == [
      "/user/placeholder-user/m/kept": "After", "/user/placeholder-user/m/inserted": "Inserted",
    ])
    let accepted28 = await lists.replaceMultis(with: [])
    #expect(accepted28)
    #expect(try savedLists(in: context, account: account).multis.isEmpty)
  }
}

extension AccountListSyncAuthorizationTests {
  private final class CommitGate: @unchecked Sendable {
    private struct State {
      var started = false
      var timedOut = false
      var waiters: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())
    private let condition = NSCondition()
    private var released = false

    func pause() {
      let waiters = state.withLock { value in
        value.started = true
        let waiters = value.waiters
        value.waiters = []
        return waiters
      }
      waiters.forEach { $0.resume() }
      condition.lock()
      let deadline = Date().addingTimeInterval(60)
      while !released {
        if !condition.wait(until: deadline) {
          state.withLock { $0.timedOut = true }
          break
        }
      }
      condition.unlock()
    }

    func waitUntilPaused() async {
      await withCheckedContinuation { continuation in
        let ready = state.withLock { value in
          if value.started {
            return true
          }
          value.waiters.append(continuation)
          return false
        }
        if ready {
          continuation.resume()
        }
      }
    }

    func release() {
      condition.lock()
      released = true
      condition.broadcast()
      condition.unlock()
    }

    var timedOut: Bool {
      state.withLock { $0.timedOut }
    }
  }

  @Test(arguments: [false, true])
  func bulkReconciliationLeavesTheUIActorFreeAndChecksTheGrantAtCommit(replaceGrant: Bool) async throws {
    let captured = credential()
    let manager = RedditCredentialsManager(credentials: [captured])
    let context = try context()
    let initial = try #require(AccountListPersistence(account: captured, credentialsManager: manager, context: context))
    let seeded = try await initial.replaceSubscriptions(with: [subreddit("original")])
    #expect(seeded)
    let gate = CommitGate()
    let candidate = AccountListPersistence(account: captured, credentialsManager: manager, context: context, beforeBulkCommit: { gate.pause() })
    let lists = try #require(candidate)
    let data = try subreddit("new")
    let task = Task { await lists.replaceSubscriptions(with: [data]) }
    await gate.waitUntilPaused()
    defer { gate.release() }
    #expect(Thread.isMainThread)
    #expect(!gate.timedOut)
    var updated = captured
    if replaceGrant {
      updated.replaceGrant("placeholder-replacement-grant")
    } else {
      updated.user = .init(name: "placeholder-edited-name")
    }
    manager.saveCred(updated)
    gate.release()
    let saved = await task.value
    #expect(saved == !replaceGrant)
    #expect(manager.credentials == [updated])
    let rows = try savedLists(in: context, account: captured).subs
    #expect(rows == (replaceGrant ? ["t5_original": "original"] : ["t5_new": "new"]))
    #expect(!context.performAndWait { context.hasChanges })
  }

  @Test func subscriptionChangesKeepMultiMembershipAndUseAccountScopedState() async throws {
    let captured = credential()
    let other = credential("placeholder-other-grant")
    let manager = RedditCredentialsManager(credentials: [captured, other])
    let context = try context()
    let lists = try #require(AccountListPersistence(account: captured, credentialsManager: manager, context: context))
    let otherLists = try #require(AccountListPersistence(account: other, credentialsManager: manager, context: context))
    let shared = try subreddit("shared")
    let first = await lists.replaceSubscriptions(with: [shared])
    let second = await otherLists.setSubscription(true, subreddit: shared)
    #expect(first && second)
    var multi = try #require(multis([("kept", "Kept")]).first?.data)
    multi.subreddits = [MultiSub(name: "shared", data: shared)]
    let multiSaved = await lists.replaceMultis(with: [multi])
    #expect(multiSaved)
    let emptied = await lists.replaceSubscriptions(with: [])
    #expect(emptied)
    #expect(await lists.membership(fullname: shared.name)?.subscribed == false)
    #expect(await otherLists.membership(fullname: shared.name)?.subscribed == true)
    let subscribed = await lists.setSubscription(true, subreddit: shared)
    let unsubscribed = await lists.setSubscription(false, subreddit: shared)
    #expect(subscribed && unsubscribed)
    let members = try context.performAndWait {
      let request = CachedMulti.fetchRequest()
      request.predicate = NSPredicate(format: "helioCredentialID == %@", captured.id as CVarArg)
      return try context.fetch(request).first?.subsArray.map(\.name) ?? []
    }
    #expect(members == [shared.name])
  }

  @Test func failedFavoriteIntentsNeverUseAnUnconfirmedRollbackBaseline() async throws {
    let captured = credential()
    let manager = RedditCredentialsManager(credentials: [captured])
    let context = try context()
    let lists = try #require(AccountListPersistence(account: captured, credentialsManager: manager, context: context))
    let data = try subreddit("shared")
    #expect(await lists.setSubscription(true, subreddit: data))
    let first = try #require(lists.beginMutation(fullname: data.name))
    #expect(await lists.setFavorite(true, fullname: data.name))
    #expect(lists.beginMutation(fullname: data.name) == nil)
    #expect(lists.isCurrent(first))
    #expect(await lists.setFavorite(false, fullname: data.name, expecting: true))
    lists.finish(first)
    let next = try #require(lists.beginMutation(fullname: data.name))
    defer { lists.finish(next) }
    lists.finish(first)
    #expect(lists.isCurrent(next))
    #expect(await lists.setFavorite(true, fullname: data.name))
    #expect(await lists.setFavorite(false, fullname: data.name, expecting: true))
    #expect(try savedSubscription(in: context, account: captured, fullname: data.name)?.user_has_favorited == false)
  }

  @Test func failedUnsubscribeDoesNotAdmitAnOverlappingNonoptimisticSubscribe() async throws {
    let captured = credential()
    let manager = RedditCredentialsManager(credentials: [captured])
    let context = try context()
    let lists = try #require(AccountListPersistence(account: captured, credentialsManager: manager, context: context))
    let data = try subreddit("shared")
    #expect(await lists.setSubscription(true, subreddit: data))
    let first = try #require(lists.beginMutation(fullname: data.name))
    #expect(await lists.setSubscription(false, subreddit: data))
    #expect(lists.beginMutation(fullname: data.name) == nil)
    #expect(await lists.setSubscription(true, subreddit: data, expecting: false))
    lists.finish(first)
    let next = try #require(lists.beginMutation(fullname: data.name))
    defer { lists.finish(next) }
    #expect(await lists.membership(fullname: data.name)?.subscribed == true)
    #expect(try savedSubscription(in: context, account: captured, fullname: data.name)?.user_is_subscriber == true)
  }

  @Test func mutationReservationsDoNotBlockAnotherAccountOrSubreddit() throws {
    let firstAccount = credential()
    let secondAccount = credential()
    let manager = RedditCredentialsManager(credentials: [firstAccount, secondAccount])
    let first = try #require(AccountListPersistence(account: firstAccount, credentialsManager: manager))
    let second = try #require(AccountListPersistence(account: secondAccount, credentialsManager: manager))
    let a = try #require(first.beginMutation(fullname: "t5_shared"))
    let b = try #require(second.beginMutation(fullname: "t5_shared"))
    let c = try #require(first.beginMutation(fullname: "t5_other"))
    defer { first.finish(a)
      second.finish(b)
      first.finish(c)
    }
    #expect(first.isCurrent(a) && second.isCurrent(b) && first.isCurrent(c))
  }
}

extension AccountListSyncAuthorizationTests {
  private enum FailedLocalWrite: CaseIterable { case insertSubscription, updateSubscription, deleteSubscription, favorite }

  @Test(arguments: FailedLocalWrite.allCases)
  private func aFailedLocalSaveCannotLeaveAnUnsentActionInTheSharedContext(operation: FailedLocalWrite) async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let coordinator = NSPersistentStoreCoordinator(managedObjectModel: Self.model)
    let url = directory.appendingPathComponent("lists.sqlite")
    let writable = try coordinator.addPersistentStore(ofType: NSSQLiteStoreType, configurationName: nil, at: url)
    let source = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
    source.persistentStoreCoordinator = coordinator
    let account = credential()
    let targetData = try subreddit("shared", subscribed: operation != .updateSubscription)
    _ = CachedSub(data: targetData, context: source, credentialID: account.id)
    _ = try CachedSub(data: subreddit("unrelated"), context: source, credentialID: account.id)
    try source.save()
    source.reset()
    try coordinator.remove(writable)
    _ = try coordinator.addPersistentStore(ofType: NSSQLiteStoreType, configurationName: nil, at: url, options: [NSReadOnlyPersistentStoreOption: true])
    let rows = try source.fetch(CachedSub.fetchRequest())
    let target = try #require(rows.first { $0.name == targetData.name })
    let unrelated = try #require(rows.first { $0.name == "t5_unrelated" })
    unrelated.title = "Unrelated pending edit"
    let manager = RedditCredentialsManager(credentials: [account])
    let owner = try #require(AccountListPersistence(account: account, credentialsManager: manager, context: source))
    let accepted: Bool = switch operation {
    case .insertSubscription:
      try await owner.setSubscription(true, subreddit: subreddit("new"))
    case .updateSubscription:
      await owner.setSubscription(true, subreddit: targetData)
    case .deleteSubscription:
      await owner.setSubscription(false, subreddit: targetData)
    case .favorite:
      await owner.setFavorite(true, fullname: targetData.name)
    }
    #expect(!accepted)
    #expect(source.insertedObjects.isEmpty)
    #expect(source.deletedObjects.isEmpty)
    #expect(!target.hasChanges)
    #expect(target.user_is_subscriber == (operation != .updateSubscription))
    #expect(!target.user_has_favorited)
    #expect(unrelated.title == "Unrelated pending edit")
    #expect(source.updatedObjects == [unrelated])
    let stored = try savedSubscription(in: source, account: account, fullname: targetData.name)
    #expect(stored?.user_is_subscriber == (operation != .updateSubscription))
    #expect(stored?.user_has_favorited == false)
    #expect(try savedLists(in: source, account: account).subs["t5_new"] == nil)
  }

  @Test func aSuccessfulLocalSaveMergesImmediatelyWithoutSavingUnrelatedPendingEdits() async throws {
    let account = credential()
    let manager = RedditCredentialsManager(credentials: [account])
    let source = try context()
    let owner = try #require(AccountListPersistence(account: account, credentialsManager: manager, context: source))
    let data = try subreddit("shared")
    let seeded = await owner.setSubscription(true, subreddit: data)
    #expect(seeded)
    let pending = try source.performAndWait {
      let request = CachedSub.fetchRequest()
      request.predicate = NSPredicate(format: "name == %@", data.name)
      let rows = try source.fetch(request)
      let target = try #require(rows.first)
      let unrelated = try CachedSub(data: subreddit("unrelated"), context: source, credentialID: account.id)
      try source.save()
      target.title = "Pending metadata on the changed row"
      unrelated.title = "Unrelated pending edit"
      return (target: target, unrelated: unrelated)
    }
    let saved = await owner.setFavorite(true, fullname: data.name)
    #expect(saved)
    #expect(await owner.membership(fullname: data.name)?.subscribed == true)
    #expect(try savedSubscription(in: source, account: account, fullname: data.name)?.user_has_favorited == true)
    #expect(source.performAndWait {
      pending.target.title == "Pending metadata on the changed row" && pending.unrelated.title == "Unrelated pending edit" && source.hasChanges
    })
    let stored = try savedLists(in: source, account: account).subs
    #expect(stored["t5_shared"] == "shared")
    #expect(stored["t5_unrelated"] == "unrelated")
  }
}

extension AccountListSyncAuthorizationTests {
  @Test(arguments: [false, true]) func overlappingSubscriptionAndMultiSnapshotsShareOneRow(multiFirst: Bool) async throws {
    let account = credential()
    let manager = RedditCredentialsManager(credentials: [account])
    let writer = try context()
    let gate = CommitGate()
    let first = try #require(AccountListPersistence(account: account, credentialsManager: manager, context: writer, beforeBulkCommit: { gate.pause() }))
    let second = try #require(AccountListPersistence(account: account, credentialsManager: manager, context: writer))
    let sub = try subreddit("shared")
    var multi = try #require(multis([("shared-list", "Shared list")]).first?.data)
    multi.subreddits = [MultiSub(name: "shared", data: sub)]
    let firstTask = Task {
      if multiFirst {
        return await first.replaceMultis(with: [multi])
      }
      return await first.replaceSubscriptions(with: [sub])
    }
    await gate.waitUntilPaused()
    defer { gate.release() }
    let secondTask = Task {
      if multiFirst {
        return await second.replaceSubscriptions(with: [sub])
      }
      return await second.replaceMultis(with: [multi])
    }
    await Task.yield()
    gate.release()
    let firstSaved = await firstTask.value
    let secondSaved = await secondTask.value
    #expect(firstSaved && secondSaved)
    let reader = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
    reader.persistentStoreCoordinator = writer.persistentStoreCoordinator
    let result = try reader.performAndWait {
      let request = CachedSub.fetchRequest()
      request.predicate = NSPredicate(format: "helioCredentialID == %@", account.id as CVarArg)
      let rows = try reader.fetch(request)
      let multis = try reader.fetch(CachedMulti.fetchRequest())
      return (rows.count, rows.first?.user_is_subscriber, rows.first?.multis?.count, multis.first?.subreddits?.first?.objectID == rows.first?.objectID)
    }
    #expect(result.0 == 1)
    #expect(result.1 == true)
    #expect(result.2 == 1)
    #expect(result.3)
    #expect(!gate.timedOut)
  }
}

extension AccountListSyncAuthorizationTests {
  @Test func localSubscribeWaitsForMultiReconciliationWithoutBlockingTheUIActor() async throws {
    let account = credential()
    let manager = RedditCredentialsManager(credentials: [account])
    let writer = try context()
    let gate = CommitGate()
    let bulk = try #require(AccountListPersistence(account: account, credentialsManager: manager, context: writer, beforeBulkCommit: { gate.pause() }))
    let local = try #require(AccountListPersistence(account: account, credentialsManager: manager, context: writer))
    let sub = try subreddit("shared", subscribed: false)
    var multi = try #require(multis([("shared-list", "Shared list")]).first?.data)
    multi.subreddits = [MultiSub(name: "shared", data: sub)]
    let multiTask = Task { await bulk.replaceMultis(with: [multi]) }
    await gate.waitUntilPaused()
    defer { gate.release() }
    let localTask = Task { await local.setSubscription(true, subreddit: sub) }
    await Task.yield()
    #expect(Thread.isMainThread)
    #expect(!gate.timedOut)
    gate.release()
    let multiSaved = await multiTask.value
    let localSaved = await localTask.value
    #expect(multiSaved && localSaved)
    let reader = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
    reader.persistentStoreCoordinator = writer.persistentStoreCoordinator
    let rows = try reader.performAndWait {
      let rows = try reader.fetch(CachedSub.fetchRequest())
      let multis = try reader.fetch(CachedMulti.fetchRequest())
      return (rows.count, rows.first?.user_is_subscriber, rows.first?.multis?.count, multis.first?.subreddits?.first?.objectID == rows.first?.objectID)
    }
    #expect(rows.0 == 1)
    #expect(rows.1 == true)
    #expect(rows.2 == 1)
    #expect(rows.3)
    #expect(!gate.timedOut)
  }
}

extension AccountListSyncAuthorizationTests {
  @Test(arguments: [false, true]) func initialOptimisticWritesRejectBaselinesSupersededBySync(favorite: Bool) async throws {
    let account = credential()
    let manager = RedditCredentialsManager(credentials: [account])
    let context = try context()
    let owner = try #require(AccountListPersistence(account: account, credentialsManager: manager, context: context))
    let original = try subreddit("shared", subscribed: favorite, favorited: false)
    let seeded = await owner.replaceSubscriptions(with: favorite ? [original] : [])
    #expect(seeded)
    let previous = false
    let confirmed = try subreddit("shared", subscribed: true, favorited: favorite)
    let synced = await owner.replaceSubscriptions(with: [confirmed])
    #expect(synced)
    let started = if favorite {
      await owner.setFavorite(!previous, fullname: original.name, expecting: previous)
    } else {
      await owner.setSubscription(!previous, subreddit: original, expecting: previous)
    }
    #expect(!started)
    let snapshot = try savedSubscription(in: context, account: account, fullname: original.name)
    let stored = try #require(snapshot)
    #expect(stored.user_is_subscriber == true)
    #expect(stored.user_has_favorited == favorite)
  }

  @Test(arguments: [false, true]) func ticketChecksDoNotWaitForAnyAccountsCommitLease(unrelated: Bool) async throws {
    let account = credential()
    let other = credential("placeholder-other-grant")
    let manager = RedditCredentialsManager(credentials: [account, other])
    let authorization = try #require(account.authorizationID)
    let owner = try #require(AccountListPersistence(account: unrelated ? other : account, credentialsManager: manager))
    let gate = CommitGate()
    let commit = Task.detached {
      await withCheckedContinuation { (continuation: CheckedContinuation<Bool?, Never>) in
        Thread {
          continuation.resume(returning: manager.withCurrentAuthorization(authorization) {
            gate.pause()
            return true
          })
        }.start()
      }
    }
    await gate.waitUntilPaused()
    defer { gate.release() }
    let ticket = try #require(owner.beginMutation(fullname: "t5_placeholder-subreddit"))
    defer { owner.finish(ticket) }
    #expect(owner.isCurrent(ticket))
    #expect(!gate.timedOut)
    gate.release()
    let committed = await commit.value
    #expect(committed == true)
    manager.deleteCred(unrelated ? other : account)
    #expect(!owner.isCurrent(ticket))
  }

  @Test func multiMembersReuseOneRowPerAccountAndFullname() async throws {
    let account = credential()
    let other = credential("placeholder-other-grant")
    let manager = RedditCredentialsManager(credentials: [account, other])
    let context = try context()
    let owner = try #require(AccountListPersistence(account: account, credentialsManager: manager, context: context))
    let shared = try subreddit("shared", subscribed: false)
    let joined = try subreddit("joined", favorited: true)
    try context.performAndWait {
      _ = CachedSub(data: shared, context: context, credentialID: other.id)
      _ = CachedSub(data: joined, context: context, credentialID: account.id)
      try context.save()
    }
    let member = MultiSub(name: "shared", data: shared)
    let stale = try subreddit("joined", subscribed: false)
    var first = try #require(multis([("first", "First")]).first?.data)
    first.subreddits = [member, member, MultiSub(name: "joined", data: stale), MultiSub(name: "missing", data: nil)]
    var second = try #require(multis([("second", "Second")]).first?.data)
    second.subreddits = [MultiSub(name: "SHARED", data: shared)]
    #expect(await owner.replaceMultis(with: [first, second]))
    try context.performAndWait {
      context.reset()
      let rows = try context.fetch(CachedSub.fetchRequest())
      #expect(rows.count == 3)
      let local = try #require(rows.first { $0.helioCredentialID == account.id && $0.name == shared.name })
      #expect(Set(local.multis?.compactMap(\.name) ?? []) == ["first", "second"])
      let existing = try #require(rows.first { $0.name == joined.name })
      #expect(existing.user_is_subscriber && existing.user_has_favorited)
      #expect(existing.multis?.first?.name == "first")
      #expect(rows.first { $0.helioCredentialID == other.id }?.multis?.isEmpty == true)
    }
  }

  @Test func multiReplacementPrunesOrphansEvenWhenCachedFullnamesRepeatOrAreMissing() async throws {
    let account = credential()
    let manager = RedditCredentialsManager(credentials: [account])
    let context = try context()
    let owner = try #require(AccountListPersistence(account: account, credentialsManager: manager, context: context))
    let shared = try subreddit("shared", subscribed: false)
    try context.performAndWait {
      _ = CachedSub(data: shared, context: context, credentialID: account.id)
      _ = CachedSub(data: shared, context: context, credentialID: account.id)
      CachedSub(context: context).helioCredentialID = account.id
      try context.save()
    }
    var list = try #require(multis([("list", "List")]).first?.data)
    list.subreddits = [MultiSub(name: "shared", data: shared)]
    #expect(await owner.replaceMultis(with: [list]))
    try context.performAndWait {
      context.reset()
      let rows = try context.fetch(CachedSub.fetchRequest())
      #expect(rows.count == 1)
      #expect(rows.first?.name == shared.name)
      #expect(rows.first?.multis?.first?.name == "list")
    }
  }

  @Test(arguments: [false, true]) func multiRemovalPrunesOnlyUnsubscribedUnreferencedRows(removeEntireMulti: Bool) async throws {
    let account = credential()
    let other = credential("placeholder-other-grant")
    let manager = RedditCredentialsManager(credentials: [account, other])
    let context = try context()
    let owner = try #require(AccountListPersistence(account: account, credentialsManager: manager, context: context))
    let orphan = try subreddit("orphan", subscribed: false)
    let retained = try subreddit("retained", subscribed: false)
    let subscribed = try subreddit("subscribed")
    let otherOrphan = try subreddit("other_orphan", subscribed: false)
    try context.performAndWait {
      _ = CachedSub(data: otherOrphan, context: context, credentialID: other.id)
      try context.save()
    }
    var removed = try #require(multis([("removed", "Removed")]).first?.data)
    removed.subreddits = [MultiSub(name: "orphan", data: orphan), MultiSub(name: "retained", data: retained)]
    var remaining = try #require(multis([("remaining", "Remaining")]).first?.data)
    remaining.subreddits = [MultiSub(name: "retained", data: retained)]
    let multisSaved = await owner.replaceMultis(with: [removed, remaining])
    #expect(multisSaved)
    let subsSaved = await owner.replaceSubscriptions(with: [subscribed])
    #expect(subsSaved)
    #expect(try savedSubscription(in: context, account: account, fullname: orphan.name) != nil)
    removed.subreddits = []
    let updated = await owner.replaceMultis(with: removeEntireMulti ? [remaining] : [removed, remaining])
    #expect(updated)
    #expect(try savedSubscription(in: context, account: account, fullname: orphan.name) == nil)
    #expect(try savedSubscription(in: context, account: account, fullname: retained.name)?.user_is_subscriber == false)
    #expect(try savedSubscription(in: context, account: account, fullname: subscribed.name)?.user_is_subscriber == true)
    #expect(try savedSubscription(in: context, account: other, fullname: otherOrphan.name) != nil)
  }
}
