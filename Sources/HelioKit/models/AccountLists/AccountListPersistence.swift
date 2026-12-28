import CoreData
import Foundation
import os
import Synchronization

@MainActor
struct AccountListPersistence {
  fileprivate struct MutationKey: Hashable {
    let authorization: RedditCredential.AuthorizationID
    let fullname: String
  }

  struct MutationTicket {
    fileprivate let key: MutationKey
    fileprivate let id: UUID
  }

  struct SubscriptionRollback: Sendable {
    fileprivate let authorization: RedditCredential.AuthorizationID
    fileprivate let previous: SubredditData
    fileprivate let requested: Bool
    fileprivate let revision: UInt64

    var previousFavorite: Bool {
      previous.user_has_favorited == true
    }
  }

  struct Snapshot: Sendable {
    fileprivate let authorization: RedditCredential.AuthorizationID
    fileprivate let revision: UInt64
    fileprivate let activeRows: Set<String>
  }

  private struct StateRevisions: Sendable {
    var revision: UInt64 = 0
    var rows: [RedditCredential.AuthorizationID: [String: UInt64]] = [:]
  }

  private final class RevisionLedger: Sendable {
    let value = Mutex(StateRevisions())

    func protectedRows(for snapshot: Snapshot) -> Set<String> {
      let rows = value.withLock { $0.rows[snapshot.authorization] ?? [:] }
      return Set(rows.filter { $0.value > snapshot.revision }.map(\.key)).union(snapshot.activeRows)
    }
  }

  private static let stateRevisions = RevisionLedger()

  func captureSnapshot() -> Snapshot {
    let revision = Self.stateRevisions.value.withLock { $0.revision }
    let active = Self.mutations.keys.filter { $0.authorization == authorization }.map(\.fullname)
    return Snapshot(authorization: authorization, revision: revision, activeRows: Set(active))
  }

  private static var mutations: [MutationKey: UUID] = [:]

  nonisolated let credential: RedditCredential
  private let authorization: RedditCredential.AuthorizationID
  private let credentialsManager: RedditCredentialsManager
  private let context: NSManagedObjectContext?
  private let beforeBulkCommit: (@Sendable () -> Void)?

  init?(
    account: RedditCredential,
    credentialsManager: RedditCredentialsManager = .shared,
    context: NSManagedObjectContext? = nil,
    beforeBulkCommit: (@Sendable () -> Void)? = nil,
  ) {
    guard let authorization = account.authorizationID else { return nil }
    credential = account
    self.authorization = authorization
    self.credentialsManager = credentialsManager
    self.context = context
    self.beforeBulkCommit = beforeBulkCommit
  }

  private var authorizationIsInstalled: Bool {
    credentialsManager.credentials.contains { $0.authorizationID == authorization }
  }

  func beginMutation(fullname: String) -> MutationTicket? {
    guard authorizationIsInstalled else { return nil }
    let key = MutationKey(authorization: authorization, fullname: fullname)
    guard Self.mutations[key] == nil else { return nil }
    let id = UUID()
    Self.mutations[key] = id
    return MutationTicket(key: key, id: id)
  }

  func isCurrent(_ ticket: MutationTicket) -> Bool {
    ticket.key.authorization == authorization && Self.mutations[ticket.key] == ticket.id && authorizationIsInstalled
  }

  func finish(_ ticket: MutationTicket) {
    if Self.mutations[ticket.key] == ticket.id {
      Self.mutations.removeValue(forKey: ticket.key)
    }
  }

  func membership(fullname: String) async -> Membership? {
    let source = context ?? PersistenceController.shared.accountListsContext
    let manager = credentialsManager
    let authorization = authorization
    let credentialID = credential.id
    return await source.perform { () -> Membership? in
      guard manager.containsAuthorization(authorization),
            let coordinator = source.persistentStoreCoordinator, !coordinator.persistentStores.isEmpty
      else { return nil }
      do {
        return try source.fetch(requestForSubreddit(credentialID, fullname: fullname)).membership(fullname: fullname, credentialID: credentialID)
      } catch {
        Logger(subsystem: "com.sertacozercan.helio", category: "AccountListPersistence")
          .error("Failed to read membership baseline: \(error.localizedDescription)")
        return nil
      }
    }
  }

