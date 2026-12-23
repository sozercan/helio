import CoreData

extension CachedSub {
  static func joinedCommunities(credentialID: UUID, favoritesOnly: Bool = false) -> NSPredicate {
    NSCompoundPredicate(andPredicateWithSubpredicates: [
      NSPredicate(format: "helioCredentialID == %@ AND user_is_subscriber == YES", credentialID as CVarArg),
      NSPredicate(format: "display_name == nil OR NOT display_name BEGINSWITH[c] %@", SubredditName.profilePrefix),
    ] + (favoritesOnly ? [NSPredicate(format: "user_has_favorited == YES")] : []))
  }
}
