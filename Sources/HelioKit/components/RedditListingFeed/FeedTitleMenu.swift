import SwiftUI

struct FeedTitleMenu: View {
  @Environment(\.nav) private var nav
  let currentID: String

  var body: some View {
    Picker("Feed", selection: Binding(get: { currentID }, set: { id in
      guard id != currentID else { return }
      nav.selectFeed(.reddit(.subFeed(Subreddit(id: id))), popToFeed: true)
    })) {
      Label("Home", systemImage: "house").tag("home")
      Label("Popular", systemImage: "flame").tag("popular")
      Label("All", systemImage: "globe.americas").tag("all")
      Label("Saved", systemImage: "bookmark").tag(savedKeyword)
    }
    .pickerStyle(.inline)
  }
}

extension View {
  @ViewBuilder
  func feedTitleMenu(for subreddit: Subreddit?) -> some View {
    #if targetEnvironment(macCatalyst)
      self
    #else
      if let id = subreddit?.id, builtInFeedIDs.contains(id) {
        toolbarTitleMenu { FeedTitleMenu(currentID: id) }
      } else {
        self
      }
    #endif
  }
}
