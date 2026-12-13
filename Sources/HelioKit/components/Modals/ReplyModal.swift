import Defaults
import NukeUI
import SwiftUI

struct EditReplyModalComment: View {
  var comment: Comment

  func action(text: String) async -> RedditAPI.CommentWriteResult {
    guard comment.typePrefix != nil else { return .failed }
    return await comment.edit(text)
  }

  var body: some View {
    ReplyModal(title: "Editing", loadingLabel: "Updating...", submitBtnLabel: "Update comment", draftKey: "edit:\(comment.data?.name ?? "")", action: action, text: comment.data?.body) {
      EmptyView()
    }
  }
}

struct ReplyModalComment: View {
  var comment: Comment

  func action(text: String) async -> RedditAPI.CommentWriteResult {
    guard comment.typePrefix != nil else { return .failed }
    return await comment.reply(text)
  }

  var body: some View {
    ReplyModal(draftKey: comment.data?.name ?? "", action: action) {
      VStack {
        if let commentHelioData = comment.helioData {
          CommentLink(indentLines: 0, showReplies: false, comment: comment, commentHelioData: commentHelioData, children: comment.childrenHelio)
        }
      }
    }
  }
}

struct ReplyModalPost: View {
  var post: Post
  var updateComments: (() -> Void)?

  func action(text: String) async -> RedditAPI.CommentWriteResult {
    await post.reply(text, updateComments: updateComments)
  }

  var body: some View {
    ReplyModal(draftKey: post.data?.name ?? "", action: action) {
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
  var action: (String) async -> RedditAPI.CommentWriteResult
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
  @FetchRequest(sortDescriptors: []) var drafts: FetchedResults<ReplyDraft>

  init(title: String = "Replying", loadingLabel: String = "Commenting...", submitBtnLabel: String = "Send", draftKey: String, action: @escaping (String) async -> RedditAPI.CommentWriteResult, text: String? = nil, content: (() -> Content)?) {
    self.title = title
    self.loadingLabel = loadingLabel
    self.submitBtnLabel = submitBtnLabel
    self.content = content
    self.draftKey = draftKey
    self.initialText = text ?? ""
    self.action = action
    self._replyText = State(initialValue: text ?? "")
  }

  private func submit() {
    guard !loading else { return }
    let trimmed = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    submitError = nil
    loading = true
    let textToSend = replyText
    Task {
      let result = await action(textToSend)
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
          submitError = "Could not confirm with Reddit. Your draft is preserved—check before retrying."
        }
      }
    }
  }

  var body: some View {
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
            if let me = RedditCredentialsManager.profile.user?.data, let avatarLink = me.icon_img ?? me.snoovatar_img, let rootURL = rootURLString(avatarLink), let avatarURL = URL(string: rootURL) {
              BadgeView(avatarRequest: ImageRequest(url: avatarURL), saved: false, author: me.name, userFlair: "", created: Date().timeIntervalSince1970, avatarURL: me.icon_img ?? me.snoovatar_img, theme: selectedTheme.comments.theme.badge, commentsCount: "0", votesCount: "0")
            }
            MDEditor(text: $replyText)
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

          if let content {
            content()
          }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 68)
      }
      .overlay(
        MasterButton(icon: "paperplane.fill", label: submitBtnLabel, height: 48, fullWidth: true, cornerRadius: 16) {
          submit()
        }
        .disabled(loading || replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .shrinkOnTap()
        .offset(y: loading || selection == collapsedPresentation ? 90 : 0)
        .animation(spring, value: selection)
        .padding(.horizontal, 16)
        .padding(.bottom, 8),
        alignment: .bottom,
      )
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
      .onAppear {
        Task(priority: .utility) {
          if RedditCredentialsManager.profile.user == nil {
            await RedditCredentialsManager.profile.refresh()
          }
        }
        if let draftEntity = drafts.first(where: { draft in draft.thingID == draftKey }) {
          if let draftText = draftEntity.replyText {
            replyText = draftText
          }
          currentDraft = draftEntity
        } else {
          let newDraft = ReplyDraft(context: viewContext)
          newDraft.timestamp = Date()
          newDraft.thingID = draftKey
          currentDraft = newDraft
        }
      }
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
    .interactiveDismissDisabled(loading)
    .commandTarget(CommandTargets.Target(kind: .modal))
    .if(!selectedTheme.general.modalsBG.blurry) { $0.presentationBackground(selectedTheme.general.modalsBG.color()) }
    .presentationDetents([.large, .fraction(0.75), .medium, collapsedPresentation], selection: $selection)
    .presentationBackgroundInteraction(.enabled)
    .presentationDragIndicator(.hidden)
  }
}
