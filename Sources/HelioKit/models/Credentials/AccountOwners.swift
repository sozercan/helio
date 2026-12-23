import CoreData
import Defaults
import Foundation
import os

extension Defaults.Keys {
  static let accountOwners = Key<[String: RedditUser]>("accountOwners", default: [:])
}

@MainActor
struct AccountOwners {
  let load: @MainActor () -> [String: RedditUser]
  let save: @MainActor ([String: RedditUser]) -> Void
  let forgetData: @MainActor (RedditCredential) -> Void

  static let live = AccountOwners(load: { Defaults[.accountOwners] }, save: { Defaults[.accountOwners] = $0 }, forget: { account in
    forgetState(of: account)
    deleteStoredRows(for: account.id, in: PersistenceController.shared.container.viewContext)
  })

  static func forgetState(of account: RedditCredential) {
    RecentlyReadStore.shared.clear(accountID: account.id)
    ReadingSessionStore.clear(accountID: account.id)
    for window in WindowState.windows {
      window.nav.forgetVisitedFeeds(for: account.id)
    }
    HiddenContent.shared.forget(account.id)
    Defaults[.subsSyncedAt] = Defaults[.subsSyncedAt].filter { !$0.key.hasPrefix(account.id.uuidString) }
    InboxNotifier.shared.forget(account)
  }

  init(load: @escaping @MainActor () -> [String: RedditUser], save: @escaping @MainActor ([String: RedditUser]) -> Void, forget: @escaping @MainActor (RedditCredential) -> Void) {
    self.load = load
    self.save = save
    forgetData = forget
  }

  func settle(_ account: RedditCredential) {
    guard let user = account.user else { return }
    if let owner = load()[account.id.uuidString], !owner.isSame(as: user) {
      forgetData(account)
    }
    record(account)
  }

  func record(_ account: RedditCredential) {
    var owners = load()
    guard owners[account.id.uuidString] != account.user else { return }
    owners[account.id.uuidString] = account.user
    save(owners)
  }

  func forget(_ account: RedditCredential) {
    forgetData(account)
    var owners = load()
    if owners.removeValue(forKey: account.id.uuidString) != nil {
      save(owners)
    }
  }

  static func deleteStoredRows(for accountID: UUID, in context: NSManagedObjectContext) {
    let cached = NSPredicate(format: "helioCredentialID == %@", accountID as CVarArg)
    let draftPrefix = ComposerAccount.draftKeyPrefix(for: accountID)
    let rows = [
      ("CachedSub", cached),
      ("CachedMulti", cached),
      ("PostDraft", NSPredicate(format: "subredditName BEGINSWITH %@", draftPrefix)),
      ("ReplyDraft", NSPredicate(format: "thingID BEGINSWITH %@", draftPrefix)),
    ]
    context.performAndWait {
      do {
        for (entity, predicate) in rows {
          let request = NSFetchRequest<NSManagedObject>(entityName: entity)
          request.predicate = predicate
          try context.fetch(request).forEach(context.delete)
        }
        if context.hasChanges {
          try context.save()
        }
      } catch {
        Logger(subsystem: "com.sertacozercan.helio", category: "Credentials").error("Couldn't delete an account's saved lists and drafts: \(error.localizedDescription)")
      }
    }
  }
}
