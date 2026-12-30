import CoreData
import PhotosUI
import SwiftUI

struct SubmitPostSheet: View {
  @Environment(\.nav) private var nav
  @Environment(\.navPlace) private var navPlace
  var subreddit: String

  @Environment(\.dismiss) private var dismiss
  @Environment(\.managedObjectContext) private var viewContext
  @State private var form = PostForm()
  @State private var flairs: [RedditAPI.LinkFlair] = []
  @State private var photo: PhotosPickerItem?
  @State private var imageData: Data?
  @State private var posting = false
  @State private var error: String?
  @State private var draft: PostDraft?
  @State private var posted = false
  @State private var account: ScreenAccount?
  @State private var offerRecovery = false
  @State private var rulesFor: String?

  init(subreddit: String, account: ScreenAccount?) {
    self.subreddit = subreddit
    _account = State(initialValue: account)
  }

  private var submission: RedditAPI.Submission? {
    form.submission(to: subreddit, image: imageData)
  }

  var body: some View {
    DuoComposer(editorLeading: true) { _ in
      editor
    } companion: {
      PostCompanion(subreddit: subreddit, account: account, rulesFor: $rulesFor) {
        ScrollView {
          VStack(alignment: .leading, spacing: 14) {
            Text("r/\(subreddit)").font(.subheadline).foregroundStyle(.secondary)
            Text(form.title.isEmpty ? String(localized: "Title") : form.title).font(.title3.bold())
            HStack {
              if let flair = form.flair {
                Text(flair.text ?? flair.id)
              }
              if form.nsfw {
                Text("NSFW").foregroundStyle(.red)
              }
              if form.spoiler {
                Text("Spoiler")
              }
            }.font(.caption.bold())
            switch form.kind {
            case .text: DraftPreview(text: form.text)
            case .link: Text(verbatim: form.url).foregroundStyle(.tint).textSelection(.enabled)
            case .image:
              if let imageData, let image = UIImage(data: imageData) {
                Image(uiImage: image).resizable().scaledToFit().clipShape(.rect(cornerRadius: 12))
              } else {
                ContentUnavailableView("Choose a Photo", systemImage: "photo")
              }
            }
          }.frame(maxWidth: .infinity, alignment: .leading).padding()
        }
      }
    }
    .interactiveDismissDisabled(posting)
    .coversWindow()
    .recoverLegacyDraft(isPresented: $offerRecovery) { loadDraft(recover: true) }
    .task {
      loadDraft()
      if let credential = account?.credential, let loaded = await RedditAPI.shared.fetchLinkFlairs(subreddit, account: credential) {
        flairs = loaded
      }
    }
    .task(id: photo) {
      imageData = nil
      guard let photo else { return }
      let data = try? await photo.loadTransferable(type: Data.self)
      let prepared = data.flatMap { RedditAPI.prepareUploadImage($0)?.data }
      guard !Task.isCancelled else { return }
      imageData = prepared
    }
    .task(id: form) {
      try? await Task.sleep(for: .milliseconds(500))
      guard !Task.isCancelled, !posted else { return }
      saveDraft()
    }
    .onDisappear {
      guard !posted else { return }
      saveDraft()
    }
  }

