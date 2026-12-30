import SwiftUI

struct PostFloatingPill: View {
  var post: Post
  var showUpVoteRatio: Bool
  var compact: Bool = false

  var inline = false

  @Environment(\.replyModal) private var replies
  @State private var hapticTrigger = 0
  @Environment(\.useTheme) private var selectedTheme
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

  private func vote(_ action: RedditAPI.VoteAction) {
    hapticTrigger += 1
    Task(priority: .background) { _ = await post.vote(action, account: account?.credential) }
  }

  private func inlineBar(_ data: PostData, permalink: String) -> some View {
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        InlineActionButton(icon: "arrow.up", label: "Upvote", selected: data.likes == true, selectedFill: selectedTheme.posts.badge.voteColor(true, neutral: .upvoteText)) { vote(.up) }
        InlineActionButton(icon: "arrow.down", label: "Downvote", selected: data.likes == false, selectedFill: selectedTheme.posts.badge.voteColor(false, neutral: .downvoteText)) { vote(.down) }
        InlineActionButton(icon: saveIcon(data), label: saveLabel(data), selected: data.saved) { toggleSave() }
        InlineActionButton(icon: "arrowshape.turn.up.left", label: "Reply") {
          replies.subject = .init(target: .post(post), account: account)
        }
        InlineActionButton(icon: "square.and.arrow.up", label: "Share") {
          ShareUtils.shareItem(item: permalink)
        }
      }
      WDivider()
    }
    .appSensoryFeedback(.impact(weight: .medium), trigger: hapticTrigger)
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
  var icon: String
  var label: LocalizedStringKey
  var selected = false
  var selectedFill: Color?
  var action: () -> Void
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    let fill = selected ? selectedFill : nil
    Button(action: action) {
      Image(systemName: icon)
        .font(.system(size: 20, weight: .regular))
        .foregroundStyle(fill?.readableSymbolColor(in: colorScheme) ?? Color.accentColor)
        .contentTransition(.symbolEffect(.replace))
        .frame(width: VoteButton.glassSize, height: VoteButton.glassSize)
        .background(fill ?? .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .frame(maxWidth: .infinity, minHeight: VoteButton.hitSize)
        .contentShape(Rectangle())
        .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
    .buttonStyle(.plain)
    .hoverEffect(.highlight)
    .accessibilityLabel(label)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}
