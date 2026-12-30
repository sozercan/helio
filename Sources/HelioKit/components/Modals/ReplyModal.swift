import CoreData
import Defaults
import SwiftUI

struct EditReplyModalComment: View {
  var comment: Comment
  let account: ScreenAccount?

  func action(text: String, account: RedditCredential) async -> RedditAPI.CommentWriteResult {
    await comment.edit(text, account: account)
  }

  var body: some View {
    ReplyModal(title: String(localized: "Editing"), loadingLabel: String(localized: "Updating..."), submitBtnLabel: String(localized: "Update comment"), draftKey: "edit:\(comment.fullname)", account: account, action: action, text: comment.data?.body.source) {
      EmptyView()
    }
  }
}

struct ReplyModalComment: View {
  var comment: Comment
  let account: ScreenAccount?

  func action(text: String, account: RedditCredential) async -> RedditAPI.CommentWriteResult {
    await comment.reply(text, account: account)
  }

  var body: some View {
    ReplyModal(draftKey: comment.fullname, account: account, action: action, context: .comment(comment)) {
      VStack {
        if let commentHelioData = comment.helioData {
          CommentLink(indentLines: 0, comment: comment, commentHelioData: commentHelioData, hasReplies: commentHelioData.thread?.replies(to: comment).isEmpty == false)
        }
      }
    }
  }
}

struct ReplyModalPost: View {
  var post: Post
  let account: ScreenAccount?

  func action(text: String, account: RedditCredential) async -> RedditAPI.CommentWriteResult {
    await post.reply(text, account: account)
  }

  var body: some View {
    ReplyModal(draftKey: post.data?.name ?? "", account: account, action: action, context: .post(post)) {
      EmptyView()
    }
  }
}

struct ReplyModal<Content: View>: View {
  var loadingLabel: String
  var submitBtnLabel: String
  var draftKey: String
  private let initialText: String
  var title: String
  var action: (String, RedditCredential) async -> RedditAPI.CommentWriteResult
  let content: (() -> Content)?

  @State private var alertExit = false
  @State private var replyText: String
  @Environment(\.dismiss) private var dismiss
  @Environment(\.managedObjectContext) private var viewContext
  @State private var currentDraft: ReplyDraft?
  @State private var discardDraft = false
  @State private var loading = false
  @State private var submitError: String?
  @State private var selection: PresentationDetent = .medium
  @Environment(\.useTheme) private var selectedTheme
  @State private var account: ScreenAccount?
  @State private var offerRecovery = false
  @Environment(\.windowMetrics) private var metrics
  @Environment(\.layoutDirection) private var direction
  @State private var quote: String?
  private let context: ReplyModalInstance.Target?

  init(title: String = String(localized: "Replying"), loadingLabel: String = String(localized: "Commenting..."), submitBtnLabel: String = String(localized: "Send"), draftKey: String, account: ScreenAccount?, action: @escaping (String, RedditCredential) async -> RedditAPI.CommentWriteResult, text: String? = nil, context: ReplyModalInstance.Target? = nil, content: (() -> Content)?) {
    self.context = context
    self.title = title
    self.loadingLabel = loadingLabel
    self.submitBtnLabel = submitBtnLabel
    self.content = content
    self.draftKey = draftKey
    self.initialText = text ?? ""
    self.action = action
    self._account = State(initialValue: account)
    self._replyText = State(initialValue: text ?? "")
  }

  private func storedDraft(keys: [String]) -> ReplyDraft? {
    let request = ReplyDraft.fetchRequest()
    request.predicate = NSPredicate(format: "thingID IN %@", keys)
    request.sortDescriptors = [NSSortDescriptor(key: "timestamp", ascending: false)]
    request.fetchLimit = 1
    return try? viewContext.fetch(request).first
  }

  private func loadDraft() {
    guard currentDraft == nil, let account, account.credential != nil else { return }
    let keys = account.draftKeys(for: draftKey)
    let draft = storedDraft(keys: keys) ?? ReplyDraft(context: viewContext)
    draft.thingID = keys.first
    draft.timestamp = Date()
    currentDraft = draft
    if let saved = draft.replyText {
      replyText = saved
    } else {
      offerRecovery = storedDraft(keys: [draftKey]) != nil
    }
  }

  private func recoverDraft() {
    guard account?.credential != nil, let currentDraft, replyText == initialText,
          let old = storedDraft(keys: [draftKey]), let text = old.replyText else { return }
    currentDraft.replyText = text
    replyText = text
    viewContext.delete(old)
    try? viewContext.save()
  }

