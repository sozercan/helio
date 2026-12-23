import CoreData
import Defaults
import Foundation
import Testing
@testable import HelioKit

@MainActor
@Suite(.serialized)
struct AccountOwnersTests {
  @MainActor
  private final class Storage {
    var owners: [String: RedditUser]
    var forgotten: [UUID] = []

    init(_ owners: [String: RedditUser] = [:]) {
      self.owners = owners
    }

    var accountOwners: AccountOwners {
      AccountOwners(load: { self.owners }, save: { self.owners = $0 }, forget: { account, _ in self.forgotten.append(account.id) })
    }
  }

  private func credential(_ user: RedditUser?, id: UUID = UUID(), grant: String = "placeholder-grant") -> RedditCredential {
    RedditCredential(id: id, signIn: .init(app: .init(id: "placeholder-client-id"), refreshToken: grant), user: user)
  }

  private let first = RedditUser(id: "first", name: "placeholder-first")
  private let second = RedditUser(id: "second", name: "placeholder-second")

  private func withSelection(_ id: UUID?, _ operation: () throws -> Void) rethrows {
    let previous = Defaults[.GeneralDefSettings].redditCredentialSelectedID
    defer { Defaults[.GeneralDefSettings].redditCredentialSelectedID = previous }
    Defaults[.GeneralDefSettings].redditCredentialSelectedID = id
    try operation()
  }

  @Test func usersMatchByIDAndByNameUntilBothIDsAreKnown() throws {
    let first = try #require(first), second = try #require(second)
    let named = try #require(RedditUser(name: "Placeholder-First"))
    let renamed = try #require(RedditUser(id: "first", name: "placeholder-renamed"))
    let reusedName = try #require(RedditUser(id: "third", name: "placeholder-first"))
    #expect(first.isSame(as: named))
    #expect(first.isSame(as: renamed))
    #expect(!first.isSame(as: reusedName))
    #expect(!first.isSame(as: second))
    #expect(RedditUser(name: "") == nil)
    #expect(RedditUser(name: nil) == nil)
  }

  @Test func signingInAsSomeoneElseForgetsWhatThePreviousUserLeft() {
    let storage = Storage()
    let original = credential(first)
    let manager = RedditCredentialsManager(credentials: [original], owners: storage.accountOwners)
    withSelection(original.id) {
      manager.saveCred(credential(first, id: original.id, grant: "placeholder-renewed-grant"))
      #expect(storage.forgotten.isEmpty)
      manager.saveCred(credential(second, id: original.id, grant: "placeholder-other-grant"))
      #expect(storage.forgotten == [original.id])
      #expect(storage.owners[original.id.uuidString] == second)
      #expect(manager.selectedCredential?.user == second)
    }
  }

  @Test func anUnknownUsersDataIsKeptUntilRedditSaysWhoseItIs() throws {
    let unknown = credential(nil)
    let authorization = try #require(unknown.authorizationID)
    let first = try #require(first), second = try #require(second)

    let storage = Storage()
    let manager = RedditCredentialsManager(credentials: [unknown], owners: storage.accountOwners)
    #expect(storage.owners.isEmpty)
    manager.confirmUser(first, for: authorization)
    #expect(storage.forgotten.isEmpty)
    #expect(storage.owners == [unknown.id.uuidString: first])

    let replaced = Storage([unknown.id.uuidString: first])
    let other = RedditCredentialsManager(credentials: [unknown], owners: replaced.accountOwners)
    #expect(replaced.forgotten.isEmpty)
    other.confirmUser(second, for: authorization)
    #expect(replaced.forgotten == [unknown.id])
    #expect(replaced.owners == [unknown.id.uuidString: second])
  }