  private var editor: some View {
    NavigationStack {
      Form {
        account?.label
        Section {
          Picker("Type", selection: $form.kind) {
            ForEach(RedditAPI.SubmitKind.allCases) { kind in
              Label(kind.title, systemImage: kind.systemImage).tag(kind)
            }
          }
          .pickerStyle(.segmented)
          TextField("Title", text: $form.title, axis: .vertical)
          if form.title.count > PostForm.titleLimit {
            Text("Titles can be up to \(PostForm.titleLimit) characters.")
              .font(.footnote)
              .foregroundStyle(.red)
          }
        }

        switch form.kind {
        case .text:
          Section {
            MDEditor(text: $form.text)
          }
        case .link:
          Section {
            TextField("https://", text: $form.url)
              .accessibilityLabel("Link")
              .keyboardType(.URL)
              .textInputAutocapitalization(.never)
              .autocorrectionDisabled()
          }
        case .image:
          Section {
            PhotosPicker(selection: $photo, matching: .images) {
              if let imageData, let image = UIImage(data: imageData) {
                Image(uiImage: image)
                  .resizable()
                  .scaledToFit()
                  .frame(maxHeight: 240)
                  .clipShape(RoundedRectangle(cornerRadius: 12))
                  .accessibilityLabel("Change photo")
              } else {
                Label("Choose a Photo", systemImage: "photo.badge.plus")
              }
            }
          } footer: {
            Text("Photos are re-encoded before upload to remove location and other metadata. Animated GIFs are uploaded unchanged to preserve animation.")
          }
        }

        Section {
          if !flairs.isEmpty {
            Picker("Flair", selection: Binding(get: { form.flair?.id }, set: { id in
              form.flair = flairs.first { $0.id == id }
            })) {
              Text("None").tag(String?.none)
              ForEach(flairs) { flair in
                Text(flair.text ?? flair.id).tag(String?.some(flair.id))
              }
            }
          }
          Toggle("NSFW", isOn: $form.nsfw)
          Toggle("Spoiler", isOn: $form.spoiler)
          Toggle("Send replies to my inbox", isOn: $form.sendReplies)
        }

        if let error {
          Section {
            Text(error).foregroundStyle(.red)
          }
        }
      }
      .disabled(posting)
      .navigationTitle("Post to r/\(subreddit)")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
            .disabled(posting)
        }
        ToolbarItem(placement: .confirmationAction) {
          if posting {
            ProgressView()
          } else {
            Button("Post") { Task { await post() } }
              .disabled(account?.credential == nil || submission == nil)
          }
        }
      }
    }
  }

  private func finish(postID id: String?) {
    posted = true
    deleteDraft()
    dismiss()
    if let id {
      nav.to(NavEntry(.post(PostRef(postID: ThingID(fullname: id)?.bareID ?? id, subreddit: subreddit))), from: navPlace)
    }
  }

  static func draftPredicate(for subreddit: String, account: ScreenAccount, legacy: Bool) -> NSPredicate {
    let keys = legacy ? [subreddit] : account.draftKeys(for: subreddit)
    return NSCompoundPredicate(orPredicateWithSubpredicates: keys.map {
      NSPredicate(format: "subredditName ==[c] %@", $0)
    })
  }

  private func storedDraft(legacy: Bool = false) -> PostDraft? {
    guard let account else { return nil }
    let request = PostDraft.fetchRequest()
    request.predicate = Self.draftPredicate(for: subreddit, account: account, legacy: legacy)
    request.fetchLimit = 1
    request.sortDescriptors = [NSSortDescriptor(key: "timestamp", ascending: false)]
    return try? viewContext.fetch(request).first
  }

  private func loadDraft(recover: Bool = false) {
    guard let account, account.credential != nil, draft == nil else { return }
    PostDraft.adoptSavedOptions(in: viewContext)
    guard let saved = storedDraft() ?? (recover ? storedDraft(legacy: true) : nil) else {
      offerRecovery = storedDraft(legacy: true) != nil
      return
    }
    saved.subredditName = account.draftKeys(for: subreddit.lowercased()).first
    draft = saved
    form = saved.form
  }

  private func saveDraft() {
    guard let key = account?.draftKeys(for: subreddit.lowercased()).first else { return }
    if form.isEmpty {
      deleteDraft()
      return
    }
    let target = draft.flatMap { $0.isDeleted ? nil : $0 } ?? storedDraft() ?? PostDraft(context: viewContext)
    target.uuid = target.uuid ?? UUID()
    target.subredditName = key
    target.form = form
    target.timestamp = Date()
    draft = target
    try? viewContext.save()
  }

  private func deleteDraft() {
    guard let draft else { return }
    viewContext.delete(draft)
    self.draft = nil
    try? viewContext.save()
  }

  private func post() async {
    guard let credential = account?.credential, let submission else { return }
    posting = true
    error = nil
    defer { posting = false }
    switch await RedditAPI.shared.submit(submission, account: credential) {
    case let .posted(id, url):
      finish(postID: id ?? url.flatMap { getPostId(from: $0.absoluteString) })
    case let .processing(socket):
      switch await RedditAPI.shared.waitForMediaPost(socket) {
      case let .posted(url):
        finish(postID: url.flatMap { getPostId(from: $0.absoluteString) })
      case .failed:
        error = String(localized: "Reddit couldn't process the photo, so nothing was posted. Try again.")
      case .timedOut, .connectionLost:
        error = String(localized: "Reddit is still processing the photo. Check your profile in a minute before posting again.")
      }
    case let .rejected(message):
      error = message
    case .uploadFailed:
      error = String(localized: "Couldn't upload the photo. Try again.")
    case .failed:
      error = String(localized: "Couldn't confirm the post. Check your profile before trying again.")
    }
  }
}
