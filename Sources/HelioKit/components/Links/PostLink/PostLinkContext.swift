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
  var post: Post
  var body: some View {
    ForEach(allPostSwipeActions) { action in
      let active = action.active(post)
      if action.enabled(post) {
        Button {
          Task(priority: .background) {
            await action.action(post)
          }
        } label: {
          Label(active ? "Undo \(action.label.lowercased())" : action.label, systemImage: active ? action.icon.active : action.icon.normal)
            .foregroundColor(action.bgColor.normal == "353439" ? action.color.normal == "FFFFFF" ? Color.accentColor : Color.hex(action.color.normal) : Color.hex(action.bgColor.normal))
        }
      }
    }

    if let selftext = post.data?.selftext, !selftext.isEmpty {
      Button {
        Nav.present(.selectText(selftext))
      } label: { Label("Select Text", systemImage: "selection.pin.in.out") }
    }

    if let data = post.data, !data.title.isEmpty {
      Button {
        Nav.present(.translateText(OnDeviceTranslation.postTranslationText(title: data.title, selftext: data.selftext)))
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
          Nav.present(.crosspost(post))
        }
        Button("Report…", systemImage: "flag") {
          Nav.present(.report(post))
        }
        if PostModerationMenu.canBlock(author: data.author) {
          Button("Tag u/\(data.author)…", systemImage: "tag") {
            Nav.present(.userTag(data.author))
          }
          Menu {
            Button("Block u/\(data.author)", systemImage: "hand.raised", role: .destructive) {
              Task { await PostModerationMenu.block(data.author) }
            }
          } label: {
            Label("Block u/\(data.author)", systemImage: "hand.raised")
          }
        }
      }
    }
  }
}
