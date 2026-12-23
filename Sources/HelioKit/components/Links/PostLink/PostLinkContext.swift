import SwiftUI

struct PostLinkContextPreview: View {
  weak var post: Post?
  weak var sub: Subreddit?
  var body: some View {
    if let post, let sub {
      NavigationStack { PostView(post: post, subreddit: sub, forceCollapse: true, isPreview: true) }
    }
  }
}

struct PostLinkContext: View {
  @Environment(\.nav) private var nav
  @Environment(\.screenAccount) private var account
  @Environment(\.navPlace) private var navPlace
  var post: Post
  var body: some View {
    OpenInNewWindowButton(route: post.data.map { _ in .post(PostRef(post)) })

    SwipeMenu(actions: PostSwipe.allCases, entity: post)

    if let selftext = post.data?.selftext, !selftext.isEmpty {
      Button {
        nav.present(.selectText(selftext))
      } label: { Label("Select Text", systemImage: "selection.pin.in.out") }
    }

    if let data = post.data, !data.title.isEmpty {
      Button {
        nav.present(.translateText(OnDeviceTranslation.postTranslationText(title: data.title, selftext: data.selftext)))
      } label: { Label("Translate", systemImage: "translate") }
    }

    if let data = post.data, data.can_mod_post == true {
      Menu {
        ModerationMenuItems(target: .post(post))
      } label: {
        Label("Moderate", systemImage: "shield.lefthalf.filled")
      }
    }

    if let data = post.data {
      Section {
        Button("Crosspost…", systemImage: "arrow.triangle.branch") {
          nav.present(.crosspost(post, account, from: navPlace))
        }
        Button("Report…", systemImage: "flag") {
          nav.present(.report(post, account))
        }
        if PostModerationMenu.canBlock(Author(data.author), account: account) {
          Button("Tag u/\(data.author)…", systemImage: "tag") {
            nav.present(.userTag(data.author))
          }
          Menu {
            Button("Block u/\(data.author)", systemImage: "hand.raised", role: .destructive) {
              Task { await PostModerationMenu.block(data.author, account: account?.credential) }
            }
          } label: {
            Label("Block u/\(data.author)", systemImage: "hand.raised")
          }
        }
      }
    }
  }
}