  @discardableResult
  func replaceSubscriptions(with subscriptions: [SubredditData], snapshot: Snapshot? = nil) async -> Bool {
    let snapshot = snapshot ?? captureSnapshot()
    guard snapshot.authorization == authorization else { return false }
    let revisions = Self.stateRevisions
    let credentialID = credential.id
    SubredditFeedDefSettings.learnSubredditNames(Dictionary(subscriptions.compactMap { data in data.identity.community.map { (data.name, $0) } }, uniquingKeysWith: { $1 }))
    return await bulkTransaction { context in
      let request = CachedSub.fetchRequest()
      request.predicate = predicateForAccount(credentialID)
      let existing = try context.fetch(request)

      let protected = revisions.protectedRows(for: snapshot)
      var byID: [String: CachedSub] = [:]
      for sub in existing {
        let id = sub.uuid ?? ""
        if let kept = byID[id] {
          kept.multis = (kept.multis ?? []).union(sub.multis ?? [])
          context.delete(sub)
        } else {
          byID[id] = sub
        }
      }
      for var data in subscriptions {
        data.user_is_subscriber = true
        if protected.contains(data.name), byID[data.name] == nil {
          continue
        }
        let sub = byID[data.name] ?? CachedSub(context: context)
        let currentState = protected.contains(data.name) ? (sub.user_is_subscriber, sub.user_has_favorited) : nil
        sub.update(data: data, credentialID: credentialID)
        if let currentState {
          sub.user_is_subscriber = currentState.0
          sub.user_has_favorited = currentState.1
        }
        byID[data.name] = sub
      }
      let fetchedIDs = Set(subscriptions.map(\.name))
      for (id, sub) in byID where !fetchedIDs.contains(id) && !protected.contains(id) {
        if sub.multis?.isEmpty == false {
          sub.user_is_subscriber = false
        } else {
          context.delete(sub)
        }
      }
      return true
    }
  }

  @discardableResult
  func replaceMultis(with multis: [MultiData], snapshot: Snapshot? = nil) async -> Bool {
    let snapshot = snapshot ?? captureSnapshot()
    guard snapshot.authorization == authorization else { return false }
    let revisions = Self.stateRevisions
    let credentialID = credential.id
    return await bulkTransaction { context in
      let request = CachedMulti.fetchRequest()
      request.predicate = predicateForAccount(credentialID)
      let existing = try context.fetch(request)
      let subRequest = CachedSub.fetchRequest()
      subRequest.predicate = predicateForAccount(credentialID)
      var allSubs = try context.fetch(subRequest)
      var byFullname: [String: CachedSub] = [:]
      byFullname.reserveCapacity(allSubs.count)
      for sub in allSubs {
        if let name = sub.name {
          byFullname[name] = sub
        }
      }

      let protected = revisions.protectedRows(for: snapshot)
      for data in multis {
        var members: Set<CachedSub> = []
        for member in data.subreddits ?? [] {
          guard var sub = member.data else { continue }
          if let cached = byFullname[sub.name] {
            members.insert(cached)
            continue
          }
          if protected.contains(sub.name) {
            sub.user_is_subscriber = false
            sub.user_has_favorited = false
          }
          let inserted = CachedSub(data: sub, context: context, credentialID: credentialID)
          byFullname[sub.name] = inserted
          allSubs.append(inserted)
          members.insert(inserted)
        }
        let multi = existing.first { $0.uuid == data.id } ?? CachedMulti(context: context)
        multi.update(data, subreddits: members, credentialID: credentialID)
      }
      let fetchedIDs = Set(multis.map(\.id))
      for multi in existing where !fetchedIDs.contains(multi.uuid ?? "") {
        context.delete(multi)
      }
      context.processPendingChanges()
      for sub in allSubs where !sub.user_is_subscriber {
        if sub.multis?.contains(where: { !$0.isDeleted }) != true {
          context.delete(sub)
        }
      }
      return true
    }
  }

