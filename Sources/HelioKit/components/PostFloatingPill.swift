import SwiftUI

struct PostFloatingPill: View {
  var post: Post
  var subreddit: Subreddit
  var updateComments: (() -> Void)?
  var showUpVoteRatio: Bool
  var compact: Bool = false

  var inline = false

  @State private var showReplyModal = false
  @State private var hapticTrigger = 0

  private func saveLabel(_ data: PostData) -> String {
    data.saved ? "Unsave" : "Save"
  }

  private func saveIcon(_ data: PostData) -> String {
    data.saved ? "bookmark.fill" : "bookmark"
  }

  private func toggleSave() {
    Task { await post.saveToggle() }
  }

  private func vote(_ action: RedditAPI.VoteAction) {
    hapticTrigger += 1
    Task(priority: .background) { _ = await post.vote(action) }
  }

  private func inlineBar(_ data: PostData, permalink: String) -> some View {
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        InlineActionButton(icon: "arrow.up", label: "Upvote", activeColor: data.likes == true ? .upvote : nil) { vote(.up) }
        InlineActionButton(icon: "arrow.down", label: "Downvote", activeColor: data.likes == false ? .downvote : nil) { vote(.down) }
        InlineActionButton(icon: saveIcon(data), label: saveLabel(data), activeColor: data.saved ? .green : nil) { toggleSave() }
        InlineActionButton(icon: "arrowshape.turn.up.left", label: "Reply", activeColor: nil) {
          withAnimation(spring) { showReplyModal = true }
        }
        InlineActionButton(icon: "square.and.arrow.up", label: "Share", activeColor: nil) {
          ShareUtils.shareItem(item: permalink)
        }
      }
      WDivider()
    }
    .sensoryFeedback(.impact(weight: .medium), trigger: hapticTrigger)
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
                    showReplyModal = true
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
                    showReplyModal = true
                  }
                }
              }
            }

            VotesCluster(votesKit: data.votesKit, voteAction: post.vote, vertical: false, showUpVoteRatio: showUpVoteRatio)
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
    .sheet(isPresented: $showReplyModal) {
      ReplyModalPost(post: post, updateComments: updateComments)
    }
  }
}

private struct InlineActionButton: View {
  var icon: String
  var label: String
  var activeColor: Color?
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: icon)
        .font(.system(size: 20, weight: .regular))
        .foregroundStyle(activeColor ?? Color.accentColor)
        .contentTransition(.symbolEffect(.replace))
        .frame(maxWidth: .infinity, minHeight: VoteButton.hitSize)
        .contentShape(Rectangle())
        .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
    .buttonStyle(.plain)
    .hoverEffect(.highlight)
    .accessibilityLabel(label)
    .accessibilityAddTraits(activeColor == nil ? [] : .isSelected)
  }
}
