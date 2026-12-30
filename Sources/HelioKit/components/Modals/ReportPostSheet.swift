import SwiftUI

enum PostModerationMenu {
  @MainActor
  static func canBlock(_ author: Author, account: ScreenAccount?) -> Bool {
    guard let name = author.name, !name.isEmpty else { return false }
    return account?.user?.isNamed(name) != true
  }

  @MainActor
  static func block(_ author: String, account: RedditCredential?) async {
    guard let account, let authorization = account.authorizationID, await RedditAPI.shared.blockUser(author, account: account), RedditCredentialsManager.shared.containsAuthorization(authorization) else { return }
    HiddenContent.shared.blocked(author, for: authorization)
  }
}

struct ReportPostSheet: View {
  var post: Post
  let account: ScreenAccount?

  @Environment(\.dismiss) private var dismiss
  @State private var subredditRules: [String] = []
  @State private var siteRules: [String] = ReportPostSheet.defaultSiteRules
  @State private var selected: String?
  @State private var other = ""
  @State private var sending = false
  @State private var error: String?

  static let defaultSiteRules = [
    String(localized: "Spam"),
    String(localized: "Harassment"),
    String(localized: "Threatening violence"),
    String(localized: "Hate"),
    String(localized: "Sharing personal information"),
    String(localized: "Impersonation"),
    String(localized: "Self-harm or suicide"),
  ]

  static func reasons(_ rules: [String]) -> [String] {
    var seen: Set<String> = []
    return rules.filter { seen.insert($0).inserted }
  }

  private var reason: String? {
    let custom = other.trimmingCharacters(in: .whitespacesAndNewlines)
    return selected ?? (custom.isEmpty ? nil : custom)
  }

  var body: some View {
    NavigationStack {
      Form {
        if !subredditRules.isEmpty {
          Section("r/\(post.data?.subreddit ?? "")") {
            ForEach(subredditRules, id: \.self) { rule in
              reasonRow(rule)
            }
          }
        }
        Section("Reddit") {
          ForEach(siteRules, id: \.self) { rule in
            reasonRow(rule)
          }
        }
        Section("Other") {
          TextField("Describe the problem", text: $other, axis: .vertical)
            .onChange(of: other) {
              if !other.isEmpty {
                selected = nil
              }
            }
        }
        if let error {
          Section {
            Text(error).foregroundStyle(.red)
          }
        }
      }
      .disabled(sending)
      .interactiveDismissDisabled(sending)
      .navigationTitle("Report Post")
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
            Button("Report") { Task { await send() } }
              .disabled(reason == nil)
          }
        }
      }
    }
    .coversWindow()
    .task {
      guard let subreddit = (post.data?.subreddit).flatMap({ SubredditName($0) }), let credential = account?.credential, let rules = await RedditAPI.shared.fetchSubRules(subreddit, account: credential) else { return }
      subredditRules = Self.reasons(rules.rules?.filter { $0.kind != "comment" }.compactMap { $0.violation_reason ?? $0.short_name } ?? [])
      if let site = rules.site_rules, !site.isEmpty {
        siteRules = Self.reasons(site)
      }
    }
  }

  private func reasonRow(_ rule: String) -> some View {
    Button {
      selected = selected == rule ? nil : rule
      other = ""
    } label: {
      HStack {
        Text(rule).foregroundStyle(.primary)
        Spacer()
        if selected == rule {
          Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
            .accessibilityHidden(true)
        }
      }
    }
    .accessibilityAddTraits(selected == rule ? .isSelected : [])
  }

  private func send() async {
    guard let reason, let fullname = post.data?.name else { return }
    guard let credential = account?.credential else {
      error = String(localized: "Account changed. Reopen the editor to continue.")
      return
    }
    sending = true
    error = nil
    defer { sending = false }
    switch await RedditAPI.shared.report(fullname, reason: reason, subreddit: post.data?.subreddit, account: credential) {
    case .sent:
      dismiss()
    case let .rejected(message):
      error = message
    case .failed:
      error = String(localized: "Couldn't send the report. Try again.")
    }
  }
}

struct CrosspostSheet: View {
  @Environment(\.nav) private var nav
  var post: Post
  let account: ScreenAccount?

  @Environment(\.navPlace) private var navPlace
  @Environment(\.dismiss) private var dismiss
  @State private var subreddit = ""
  @State private var title = ""
  @State private var nsfw = false
  @State private var spoiler = false
  @State private var rulesFor: String?
  @State private var sending = false
  @State private var error: String?

  private var target: String {
    SubredditName(subreddit)?.name ?? ""
  }

  var body: some View {
    DuoComposer { _ in
      editor
    } companion: {
      PostCompanion(subreddit: target, account: account, rulesFor: $rulesFor, original: true) {
        List {
          if let data = post.helioData {
            PostContent(post: post, helioData: data, recordReadHistory: false, presentation: originalPresentation)
              .listRowSeparator(.hidden)
          } else {
            Text(post.data?.title ?? title)
          }
        }
        .listStyle(.plain)
        .environment(\.screenAccount, account)
        .columnContentWidth()
      }
    }
    .interactiveDismissDisabled(sending)
    .coversWindow()
    .onChange(of: target) { rulesFor = nil }
    .onAppear {
      if title.isEmpty {
        title = post.data?.title ?? ""
        let sensitivity = post.data?.sensitivity ?? []
        nsfw = sensitivity.contains(.nsfw)
        spoiler = sensitivity.contains(.spoiler)
      }
    }
  }

  @State private var originalPresentation = PostPresentation()

  private var editor: some View {
    NavigationStack {
      Form {
        Section {
          TextField("Subreddit", text: $subreddit)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
          TextField("Title", text: $title, axis: .vertical)
        }
        Section {
          Toggle("NSFW", isOn: $nsfw)
          Toggle("Spoiler", isOn: $spoiler)
        }
        if let error {
          Section {
            Text(error).foregroundStyle(.red)
          }
        }
      }
      .disabled(sending)
      .navigationTitle("Crosspost")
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
            Button("Post") { Task { await send() } }
              .disabled(target.isEmpty || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }
        }
      }
    }
  }

  private func send() async {
    guard let fullname = post.data?.name else { return }
    guard let credential = account?.credential else {
      error = String(localized: "Account changed. Reopen the editor to continue.")
      return
    }
    sending = true
    error = nil
    defer { sending = false }
    switch await RedditAPI.shared.crosspost(.init(fullname: fullname, subreddit: target, title: title, nsfw: nsfw, spoiler: spoiler), account: credential) {
    case let .posted(id, url):
      dismiss()
      if let id = id ?? url.flatMap({ getPostId(from: $0.absoluteString) }) {
        nav.to(NavEntry(.post(PostRef(postID: ThingID(fullname: id)?.bareID ?? id, subreddit: target))), from: navPlace)
      }
    case .processing:
      dismiss()
    case let .rejected(message):
      error = message
    case .uploadFailed, .failed:
      error = String(localized: "Couldn't confirm the crosspost. Check your profile before trying again.")
    }
  }
}