  private func submit() {
    guard !loading, let credential = account?.credential else { return }
    let trimmed = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    submitError = nil
    loading = true
    let textToSend = replyText
    Task {
      let result = await action(textToSend, credential)
      await MainActor.run {
        loading = false
        switch result {
        case .submitted:
          if let currentDraft {
            discardDraft = true
            Task {
              await viewContext.perform(schedule: .enqueued) {
                guard !currentDraft.isDeleted else { return }
                viewContext.delete(currentDraft)
                try? viewContext.save()
              }
            }
          }
          withAnimation(spring) {
            dismiss()
          }
        case let .rejected(message):
          submitError = message
        case .failed:
          submitError = String(localized: "Could not confirm with Reddit. Your draft is preserved—check before retrying.")
        }
      }
    }
  }

  var body: some View {
    GeometryReader { proxy in
      let split = DuoDivision(frame: proxy.frame(in: .global), division: metrics.divisionFrame, active: metrics.divisionActive, direction: direction)
      let stacked = split?.stacked == true
      let layout = stacked ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
      layout {
        if let split, let context {
          DuoReplyContext(target: context, text: replyText, quote: $quote)
            .disabled(loading)
            .frame(width: stacked ? nil : split.length, height: stacked ? split.length : nil)
          Divider().frame(width: stacked ? nil : split.gap, height: stacked ? split.gap : nil)
        }
        editor(paired: split != nil && context != nil)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .interactiveDismissDisabled(loading)
    .coversWindow()
    .if(!selectedTheme.general.modalsBG.blurry) { $0.presentationBackground(selectedTheme.general.modalsBG.color()) }
    .presentationDetents([.large, .fraction(0.75), .medium, collapsedPresentation], selection: $selection)
    .presentationBackgroundInteraction(.enabled)
    .presentationDragIndicator(.hidden)
    .task(id: replyText) {
      try? await Task.sleep(for: .milliseconds(500))
      guard !Task.isCancelled, !discardDraft, let currentDraft, !currentDraft.isDeleted else { return }
      currentDraft.replyText = replyText
      await viewContext.perform(schedule: .enqueued) {
        try? viewContext.save()
      }
    }
    .onDisappear {
      guard !discardDraft, let currentDraft, !currentDraft.isDeleted else { return }
      let text = replyText
      Task {
        await viewContext.perform(schedule: .enqueued) {
          guard !currentDraft.isDeleted else { return }
          if text.isEmpty || text == initialText {
            viewContext.delete(currentDraft)
          } else {
            currentDraft.replyText = text
          }
          try? viewContext.save()
        }
      }
    }
    .onAppear { loadDraft() }
    .recoverLegacyDraft(isPresented: $offerRecovery) { recoverDraft() }
  }

  private func editor(paired: Bool) -> some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 12) {
          if let submitError {
            Label(submitError, systemImage: "exclamationmark.triangle.fill")
              .font(.footnote)
              .foregroundStyle(.red)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(10)
              .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
          }
          if PersistenceController.shared.storeLoadStatus == .inMemoryFallback {
            Label("Local storage is temporarily unavailable; drafts will not be saved after relaunch.", systemImage: "exclamationmark.triangle.fill")
              .font(.footnote)
              .foregroundStyle(.orange)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(10)
              .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
          }
          VStack(alignment: .leading) {
            account?.label
            MDEditor(text: $replyText, quote: $quote)
          }
          .padding(.horizontal, 12)
          .padding(.vertical, 8)
          .frame(maxWidth: .infinity, minHeight: 200)
          .background(RR(16, Color.secondary.opacity(0.1)))
          .disabled(loading)
          .allowsHitTesting(!loading)
          .blur(radius: loading ? 24 : 0)
          .overlay(
            !loading
              ? nil
              : VStack(spacing: 8) {
                ProgressView()
                  .progressViewStyle(.circular)
                Text(loadingLabel)
                  .font(.footnote)
                  .foregroundStyle(.secondary)
              },
          )

          if !paired, let content {
            content()
          }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 68)
      }
      .overlay(
        MasterButton(icon: "paperplane.fill", label: submitBtnLabel) {
          submit()
        }
        .disabled(account?.credential == nil || loading || replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .shrinkOnTap()
        .offset(y: loading || selection == collapsedPresentation ? 90 : 0)
        .animation(spring, value: selection)
        .padding(.horizontal, 16)
        .padding(.bottom, 8),
        alignment: .bottom,
      )
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .close) {
            withAnimation(spring) {
              dismiss()
            }
          }
          .disabled(loading)
        }

        ToolbarItem(placement: .topBarTrailing) {
          Button("Discard draft", systemImage: "trash", role: .destructive) {
            alertExit = true
          }
          .disabled(loading || replyText.isEmpty)
          .confirmationDialog("Discard this draft?", isPresented: $alertExit, titleVisibility: .visible) {
            Button("Discard", role: .destructive) {
              discardDraft = true
              withAnimation(spring) {
                dismiss()
              }
              if let currentDraft {
                Task {
                  await viewContext.perform(schedule: .enqueued) {
                    viewContext.delete(currentDraft)
                    try? viewContext.save()
                  }
                }
              }
            }
          }
        }
      }
      .navigationBarTitleDisplayMode(.inline)
      .navigationTitle(title)
    }
  }
}
