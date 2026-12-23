import SwiftUI

struct ComposeMessageSheet: View {
  enum Mode: Equatable {
    case new(recipient: String)
    case reply(Message)

    static func == (lhs: Mode, rhs: Mode) -> Bool {
      switch (lhs, rhs) {
      case let (.new(l), .new(r)): l == r
      case let (.reply(l), .reply(r)): l.id == r.id
      default: false
      }
    }
  }

  var mode: Mode
  var sent: () -> Void = {}

  @Environment(\.dismiss) private var dismiss
  @State private var recipient = ""
  @State private var subject = ""
  @State private var text = ""
  @State private var sending = false
  @State private var account: ComposerAccount?
  @State private var error: String?

  init(mode: Mode, account: ComposerAccount?, sent: @escaping () -> Void = {}) {
    self.mode = mode
    _account = State(initialValue: account)
    self.sent = sent
  }

  private var isReply: Bool {
    if case .reply = mode {
      return true
    }
    return false
  }

  private var canSend: Bool {
    let hasBody = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    if isReply {
      return hasBody
    }
    return hasBody && !Self.cleanedRecipient(recipient).isEmpty && !subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  static func cleanedRecipient(_ name: String) -> String {
    var cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
    for prefix in ["/u/", "u/"] where cleaned.lowercased().hasPrefix(prefix) {
      cleaned = String(cleaned.dropFirst(prefix.count))
      break
    }
    return cleaned
  }

  var body: some View {
    NavigationStack {
      Form {
        account?.label
        switch mode {
        case .new:
          Section {
            TextField("Username", text: $recipient)
              .textInputAutocapitalization(.never)
              .autocorrectionDisabled()
            TextField("Subject", text: $subject)
          }
        case let .reply(message):
          Section("Replying to") {
            VStack(alignment: .leading, spacing: 4) {
              Text(message.data?.subject ?? "Message").fontWeight(.semibold)
              if let author = message.data?.author {
                Text("u/\(author)").font(.caption)
              }
              Text((message.data?.body ?? "").inline)
                .foregroundStyle(.secondary)
            }
          }
        }
        Section {
          TextEditor(text: $text)
            .frame(minHeight: 180)
        }
        if let error {
          Section {
            Text(error).foregroundStyle(.red)
          }
        }
      }
      .disabled(sending)
      .navigationTitle(isReply ? "Reply" : "New Message")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
            .disabled(sending)
        }
        ToolbarItem(placement: .confirmationAction) {
          if sending {
            ProgressView()
          } else {
            Button("Send") {
              guard !sending else { return }
              sending = true
              Task { await send() }
            }
            .disabled(account?.currentCredential == nil || !canSend)
          }
        }
      }
      .interactiveDismissDisabled(sending || !text.isEmpty)
    }
    .commandTarget(CommandTargets.Target(kind: .modal))
    .onAppear {
      if case let .new(initial) = mode, recipient.isEmpty {
        recipient = initial
      }
    }
  }

  private func send() async {
    sending = true
    error = nil
    defer { sending = false }
    guard let credential = account?.currentCredential else { return }
    switch mode {
    case .new:
      switch await RedditAPI.shared.composeMessage(to: Self.cleanedRecipient(recipient), subject: subject, text: text, altCredential: credential) {
      case .sent:
        sent()
        dismiss()
      case let .rejected(message):
        error = message
      case .failed:
        error = String(localized: "Couldn't send your message. Try again.")
      }
    case let .reply(message):
      guard let fullname = message.data?.name else { return }
      switch await RedditAPI.shared.replyToMessage(fullname, text: text, altCredential: credential) {
      case .sent:
        sent()
        dismiss()
      case let .rejected(message):
        error = message
      case .failed:
        error = String(localized: "Couldn't send your reply. Try again.")
      }
    }
  }
}
