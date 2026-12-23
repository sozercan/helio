import CoreData
import Defaults
import PhotosUI
import SwiftUI

struct SubmitPostSheet: View {
  @Environment(\.nav) private var nav
  var subreddit: String

  @Environment(\.dismiss) private var dismiss
  @Environment(\.managedObjectContext) private var viewContext
  @State private var submission: RedditAPI.Submission
  @State private var flairs: [RedditAPI.LinkFlair] = []
  @State private var photo: PhotosPickerItem?
  @State private var imageData: Data?
  @State private var posting = false
  @State private var error: String?
  @State private var draft: PostDraft?
  @State private var posted = false
  @State private var account: ScreenAccount?
  @State private var offerRecovery = false

  static let titleLimit = 300

  init(subreddit: String, account: ScreenAccount?) {
    self.subreddit = subreddit
    _account = State(initialValue: account)
    _submission = State(initialValue: RedditAPI.Submission(subreddit: subreddit, kind: .text, title: ""))
  }

  static func canPost(_ submission: RedditAPI.Submission, hasImage: Bool) -> Bool {
    let title = submission.title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty, title.count <= titleLimit else { return false }
    switch submission.kind {
    case .text: return true
    case .link:
      let url = URL(string: submission.url.trimmingCharacters(in: .whitespacesAndNewlines))
      return url?.scheme == "https" || url?.scheme == "http"
    case .image: return hasImage
    }
  }

  var body: some View {
    NavigationStack {
      Form {
        account?.label
        Section {
          Picker("Type", selection: $submission.kind) {
            ForEach(RedditAPI.SubmitKind.allCases) { kind in
              Label(kind.title, systemImage: kind.systemImage).tag(kind)
            }
          }
          .pickerStyle(.segmented)
          TextField("Title", text: $submission.title, axis: .vertical)
          if submission.title.count > Self.titleLimit {
            Text("Titles can be up to \(Self.titleLimit) characters.")
              .font(.footnote)
              .foregroundStyle(.red)
          }
        }

        switch submission.kind {
        case .text:
          Section {
            MDEditor(text: $submission.text)
          }
        case .link:
          Section {
            TextField("https://", text: $submission.url)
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
            Picker("Flair", selection: Binding(get: { submission.flairID }, set: { id in
              submission.flairID = id
              submission.flairText = flairs.first { $0.id == id }?.text
            })) {
              Text("None").tag(String?.none)
              ForEach(flairs) { flair in
                Text(flair.text ?? flair.id).tag(String?.some(flair.id))
              }
            }
          }
          Toggle("NSFW", isOn: $submission.nsfw)
          Toggle("Spoiler", isOn: $submission.spoiler)
          Toggle("Send replies to my inbox", isOn: $submission.sendReplies)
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
              .disabled(account?.credential == nil || !Self.canPost(submission, hasImage: imageData != nil))
          }
        }
      }
      .interactiveDismissDisabled(posting)
    }
    .commandTarget(CommandTargets.Target(kind: .modal))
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
    .task(id: submission) {
      try? await Task.sleep(for: .milliseconds(500))
      guard !Task.isCancelled, !posted else { return }
      saveDraft()
    }
    .onDisappear {
      guard !posted else { return }
      saveDraft()
    }
  }

  private func finish(postID id: String?) {
    posted = true
    deleteDraft()
    dismiss()
    if let id {
      let postID = id.hasPrefix("t3_") ? String(id.dropFirst(3)) : id
      nav.to(.reddit(.post(Post(id: postID, subID: subreddit))))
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
    guard let saved = storedDraft() ?? (recover ? storedDraft(legacy: true) : nil) else {
      offerRecovery = storedDraft(legacy: true) != nil
      return
    }
    saved.subredditName = account.draftKeys(for: subreddit.lowercased()).first
    draft = saved
    submission.title = saved.title ?? ""
    submission.text = saved.text ?? ""
    submission.url = saved.url ?? ""
    submission.flairID = saved.flairID
    submission.flairText = saved.flairText
    if let id = saved.uuid?.uuidString, let options = Defaults[.postDraftOptions][id] {
      submission.kind = RedditAPI.SubmitKind(rawValue: options.kind) ?? .text
      submission.nsfw = options.nsfw
      submission.spoiler = options.spoiler
      submission.sendReplies = options.sendReplies
    } else if !(saved.url ?? "").isEmpty, (saved.text ?? "").isEmpty {
      submission.kind = .link
    }
  }

  private func saveDraft() {
    guard let key = account?.draftKeys(for: subreddit.lowercased()).first else { return }
    let isEmpty = submission.title.isEmpty && submission.text.isEmpty && submission.url.isEmpty
    if isEmpty {
      deleteDraft()
      return
    }
    let target = draft.flatMap { $0.isDeleted ? nil : $0 } ?? storedDraft() ?? PostDraft(context: viewContext)
    target.uuid = target.uuid ?? UUID()
    target.subredditName = key
    target.title = submission.title
    target.text = submission.text
    target.url = submission.url
    target.flairID = submission.flairID
    target.flairText = submission.flairText
    target.timestamp = Date()
    if let id = target.uuid?.uuidString {
      Defaults[.postDraftOptions][id] = PostDraftOptions(kind: submission.kind.rawValue, nsfw: submission.nsfw, spoiler: submission.spoiler, sendReplies: submission.sendReplies)
    }
    draft = target
    try? viewContext.save()
  }

  private func deleteDraft() {
    guard let draft else { return }
    if let id = draft.uuid?.uuidString {
      Defaults[.postDraftOptions][id] = nil
    }
    viewContext.delete(draft)
    self.draft = nil
    try? viewContext.save()
  }

  private func post() async {
    guard let credential = account?.credential else { return }
    posting = true
    error = nil
    defer { posting = false }
    var mediaURL: String?
    if submission.kind == .image {
      guard let imageData, let uploaded = await RedditAPI.shared.uploadImage(imageData, account: credential) else {
        error = String(localized: "Couldn't upload the photo. Try again.")
        return
      }
      mediaURL = uploaded
    }
    switch await RedditAPI.shared.submit(submission, mediaURL: mediaURL, account: credential) {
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
    case .failed:
      error = String(localized: "Couldn't confirm the post. Check your profile before trying again.")
    }
  }
}

struct PostDraftOptions: Codable, Hashable, Defaults.Serializable {
  var kind: String
  var nsfw: Bool
  var spoiler: Bool
  var sendReplies: Bool
}

extension Defaults.Keys {
  static let postDraftOptions = Key<[String: PostDraftOptions]>("postDraftOptions", default: [:])
}