  @discardableResult
  func setSubscription(_ subscribed: Bool, subreddit: SubredditData, expecting expected: Bool? = nil) async -> Bool {
    let credentialID = credential.id
    let result = await transaction(fullname: subreddit.name) { context -> Bool? in
      let existing = try context.fetch(requestForSubreddit(credentialID, fullname: subreddit.name))
      if let expected, existing.contains(where: \.user_is_subscriber) != expected {
        return nil
      }
      updateSubscription(subscribed, subreddit: subreddit, existing: existing, context: context, credentialID: credentialID)
      return true
    }
    return result != nil
  }

  func optimisticallySetSubscription(_ subscribed: Bool, subreddit: SubredditData, expecting expected: Bool) async -> SubscriptionRollback? {
    let credentialID = credential.id
    let result = await transaction(fullname: subreddit.name) { context -> SubredditData? in
      let existing = try context.fetch(requestForSubreddit(credentialID, fullname: subreddit.name))
      guard existing.contains(where: \.user_is_subscriber) == expected else { return nil }
      var previous = subreddit
      previous.user_is_subscriber = expected
      previous.user_has_favorited = existing.contains(where: \.user_has_favorited)
      updateSubscription(subscribed, subreddit: subreddit, existing: existing, context: context, credentialID: credentialID)
      return previous
    }
    guard let result else { return nil }
    return SubscriptionRollback(authorization: authorization, previous: result.value, requested: subscribed, revision: result.revision)
  }

  @discardableResult
  func rollbackSubscription(_ rollback: SubscriptionRollback) async -> Bool {
    guard rollback.authorization == authorization else { return false }
    let credentialID = credential.id
    let result = await transaction(fullname: rollback.previous.name, expectingRevision: rollback.revision) { context -> Bool? in
      let existing = try context.fetch(requestForSubreddit(credentialID, fullname: rollback.previous.name))
      guard existing.contains(where: \.user_is_subscriber) == rollback.requested else { return nil }
      updateSubscription(rollback.previous.user_is_subscriber == true, subreddit: rollback.previous, existing: existing, context: context, credentialID: credentialID)
      for sub in existing where !sub.isDeleted {
        sub.user_has_favorited = rollback.previousFavorite
      }
      return true
    }
    return result != nil
  }

  @discardableResult
  func setFavorite(_ favorited: Bool, fullname: String, expecting expected: Bool? = nil) async -> Bool {
    let result = await transaction(fullname: fullname) { context -> Bool? in
      let existing = try context.fetch(requestForSubreddit(credential.id, fullname: fullname))
      guard !existing.isEmpty else { return nil }
      if let expected, !existing.allSatisfy({ $0.user_has_favorited == expected }) {
        return nil
      }
      for sub in existing {
        sub.user_has_favorited = favorited
      }
      return true
    }
    return result != nil
  }

  private func bulkTransaction(_ update: @escaping @Sendable (NSManagedObjectContext) throws -> Bool) async -> Bool {
    let context = context ?? PersistenceController.shared.accountListsContext
    let manager = credentialsManager
    let authorization = authorization
    let beforeCommit = beforeBulkCommit
    return await context.perform {
      guard manager.containsAuthorization(authorization) else { return false }
      do {
        guard try update(context) else { return false }
        beforeCommit?()
        let saved = try manager.withCurrentAuthorization(authorization) {
          try context.save()
          return true
        }
        if saved == nil {
          context.rollback()
        }
        return saved ?? false
      } catch {
        context.rollback()
        Logger(subsystem: "com.sertacozercan.helio", category: "AccountListPersistence")
          .error("Failed to persist account lists: \(error.localizedDescription)")
        return false
      }
    }
  }

