import CoreData
import Defaults
import Foundation
import os

struct PostForm: Equatable {
  static let titleLimit = 300

  var kind = RedditAPI.SubmitKind.text
  var title = ""
  var text = ""
  var url = ""
  var flair: RedditAPI.LinkFlair?
  var nsfw = false
  var spoiler = false
  var sendReplies = true

  var isEmpty: Bool {
    title.isEmpty && text.isEmpty && url.isEmpty
  }

  func submission(to subreddit: String, image: Data?) -> RedditAPI.Submission? {
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty, title.count <= Self.titleLimit else { return nil }
    let body: RedditAPI.Submission.Body
    switch kind {
    case .text:
      body = .text(text)
    case .link:
      let link = url.trimmingCharacters(in: .whitespacesAndNewlines)
      guard let scheme = URL(string: link)?.scheme?.lowercased(), ["https", "http"].contains(scheme) else { return nil }
      body = .link(link)
    case .image:
      guard let image else { return nil }
      body = .image(image)
    }
    return RedditAPI.Submission(subreddit: subreddit, title: title, body: body, flair: flair, nsfw: nsfw, spoiler: spoiler, sendReplies: sendReplies)
  }
}

extension PostDraft {
  var form: PostForm {
    get {
      let olderKind: RedditAPI.SubmitKind = !(url ?? "").isEmpty && (text ?? "").isEmpty ? .link : .text
      return PostForm(
        kind: kind.map { RedditAPI.SubmitKind(rawValue: $0) ?? .text } ?? olderKind,
        title: title ?? "",
        text: text ?? "",
        url: url ?? "",
        flair: flairID.map { .init(id: $0, text: flairText) },
        nsfw: nsfw,
        spoiler: spoiler,
        sendReplies: sendReplies,
      )
    }
    set {
      kind = newValue.kind.rawValue
      title = newValue.title
      text = newValue.text
      url = newValue.url
      flairID = newValue.flair?.id
      flairText = newValue.flair?.text
      nsfw = newValue.nsfw
      spoiler = newValue.spoiler
      sendReplies = newValue.sendReplies
    }
  }

  static func adoptSavedOptions(in context: NSManagedObjectContext) {
    var saved = Defaults[.postDraftOptions]
    guard !saved.isEmpty else { return }
    do {
      for draft in try context.fetch(fetchRequest()) {
        guard let id = draft.uuid?.uuidString, let options = saved.removeValue(forKey: id), draft.kind == nil else { continue }
        draft.kind = options.kind
        draft.nsfw = options.nsfw
        draft.spoiler = options.spoiler
        draft.sendReplies = options.sendReplies
      }
      try context.save()
      Defaults[.postDraftOptions] = saved
    } catch {
      Logger(subsystem: "com.sertacozercan.helio", category: "Persistence").error("Couldn't move post draft options: \(error.localizedDescription)")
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
