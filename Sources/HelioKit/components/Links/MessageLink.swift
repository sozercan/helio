import Defaults
import SwiftUI

struct MessageLink: View {
  @Environment(\.nav) private var nav
  var message: Message
  @Environment(\.composeMessage) private var composeMessage
  @Environment(\.inboxReadAll) private var readAll

  private var isOwn: Bool {
    guard let author = message.data?.author, let me = RedditCredentialsManager.profile.user?.data?.name ?? RedditCredentialsManager.shared.selectedCredential?.userName, !me.isEmpty else { return false }
    return author.caseInsensitiveCompare(me) == .orderedSame
  }

  private var reply: (() -> Void)? {
    guard let composeMessage, message.data?.commentDestination == nil, message.data?.name?.hasPrefix("t4_") == true, !isOwn else { return nil }
    return { composeMessage(.reply(message)) }
  }

  var body: some View {
    if let data = message.data {
      let destination = data.commentDestination
      HStack(alignment: .top) {
        Image(systemName: icon(data, isComment: destination != nil))
          .fontSize(24, .bold)
          .foregroundStyle(iconColor(data, isComment: destination != nil))
        VStack(alignment: .leading, spacing: 2) {
          if destination != nil, let subreddit = data.subreddit {
            Text("**u/\(data.author ?? "[deleted]")** \(action(data)) in **r/\(subreddit)**")
          } else {
            Text(data.subject ?? "Message").fontWeight(.semibold)
            if isOwn, let dest = data.dest {
              Text("to **\(dest.hasPrefix("#") ? dest : "u/\(dest)")**").fontSize(14).opacity(0.75)
            } else if let sender = sender(data) {
              Text("from **\(sender)**").fontSize(14).opacity(0.75)
            }
          }
          Text((data.body ?? "").md()).lineLimit(destination == nil ? nil : 2).fontSize(15).opacity(0.75)
        }
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .frame(maxWidth: .infinity, alignment: .topLeading)
      .themedListRowLikeBG()
      .hairlineRowSeparator()
      .compositingGroup()
      .opacity(!(data.new ?? false) ? 0.65 : 1)
      .contentShape(Rectangle())
      .swipyUI(
        onTap: {
          message.markReadIfNew()
          if let destination {
            nav.to(destination)
          } else {
            reply?()
          }
        },
        actionsSet: SwipeActionsSet(
          id: "message-link-actions",
          leftFirst: AnySwipeAction(NoneAction()),
          leftSecond: AnySwipeAction(NoneAction()),
          rightFirst: AnySwipeAction(ToggleReadMessageAction()),
          rightSecond: AnySwipeAction(NoneAction()),
        ),
        entity: message,
      )
      .contextMenu {
        if let reply {
          Button("Reply", systemImage: "arrowshape.turn.up.left", action: reply)
        }
        Button(readToggleTitle(data), systemImage: (data.new ?? false) ? "envelope.open" : "envelope.badge") {
          Task { _ = await message.toggleRead() }
        }
      }
      .accessibilityAction(named: Text(readToggleTitle(data))) {
        Task { _ = await message.toggleRead() }
      }
      .task(id: readAll) {
        guard let data = message.data, readAll.applies(to: data, currentAuthorization: RedditCredentialsManager.shared.selectedCredential?.authorizationID) else { return }
        message.data?.helioReadAllGeneration = readAll.generation
        if message.data?.new == true, (message.data?.created_utc ?? 0) <= readAll.cutoff {
          withAnimation { message.data?.new = false }
        }
      }
    }
  }

  private func readToggleTitle(_ data: MessageData) -> String {
    (data.new ?? false) ? "Mark as Read" : "Mark as Unread"
  }

  private func action(_ data: MessageData) -> String {
    switch data.type {
    case "post_reply": "commented on your post"
    case "username_mention": "mentioned you"
    default: "replied to your comment"
    }
  }

  private func sender(_ data: MessageData) -> String? {
    if let author = data.author {
      return "u/\(author)"
    }
    return data.subreddit_name_prefixed ?? data.subreddit.map { "r/\($0)" }
  }

  private func icon(_ data: MessageData, isComment: Bool) -> String {
    guard isComment else { return "envelope.circle.fill" }
    return data.type == "post_reply" ? "message.circle.fill" : "arrowshape.turn.up.left.circle.fill"
  }

  private func iconColor(_ data: MessageData, isComment: Bool) -> Color {
    guard isComment else { return Color.orange }
    return data.type == "post_reply" ? Color.accentColor : Color.green
  }
}