  private struct LocalWriteResult<Value: Sendable>: @unchecked Sendable {
    let value: Value?
    let revision: UInt64?
    let notification: Notification?
  }

  private func transaction<Value: Sendable>(fullname: String, expectingRevision: UInt64? = nil, _ update: @escaping @Sendable (NSManagedObjectContext) throws -> Value?) async -> (value: Value, revision: UInt64)? {
    let source = context ?? PersistenceController.shared.accountListsContext
    let manager = credentialsManager
    let authorization = authorization
    let revisions = Self.stateRevisions
    let result = await source.perform {
      guard manager.containsAuthorization(authorization), let coordinator = source.persistentStoreCoordinator else {
        return LocalWriteResult<Value>(value: nil, revision: nil, notification: nil)
      }
      if let expectingRevision, revisions.value.withLock({ $0.rows[authorization]?[fullname] }) != expectingRevision {
        return LocalWriteResult<Value>(value: nil, revision: nil, notification: nil)
      }
      let writer = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
      writer.persistentStoreCoordinator = coordinator
      writer.mergePolicy = NSMergePolicy.mergeByPropertyObjectTrump
      let result = writer.performAndWait {
        let saved = Mutex<Notification?>(nil)
        let observer = NotificationCenter.default.addObserver(forName: .NSManagedObjectContextDidSave, object: writer, queue: nil) { notification in
          saved.withLock { $0 = notification }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        do {
          guard let value = try update(writer) else { return LocalWriteResult<Value>(value: nil, revision: nil, notification: nil) }
          let accepted = try manager.withCurrentAuthorization(authorization) {
            try writer.save()
            return revisions.value.withLock { state in
              state.revision += 1
              state.rows[authorization, default: [:]][fullname] = state.revision
              return state.revision
            }
          }
          guard let revision = accepted else {
            writer.rollback()
            return LocalWriteResult<Value>(value: nil, revision: nil, notification: nil)
          }
          return LocalWriteResult(value: value, revision: revision, notification: saved.withLock { $0 })
        } catch {
          writer.rollback()
          Logger(subsystem: "com.sertacozercan.helio", category: "AccountListPersistence")
            .error("Failed to persist account lists: \(error.localizedDescription)")
          return LocalWriteResult<Value>(value: nil, revision: nil, notification: nil)
        }
      }
      if let notification = result.notification {
        source.mergeChanges(fromContextDidSave: notification)
      }
      return result
    }
    if context == nil, let notification = result.notification {
      let view = PersistenceController.shared.container.viewContext
      await view.perform { view.mergeChanges(fromContextDidSave: notification) }
    }
    guard let value = result.value, let revision = result.revision else { return nil }
    return (value, revision)
  }
}

private func updateSubscription(_ subscribed: Bool, subreddit: SubredditData, existing: [CachedSub], context: NSManagedObjectContext, credentialID: UUID) {
  if subscribed {
    var data = subreddit
    data.user_is_subscriber = true
    if existing.isEmpty {
      _ = CachedSub(data: data, context: context, credentialID: credentialID)
    } else {
      for sub in existing {
        sub.user_is_subscriber = true
      }
    }
  } else {
    for sub in existing {
      if sub.multis?.isEmpty == false {
        sub.user_is_subscriber = false
      } else {
        context.delete(sub)
      }
    }
  }
}

private func predicateForAccount(_ credentialID: UUID) -> NSPredicate {
  NSPredicate(format: "helioCredentialID == %@", credentialID as CVarArg)
}

private func requestForSubreddit(_ credentialID: UUID, fullname: String) -> NSFetchRequest<CachedSub> {
  let request = CachedSub.fetchRequest()
  request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [predicateForAccount(credentialID), NSPredicate(format: "uuid == %@", fullname)])
  return request
}
