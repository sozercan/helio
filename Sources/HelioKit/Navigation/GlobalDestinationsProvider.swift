import Defaults
import SwiftUI
import WhatsNewKit

struct GlobalDestinationsProvider<C: View>: View {
  @Environment(\.nav) private var nav

  @ViewBuilder var content: () -> C
  var body: some View {
    @Bindable var nav = nav
    content()
      .replyModalPresenter()
      .sheet(item: $nav.presentingSheet) { data in
        GeometryReader { geo in
          Group {
            switch data {
            case let .editingCredential(cred): CredentialEditStack(credential: cred).id("editing-credential-view-\(cred.id)")
            case .onboarding: Onboarding().interactiveDismissDisabled(true)
            case .whatsNew:
              if let release = getCurrentChangelog().first {
                WhatsNewView(whatsNew: release)
              }
            case let .redditSignIn(cred): NavigationStack { RedditWebLoginView(credential: cred ?? RedditCredential(), showsCancel: true) }
            case let .selectText(text): SelectableTextSheet(markdown: text)
            case let .translateText(text): TranslationSheet(sourceText: text)
            case let .report(post): ReportPostSheet(post: post)
            case let .crosspost(post): CrosspostSheet(post: post)
            case let .userTag(name): UserTagSheet(username: name)
            case let .composeMessage(name): ComposeMessageSheet(mode: .new(recipient: name), account: .selected) { InboxRefreshSignal.shared.request() }
            }
          }
          .environment(\.sheetHeight, geo.size.height)
        }
        .coordinateSpace(name: "sheet")
        .environment(\.themeSurface, .sheet)
      }
  }
}
