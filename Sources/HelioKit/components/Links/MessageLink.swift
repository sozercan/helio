import SwiftUI

struct MessageLink: View {
  @Environment(\.nav) private var nav
  @Environment(\.navPlace) private var navPlace
  var message: Message
  @Environment(\.composeMessage) private var composeMessage
  @Environment(\.inspectMessage) private var inspectMessage
  @Environment(\.inboxReadAll) private var readAll
  @Environment(\.screenAccount) private var account

  private var isOwn: Bool {
    account?.user?.isNamed(message.data?.author) == true
  }

  private var reply: (() -> Void)? {
    guard let composeMessage, message.identity.kind == .message, !isOwn else { return nil }
    return { composeMessage(.reply(message)) }
  }

  var body: some View {
    if let data = message.data {
      let item = InboxItem(data)
      let destination = item.threadInContext
      let symbol = Self.symbol(item)
      HStack(alignment: .top) {
        Image(systemName: symbol.name)
          .fontSize(24, .bold)
          .foregroundStyle(symbol.color)
        VStack(alignment: .leading, spacing: 2) {
          if destination != nil, let subreddit = data.subreddit {
            Text("**u/\(data.author ?? Author.deleted.label)** \(Self.action(item)) in **r/\(subreddit)**")
          } else {
            Text(data.subject ?? String(localized: "Message")).fontWeight(.semibold)
            if isOwn, let dest = data.dest {
              Text("to **\(dest.hasPrefix("#") ? dest : "u/\(dest)")**").fontSize(14).opacity(0.75)
            } else if let sender = sender(data) {
              Text("from **\(sender)**").fontSize(14).opacity(0.75)
            }
          }
          let body = data.body ?? ""
          Text(destination == nil ? body.inline : body.inlineExcerpt).lineLimit(destination == nil ? nil : 2).fontSize(15).opacity(0.75)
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
          message.markReadIfNew(account: account?.credential)
          if let destination {
            nav.to(destination, from: navPlace)
          } else if let inspectMessage {
            nav[.inbox].fullPath = []
            inspectMessage.wrappedValue = message
          } else {
            reply?()
          }
        },
        actionsSet: SwipeActionsSet<MessageSwipe>(id: "message-link-actions", rightFirst: .toggleRead),
        entity: message,
      )
      .contextMenu {
        if let reply {
          Button("Reply", systemImage: "arrowshape.turn.up.left", action: reply)
        }
        Button(readToggleTitle(data), systemImage: (data.new ?? false) ? "envelope.open" : "envelope.badge") {
          Task { await message.toggleRead(account: account?.credential) }
        }
      }
      .accessibilityAction(named: Text(readToggleTitle(data))) {
        Task { await message.toggleRead(account: account?.credential) }
      }
      .task(id: readAll) {
        guard let data = message.data, readAll.applies(to: data, currentAuthorization: account?.authorization) else { return }
        message.data?.helioReadAllGeneration = readAll.generation
        if message.data?.new == true, (message.data?.created_utc ?? 0) <= readAll.cutoff {
          withAnimation { message.data?.new = false }
        }
      }
    }
  }

  private func readToggleTitle(_ data: MessageData) -> LocalizedStringKey {
    (data.new ?? false) ? "Mark as Read" : "Mark as Unread"
  }

  private static func symbol(_ item: InboxItem) -> (name: String, color: Color) {
    switch item {
    case .privateMessage, .comment(_, _, in: nil): ("envelope.circle.fill", .orange)
    case .comment(_, .postReply, _): ("message.circle.fill", .accentColor)
    case .comment: ("arrowshape.turn.up.left.circle.fill", .green)
    }
  }

  private static func action(_ item: InboxItem) -> String {
    switch item {
    case .comment(_, .postReply, _): "commented on your post"
    case .comment(_, .mention, _): "mentioned you"
    case .comment, .privateMessage: "replied to your comment"
    }
  }

  private func sender(_ data: MessageData) -> String? {
    if let author = data.author {
      return "u/\(author)"
    }
    return data.subreddit_name_prefixed ?? data.subreddit.map { "r/\($0)" }
  }
}
