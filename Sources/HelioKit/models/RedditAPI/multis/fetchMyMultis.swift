import Alamofire
@preconcurrency import CoreData
import Foundation
import os
import Synchronization

extension RedditAPI {
  private static let multisFetchChains = Mutex<[UUID: Task<Bool, Never>]>([:])

  static func runMultisFetchSerially(for account: UUID, _ operation: @escaping @Sendable () async -> Bool) async -> Bool {
    let task = multisFetchChains.withLock { chains in
      let previous = chains[account]
      let next = Task {
        _ = await previous?.value
        return await operation()
      }
      chains[account] = next
      return next
    }
    return await task.value
  }

  func fetchMyMultis(account: RedditCredential? = nil) async -> Bool {
    let persistence = await MainActor.run {
      (account ?? RedditCredentialsManager.shared.selectedCredential).flatMap { AccountListPersistence(account: $0) }
    }
    guard let persistence else { return false }
    return await Self.runMultisFetchSerially(for: persistence.credential.id) {
      await self.performMultisFetch(persistence)
    }
  }

  private func performMultisFetch(_ persistence: AccountListPersistence) async -> Bool {
    let snapshot = await persistence.captureSnapshot()
    let params = FetchMyMultisPayload()
    switch await self.doRequest("\(RedditAPI.redditApiURLBase)/api/multi/mine", method: .get, params: params, paramsLocation: .queryString, decodable: [MultiContainerResponse].self, altCredential: persistence.credential) {
    case let .success(data):
      return await persistence.replaceMultis(with: data.compactMap(\.data), snapshot: snapshot)
    case let .failure(error):
      Logger(subsystem: "com.sertacozercan.helio", category: "AccountListSync")
        .error("Failed to fetch multis: \(error.localizedDescription)")
      return false
    }
  }

  @MainActor
  func updateMultisInCoreData(
    with data: [MultiContainerResponse],
    account: RedditCredential,
    credentialsManager: RedditCredentialsManager = .shared,
    context: NSManagedObjectContext? = nil,
  ) async -> Bool {
    guard let persistence = AccountListPersistence(account: account, credentialsManager: credentialsManager, context: context) else { return false }
    return await persistence.replaceMultis(with: data.compactMap(\.data))
  }

  struct FetchMyMultisPayload: Codable {
    var expand_srs = true
    var raw_json = 1
  }

  struct MultiContainerResponse: Codable {
    let kind: String?
    var data: MultiData?
  }
}
