import Defaults
import SwiftUI

struct FilteredSubredditsSettings: View {
  private let userCollections = UserCollectionsStore.shared
  @Default(.ContentFilterDefSettings) private var contentFilters
  @State private var adding: FilterKind?
  @State private var newEntry = ""
  @State private var temporaryKeyword = ""
  @Environment(\.useTheme) private var theme

  enum FilterKind: String, Identifiable, CaseIterable {
    case subreddits, keywords, users, domains, flairs

    var id: Self {
      self
    }

    var title: LocalizedStringKey {
      switch self {
      case .subreddits: "Subreddits"
      case .keywords: "Keywords"
      case .users: "Users"
      case .domains: "Domains"
      case .flairs: "Flairs"
      }
    }

    var prompt: LocalizedStringKey {
      switch self {
      case .subreddits: "Enter a subreddit"
      case .keywords: "Enter a word or phrase"
      case .users: "Enter a username"
      case .domains: "Enter a domain"
      case .flairs: "Enter a flair"
      }
    }

    var placeholder: String {
      switch self {
      case .subreddits: "pics"
      case .keywords: "spoilers"
      case .users: "AutoModerator"
      case .domains: "example.com"
      case .flairs: "Meme"
      }
    }

    var footer: LocalizedStringKey {
      switch self {
      case .subreddits: "Hide posts from these communities in combined feeds and search results."
      case .keywords: "Hides posts whose title contains one of these words or phrases, ignoring case."
      case .users: "Hides posts by these users."
      case .domains: "Hides links to these sites, including their subdomains."
      case .flairs: "Hides posts with one of these flairs."
      }
    }
  }

  private func entries(_ kind: FilterKind) -> [String] {
    switch kind {
    case .subreddits: userCollections.filteredSubreddits
    case .keywords: contentFilters.keywords
    case .users: contentFilters.users
    case .domains: contentFilters.domains
    case .flairs: contentFilters.flairs
    }
  }

  private func add(_ entry: String, to kind: FilterKind) {
    let trimmed = entry.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    let value = switch kind {
    case .users: ContentFilter.normalizedUser(trimmed)
    case .domains: ContentFilter.normalizedDomain(trimmed)
    default: trimmed
    }
    guard !value.isEmpty, !entries(kind).contains(where: { $0.caseInsensitiveCompare(value) == .orderedSame }) else { return }
    switch kind {
    case .subreddits: userCollections.addFilteredSubreddit(value)
    case .keywords: contentFilters.keywords.append(value)
    case .users: contentFilters.users.append(value)
    case .domains: contentFilters.domains.append(value)
    case .flairs: contentFilters.flairs.append(value)
    }
  }

  private func remove(at offsets: IndexSet, from kind: FilterKind) {
    switch kind {
    case .subreddits:
      for index in offsets.sorted(by: >) {
        userCollections.removeFilteredSubreddit(at: index)
      }
    case .keywords: contentFilters.keywords.remove(atOffsets: offsets)
    case .users: contentFilters.users.remove(atOffsets: offsets)
    case .domains: contentFilters.domains.remove(atOffsets: offsets)
    case .flairs: contentFilters.flairs.remove(atOffsets: offsets)
    }
  }

  private func mute(forDays days: Int) {
    let keyword = temporaryKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !keyword.isEmpty else { return }
    let now = Date()
    var active = contentFilters.mutedKeywords.filter { $0.value > now && $0.key.caseInsensitiveCompare(keyword) != .orderedSame }
    active[keyword] = now.addingTimeInterval(Double(days) * 86400)
    contentFilters.mutedKeywords = active
    temporaryKeyword = ""
  }

  private var temporaryFilters: some View {
    Section {
      TimelineView(.periodic(from: .now, by: 60)) { timeline in
        let active = contentFilters.mutedKeywords.filter { $0.value > timeline.date }.sorted { $0.value < $1.value }
        ForEach(active, id: \.key) { item in
          HStack {
            VStack(alignment: .leading) {
              Text(item.key)
              Text(item.value, format: .dateTime.month().day().hour().minute()).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Unmute") { contentFilters.mutedKeywords[item.key] = nil }
              .buttonStyle(.borderless)
          }
        }
      }
      TextField("Enter a word or phrase", text: $temporaryKeyword)
        .settingID(.temporaryKeywords)
      Menu("Mute for…") {
        Button("24 hours") { mute(forDays: 1) }
        Button("7 days") { mute(forDays: 7) }
      }
      .disabled(temporaryKeyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    } header: {
      Text("Temporary keywords")
    } footer: {
      Text("Hide matching post titles until the mute expires. Reload to see them again.")
    }
    .themedListSection()
  }

  var body: some View {
    List {
      Section {
        Toggle("Hide NSFW posts", isOn: $contentFilters.hideNSFW)
          .settingID(.hideNSFW)
        Toggle("Hide spoilers", isOn: $contentFilters.hideSpoilers)
          .settingID(.hideSpoilers)
      } footer: {
        Text("Filters apply to feeds and search results. Saved and profiles are excluded. You can still open a filtered subreddit directly.")
      }
      .themedListSection()

      temporaryFilters

      ForEach(FilterKind.allCases) { kind in
        Section {
          ForEach(entries(kind), id: \.self) { entry in
            Text(entry)
          }
          .onDelete { offsets in
            withAnimation { remove(at: offsets, from: kind) }
          }
          Button {
            newEntry = ""
            adding = kind
          } label: {
            Label("Add", systemImage: "plus")
          }
        } header: {
          Text(kind.title)
        } footer: {
          Text(kind.footer)
        }
        .themedListSection()
      }
    }
    .themedListBG(theme.lists.bg)
    .navigationTitle("Filters")
    .alert(adding?.prompt ?? "", isPresented: Binding(get: { adding != nil }, set: {
      if !$0 {
        adding = nil
      }
    }), presenting: adding) { kind in
      TextField(kind.placeholder, text: $newEntry)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
      Button("Add") {
        withAnimation { add(newEntry, to: kind) }
        newEntry = ""
      }
      Button("Cancel", role: .cancel) {}
    }
  }
}
