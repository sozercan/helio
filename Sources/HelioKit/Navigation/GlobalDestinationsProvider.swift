import SwiftUI
import WhatsNewKit

struct GlobalDestinationsProvider<C: View>: View {
  @Environment(\.nav) private var nav

  @ViewBuilder var content: () -> C
  var body: some View {
    @Bindable var nav = nav
    content()
      .replyModalPresenter()
      .duoSheet(item: $nav.presentingSheet, supportsPair: \.supportsDuo) { data in
        Group {
          switch data {
          case let .editingCredential(draft): CredentialEditStack(draft: draft).id("editing-credential-view-\(draft.id)")
          case .onboarding: Onboarding().interactiveDismissDisabled(true)
          case .whatsNew:
            if let release = getCurrentChangelog().first {
              WhatsNewView(whatsNew: release)
            }
          case let .redditSignIn(cred): NavigationStack { RedditWebLoginView(credential: cred ?? RedditCredential(), showsCancel: true) }
          case let .selectText(text): SelectableTextSheet(markdown: text)
          case let .translateText(text): TranslationSheet(sourceText: text)
          case let .report(post, account): ReportPostSheet(post: post, account: account)
          case let .crosspost(post, account, place): CrosspostSheet(post: post, account: account).environment(\.navPlace, place)
          case let .submitPost(subreddit, account, place): SubmitPostSheet(subreddit: subreddit, account: account).environment(\.navPlace, place)
          case let .userTag(name): UserTagSheet(username: name)
          case let .composeMessage(name, account): ComposeMessageSheet(mode: .new(recipient: name), account: account) { InboxRefreshSignal.shared.request() }
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.themeSurface, .sheet)
        .environment(\.navPlace, nav.frontPlace)
      }
  }
}
