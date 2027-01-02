import SwiftUI

struct PostFloatingPill: View {
  var post: Post
  var showUpVoteRatio: Bool
  var compact: Bool = false

  var inline = false

  @Environment(\.replyModal) private var replies
  @Environment(\.screenAccount) private var account

  private func saveLabel(_ data: PostData) -> LocalizedStringKey {
    data.saved ? "Unsave" : "Save"
  }

  private func saveIcon(_ data: PostData) -> String {
    data.saved ? "bookmark.fill" : "bookmark"
  }

  private func toggleSave() {
    Task { await post.saveToggle(account: account?.credential) }
  }

  private func inlineBar(_ data: PostData, permalink: String) -> some View {
    RowOrStack {
      HStack(spacing: 0) {
        InlineActionButton(icon: "arrowshape.turn.up.left", label: "Reply") {
          replies.subject = .init(target: .post(post), account: account)
        }
        InlineActionButton(icon: saveIcon(data), label: saveLabel(data), selected: data.saved) { toggleSave() }
        InlineActionButton(icon: "square.and.arrow.up", label: "Share") {
          ShareUtils.shareItem(item: permalink)
        }
      }
      .padding(.leading, -InlineActionButton.glyphInset)
      VotesCluster(votesKit: data.votesKit, voteAction: { await post.vote($0, account: account?.credential) }, capsule: .postPage, showUpVoteRatio: false)
    }
    .padding(.vertical, 4)
  }

  var body: some View {
    Group {
      if let data = post.data {
        let permalink = "https://reddit.com\(data.permalink.urlEncoded)"

        if !inline {
          HStack(spacing: 2) {
            if compact {
              Menu {
                Button("Share", systemImage: "square.and.arrow.up") {
                  ShareUtils.shareItem(item: permalink)
                }
                Button(saveLabel(data), systemImage: saveIcon(data)) { toggleSave() }
                Button("Reply", systemImage: "arrowshape.turn.up.left") {
                  withAnimation(spring) {
                    replies.subject = .init(target: .post(post), account: account)
                  }
                }
              } label: {
                Image(systemName: "ellipsis")
                  .frame(width: 44, height: 44)
                  .contentShape(Rectangle())
              }
              .menuStyle(.button)
              .buttonStyle(.plain)
              .accessibilityLabel("Post actions")
              .help("Post actions")
            } else {
              HStack(spacing: -12) {
                LightBoxButton(icon: "square.and.arrow.up", label: "Share") {
                  ShareUtils.shareItem(item: permalink)
                }

                LightBoxButton(icon: saveIcon(data), label: saveLabel(data)) { toggleSave() }

                LightBoxButton(icon: "arrowshape.turn.up.left", label: "Reply") {
                  withAnimation(spring) {
                    replies.subject = .init(target: .post(post), account: account)
                  }
                }
              }
            }

            VotesCluster(votesKit: data.votesKit, voteAction: { await post.vote($0, account: account?.credential) }, vertical: false, showUpVoteRatio: showUpVoteRatio)
              .environment(\.glassVoteButtons, true)
          }
          .padding(.trailing, 14)
          .foregroundStyle(Color.accentColor)
          .floating()
        } else {
          inlineBar(data, permalink: permalink)
        }
      }
    }
    .fontSize(20, .semibold)
  }
}

private struct InlineActionButton: View {
  static let glyphInset: CGFloat = 12

  var icon: String
  var label: LocalizedStringKey
  var selected = false
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: icon)
        .font(.system(size: 17, weight: .medium))
        .foregroundStyle(selected ? Color.accentColor : Color.secondary)
        .contentTransition(.symbolEffect(.replace))
        .frame(width: VoteButton.hitSize, height: VoteButton.hitSize)
        .contentShape(Rectangle())
        .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 10, style: .continuous).inset(by: 5))
    }
    .buttonStyle(.plain)
    .hoverEffect(.highlight)
    .accessibilityLabel(label)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}
