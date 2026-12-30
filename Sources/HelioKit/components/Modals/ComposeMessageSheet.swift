import SwiftUI

struct ComposeMessageSheet: View {
  enum Mode {
    case new(recipient: String)
    case reply(Message)
  }

  var mode: Mode
  var sent: () -> Void = {}

  @Environment(\.dismiss) private var dismiss
  @State private var recipient = ""
  @State private var subject = ""
  @State private var text = ""
  @State private var quote: String?
  @State private var preview = false
  @State private var sending = false
  @State private var account: ScreenAccount?
  @State private var error: String?

  init(mode: Mode, account: ScreenAccount?, sent: @escaping () -> Void = {}) {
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
    DuoComposer { paired in
      editor(paired: paired)
    } companion: {
      VStack(spacing: 12) {
        if isReply {
          Picker("Show", selection: $preview) {
            Text("Original").tag(false)
            Text("Live Preview").tag(true)
          }.pickerStyle(.segmented)
        } else {
          Text("Live Preview").font(.headline)
        }
        ScrollView {
          VStack(alignment: .leading, spacing: 12) {
            if case let .reply(message) = mode, !preview {
              Text(message.data?.subject ?? String(localized: "Message")).font(.headline)
              if let author = message.data?.author {
                Text("u/\(author)").foregroundStyle(.secondary)
              }
              Quotation(text: message.data?.body?.quotationText ?? "", quote: $quote)
            } else {
              if !subject.isEmpty {
                Text(subject).font(.headline)
              }
              DraftPreview(text: text)
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      .padding()
      .disabled(sending)
    }
    .interactiveDismissDisabled(sending || !text.isEmpty)
    .coversWindow()
    .onAppear {
      if case let .new(initial) = mode, recipient.isEmpty {
        recipient = initial
      }
    }
  }

  private func editor(paired: Bool) -> some View {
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
          if !paired {
            Section("Replying to") {
              VStack(alignment: .leading, spacing: 4) {
                Text(message.data?.subject ?? String(localized: "Message")).fontWeight(.semibold)
                if let author = message.data?.author {
                  Text("u/\(author)").font(.caption)
                }
                Text((message.data?.body ?? "").inline)
                  .foregroundStyle(.secondary)
              }
            }
          }
        }
        Section {
          MDEditor(text: $text, quote: $quote)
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
            .disabled(account?.credential == nil || !canSend)
          }
        }
      }
    }
  }

  private func send() async {
    sending = true
    error = nil
    defer { sending = false }
    guard let credential = account?.credential else { return }
    switch mode {
    case .new:
      switch await RedditAPI.shared.composeMessage(to: Self.cleanedRecipient(recipient), subject: subject, text: text, account: credential) {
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
      switch await RedditAPI.shared.replyToMessage(fullname, text: text, account: credential) {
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
