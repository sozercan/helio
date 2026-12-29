import Foundation

@MainActor
func cleanCredentialOrphanEntities() {
  guard !RedditCredentialsManager.shared.savedAccountsAreUnreadable else { return }
  let orphaned = NSCompoundPredicate(andPredicateWithSubpredicates: RedditCredentialsManager.shared.credentials.map {
    NSPredicate(format: "helioCredentialID != %@", $0.id as CVarArg)
  })
  deleteEntities(named: "CachedSub", matching: orphaned)
  deleteEntities(named: "CachedMulti", matching: orphaned)
}