  @Test func aRenamedUserKeepsTheirData() throws {
    let named = credential(RedditUser(name: "placeholder-first"))
    let storage = Storage()
    let manager = RedditCredentialsManager(credentials: [named], owners: storage.accountOwners)
    let renamed = try #require(RedditUser(id: "first", name: "placeholder-renamed"))
    try manager.confirmUser(renamed, for: #require(named.authorizationID))
    #expect(storage.forgotten.isEmpty)
    #expect(manager.credentials.first?.user == renamed)
    #expect(storage.owners == [named.id.uuidString: renamed])
  }

  @Test func launchForgetsAnAccountAnotherDeviceGaveToSomeoneElse() throws {
    let swapped = credential(second), kept = credential(RedditUser(name: "PLACEHOLDER-FIRST"))
    let first = try #require(first)
    let storage = Storage([swapped.id.uuidString: first, kept.id.uuidString: first])
    _ = RedditCredentialsManager(credentials: [swapped, kept], owners: storage.accountOwners)
    #expect(storage.forgotten == [swapped.id])
  }

  @Test func loggingOutForgetsTheAccount() {
    let account = credential(first), other = credential(second)
    let storage = Storage()
    let manager = RedditCredentialsManager(credentials: [account, other], owners: storage.accountOwners)
    withSelection(account.id) {
      manager.deleteCred(account)
      #expect(storage.forgotten == [account.id])
      #expect(storage.owners.keys.sorted() == [other.id.uuidString])
      manager.deleteCred(other)
      #expect(Defaults[.GeneralDefSettings].redditCredentialSelectedID == nil)
    }
  }

  @Test func forgettingAnAccountLeavesOtherAccountsAlone() throws {
    let account = credential(first), other = credential(second)
    let authorization = try #require(account.authorizationID), otherAuthorization = try #require(other.authorizationID)
    let nav = WindowState.active.nav
    let thing = ThingID(.post, "placeholder")
    try withSelection(account.id) {
      for account in [account, other] {
        Defaults[.GeneralDefSettings].redditCredentialSelectedID = account.id
        RecentlyReadStore.shared.record(postID: "placeholder", subreddit: "example", title: "Title", author: "author", accountID: account.id)
        ReadingSessionStore.save(ReadingSessionSnapshot(accountID: account.id, feedName: "example", savedAt: Date()), window: "closed window")
        nav[.posts].onFeedVisit?("example", true)
        try HiddenContent.shared.blocked("blocked", for: #require(account.authorizationID))
        let authorization = try #require(account.authorizationID)
        ThingMarks.shared.setHidden(true, thing, for: authorization)
        let vote = ThingMarks.shared.record(.likes, true, replacing: nil, for: thing, by: authorization)
        ThingMarks.shared.confirm(.likes, vote, for: thing, by: authorization)
        Defaults[.subsSyncedAt][account.id.uuidString] = Date()
        try Defaults[.InboxNotificationDefSettings].baselinedAccounts.append(InboxNotificationPlan.baselineKey(for: #require(account.authorizationID)))
      }
      defer { AccountOwners.forgetState(of: other) }

      AccountOwners.forgetState(of: account)

      #expect(RecentlyReadStore.shared.entries(for: account.id).isEmpty)
      #expect(ReadingSessionStore.load(accountID: account.id, window: "closed window") == nil)
      #expect(nav.readingSession(for: account.id) == nil)
      #expect(ThingMarks.shared.hidden(for: authorization).isEmpty)
      #expect(ThingMarks.shared.reconciled(PostData.fixture(id: thing.bareID), for: authorization).likes == nil)
      #expect(Defaults[.blockedAuthors][account.id.uuidString] == nil)
      #expect(Defaults[.subsSyncedAt][account.id.uuidString] == nil)
      #expect(!Defaults[.InboxNotificationDefSettings].baselinedAccounts.contains(InboxNotificationPlan.baselineKey(for: authorization)))

      #expect(RecentlyReadStore.shared.entries(for: other.id).count == 1)
      #expect(ReadingSessionStore.windowSession(accountID: other.id, window: "closed window")?.feedName == "example")
      #expect(nav.readingSession(for: other.id)?.feedName == "example")
      #expect(ThingMarks.shared.hidden(for: otherAuthorization) == [thing: true])
      #expect(ThingMarks.shared.reconciled(PostData.fixture(id: thing.bareID), for: otherAuthorization).likes == true)
      #expect(Defaults[.blockedAuthors][other.id.uuidString] == ["blocked"])
      #expect(Defaults[.subsSyncedAt][other.id.uuidString] != nil)
      #expect(Defaults[.InboxNotificationDefSettings].baselinedAccounts.contains(InboxNotificationPlan.baselineKey(for: otherAuthorization)))
    }
  }

  @Test func aNewOwnerKeepsTheirOwnDrafts() throws {
    let context = try draftContext()
    let old = credential(first), new = credential(second, id: old.id, grant: "placeholder-new-grant")
    let keys = try [old, new].map { try #require(ScreenAccount($0)?.draftKeys(for: "example").first) }
    for (name, key) in ["PostDraft": "subredditName", "ReplyDraft": "thingID"] {
      for value in keys {
        NSEntityDescription.insertNewObject(forEntityName: name, into: context).setValue(value, forKey: key)
      }
      AccountOwners.deleteStoredRows(for: old.id, keeping: ScreenAccount(new), in: context)
      #expect(try context.fetch(NSFetchRequest<NSManagedObject>(entityName: name)).map { $0.value(forKey: key) as? String } == [keys[1]])
    }
  }

  private let storedKeys = ["CachedSub": "helioCredentialID", "CachedMulti": "helioCredentialID", "PostDraft": "subredditName", "ReplyDraft": "thingID"]

  private func draftContext() throws -> NSManagedObjectContext {
    func entity(_ name: String, _ key: String, _ type: NSAttributeType) -> NSEntityDescription {
      let entity = NSEntityDescription()
      entity.name = name
      let attribute = NSAttributeDescription()
      attribute.name = key
      attribute.attributeType = type
      entity.properties = [attribute]
      return entity
    }
    let model = NSManagedObjectModel()
    model.entities = storedKeys.map { entity($0.key, $0.value, $0.key.hasPrefix("Cached") ? .UUIDAttributeType : .stringAttributeType) }
    let container = NSPersistentContainer(name: "Test", managedObjectModel: model)
    try container.persistentStoreCoordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil)
    return container.viewContext
  }

  @Test func storedListsAndDraftsGoWithTheirAccount() throws {
    let context = try draftContext()
    let account = credential(first), other = credential(second)
    for account in [account, other] {
      let draft = try #require(ScreenAccount(account)?.draftKeys(for: "example").first)
      for (name, key) in storedKeys {
        NSEntityDescription.insertNewObject(forEntityName: name, into: context).setValue(name.hasPrefix("Cached") ? account.id as Any : draft, forKey: key)
      }
    }
    try context.save()
    AccountOwners.deleteStoredRows(for: account.id, in: context)
    for (name, key) in storedKeys {
      let left = try context.fetch(NSFetchRequest<NSManagedObject>(entityName: name)).map { "\($0.value(forKey: key) ?? "")" }
      #expect(left.count == 1)
      #expect(left.first?.contains(other.id.uuidString) == true)
    }
  }

  @Test func aCredentialLinkEditsTheSelectedAccountOfItsApp() {
    let first = credential(first), second = credential(second)
    let manager = RedditCredentialsManager(credentials: [first, second])
    withSelection(second.id) {
      #expect(manager.account(forAPIApp: "placeholder-client-id") == second)
      #expect(manager.account(forAPIApp: "placeholder-other-client") == nil)
    }
    let web = RedditCredential.web("reddit_session=placeholder")
    let signedOut = RedditCredential(signIn: .signedOut(.apiKey(.init(id: "placeholder-client-id"))))
    let mixed = RedditCredentialsManager(credentials: [web, first, signedOut])
    withSelection(web.id) {
      #expect(mixed.account(forAPIApp: "placeholder-client-id") == signedOut)
    }
  }
}

@MainActor
struct InboxSignInTests {
  private let api = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant", userName: "Placeholder-User")
  private let web = RedditCredential.web("reddit_session=placeholder", userName: "placeholder-user")
  private let other = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-other-grant", userName: "placeholder-other")

  @Test func twoSignInsOfOneUserAreCheckedOnce() {
    let unknown = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-unknown-grant")
    let accounts = [api, other, unknown, web]
    #expect(InboxNotificationPlan.signInsByUser(accounts, preferring: nil) == [[api, web], [other], [unknown]])
    #expect(InboxNotificationPlan.signInsByUser(accounts, preferring: web.id) == [[web, api], [other], [unknown]])
  }

  @Test func whatWasAnnouncedForOneSignInIsNotAnnouncedForTheOther() throws {
    let apiBaseline = try InboxNotificationPlan.baselineKey(for: #require(api.authorizationID))
    let webBaseline = try InboxNotificationPlan.baselineKey(for: #require(web.authorizationID))
    var settings = InboxNotificationDefSettings(enabled: true, notifiedIDs: ["\(api.id.uuidString):t1_a", "\(web.id.uuidString):t1_a", "\(other.id.uuidString):t1_a", "\(api.id.uuidString):t1_b"], baselinedAccounts: [apiBaseline])
    settings.merge([api], into: web)
    #expect(settings.notifiedIDs == ["\(web.id.uuidString):t1_a", "\(other.id.uuidString):t1_a", "\(web.id.uuidString):t1_b"])
    #expect(settings.baselinedAccounts == [webBaseline])
    settings.forget(web)
    #expect(settings.notifiedIDs == ["\(other.id.uuidString):t1_a"])
    #expect(settings.baselinedAccounts.isEmpty)
  }

  @Test func readingUnderEitherSignInLowersTheSameBadge() throws {
    let apiAuthorization = try #require(api.authorizationID), webAuthorization = try #require(web.authorizationID)
    var badge = InboxBadge()
    badge.add([api, web], unread: 3)
    badge.add([other], unread: 1)
    #expect(badge.total == 4)
    let changedByWeb = badge.apply(.delta(-1), for: webAuthorization)
    let changedByAPI = badge.apply(.delta(-1), for: apiAuthorization)
    #expect(changedByWeb && changedByAPI)
    #expect(badge.total == 2)
    badge.forget(web.id)
    #expect(badge.total == 2)
    badge.forget(api.id)
    #expect(badge.total == 1)
    let changedAfterLogout = badge.apply(.readAll, for: apiAuthorization)
    #expect(!changedAfterLogout)
  }
}
