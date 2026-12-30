import Defaults
import SwiftUI

struct ScreenAction: Identifiable, Equatable {
  static let showsInNavigationBar: Bool = {
    #if targetEnvironment(macCatalyst)
      false
    #else
      true
    #endif
  }()

  indirect enum Entry: Equatable {
    case choice(_ title: String, systemImage: String? = nil, isOn: Bool, select: () -> Void)
    case submenu(_ title: String, systemImage: String?, [Entry])
    case section(_ title: String?, [Entry])

    static func at(_ path: [Int], in entries: [Entry]) -> Entry? {
      guard let index = path.first, entries.indices.contains(index) else { return nil }
      let entry = entries[index]
      guard path.count > 1 else { return entry }
      switch entry {
      case .choice: return nil
      case let .submenu(_, _, children), let .section(_, children): return at(Array(path.dropFirst()), in: children)
      }
    }

    static func == (lhs: Entry, rhs: Entry) -> Bool {
      switch (lhs, rhs) {
      case let (.choice(lt, li, lOn, _), .choice(rt, ri, rOn, _)): lt == rt && li == ri && lOn == rOn
      case let (.submenu(lt, li, le), .submenu(rt, ri, re)): lt == rt && li == ri && le == re
      case let (.section(lt, le), .section(rt, re)): lt == rt && le == re
      default: false
      }
    }
  }

  enum Content: Equatable {
    case button(() -> Void)
    case menu([Entry])

    static func == (lhs: Content, rhs: Content) -> Bool {
      switch (lhs, rhs) {
      case (.button, .button): true
      case let (.menu(l), .menu(r)): l == r
      default: false
      }
    }
  }

  enum ID: String {
    case sortPosts, feedOptions, sortComments, findInComments, inboxFolder, markAllRead, composeMessage, newPost, subredditInfo, switchAccount, openInBrowser
  }

  var id: ID
  var title: String
  var systemImage: String
  var content: Content

  func perform() {
    if case let .button(run) = content {
      run()
    }
  }

  func guarded(_ allowed: @escaping () -> Bool) -> ScreenAction {
    func guarded(_ entry: Entry) -> Entry {
      switch entry {
      case let .choice(title, systemImage, isOn, select): .choice(title, systemImage: systemImage, isOn: isOn) {
          if allowed() {
            select()
          }
        }
      case let .submenu(title, systemImage, entries): .submenu(title, systemImage: systemImage, entries.map(guarded))
      case let .section(title, entries): .section(title, entries.map(guarded))
      }
    }
    var action = self
    switch content {
    case let .button(run): action.content = .button {
        if allowed() {
          run()
        }
      }
    case let .menu(entries): action.content = .menu(entries.map(guarded))
    }
    return action
  }
}

extension ScreenAction {
  static func sortPosts(_ sorting: SubListingSortOption?, set: @escaping (SubListingSortOption) -> Void) -> ScreenAction {
    let flat: [Entry] = SubListingSortOption.simple.map { opt in
      .choice(opt.meta.label, systemImage: opt.meta.icon, isOn: sorting == opt) { set(opt) }
    }
    let nested: [Entry] = SubListingSortOption.ranged.map { group in
      .submenu(group.parent.meta.label, systemImage: group.parent.meta.icon, SubListingSortOption.TopListingSortOption.allCases.map { range in
        let value = group.option(range)
        return .choice(range.rawValue.capitalized, systemImage: range.icon, isOn: sorting == value) { set(value) }
      })
    }
    return ScreenAction(id: .sortPosts, title: String(localized: "Sort Posts"), systemImage: sorting?.meta.icon ?? "arrow.up.arrow.down", content: .menu(flat + nested))
  }

  static func sortSearch(_ sorting: SearchSort, set: @escaping (SearchSort) -> Void) -> ScreenAction {
    let orders: [Entry] = SearchSort.Order.allCases.map { order in
      .choice(order.label, isOn: sorting.order == order) { set(SearchSort(order, range: sorting.timeRange ?? .all)) }
    }
    let ranges: [Entry] = sorting.timeRange == nil ? [] : SearchSort.TimeRange.allCases.map { range in
      .choice(range.searchLabel, systemImage: range.icon, isOn: sorting.timeRange == range) { set(SearchSort(sorting.order, range: range)) }
    }
    return ScreenAction(id: .sortPosts, title: String(localized: "Sort Posts"), systemImage: "arrow.up.arrow.down", content: .menu(orders + (ranges.isEmpty ? [] : [.submenu(String(localized: "Time range"), systemImage: "clock", ranges)])))
  }

  static func feedOptions(
    layout: PostLayout,
    layouts: [PostLayout] = PostLayout.allCases,
    setLayout: @escaping (PostLayout) -> Void,
    filters: [ShallowCachedFilter],
    selected: ShallowCachedFilter?,
    select: @escaping (ShallowCachedFilter?) -> Void,
    blurNSFW: Bool? = nil,
    toggleBlurNSFW: (() -> Void)? = nil,
    showHidden: Bool? = nil,
    toggleShowHidden: (() -> Void)? = nil,
  ) -> ScreenAction {
    var entries: [Entry] = [.section(nil, layouts.map { option in
      .choice(option.title, systemImage: option.systemImage, isOn: layout == option) { setLayout(option) }
    })]
    var preferenceEntries: [Entry] = []
    if let blurNSFW, let toggleBlurNSFW {
      preferenceEntries.append(.choice(String(localized: "Blur NSFW"), systemImage: blurNSFW ? "eye.slash" : "eye", isOn: blurNSFW, select: toggleBlurNSFW))
    }
    if let showHidden, let toggleShowHidden {
      preferenceEntries.append(.choice(String(localized: "Include Hidden Posts"), systemImage: showHidden ? "eye.fill" : "eye.slash", isOn: showHidden, select: toggleShowHidden))
    }
    if !preferenceEntries.isEmpty {
      entries.append(.section(String(localized: "Subreddit"), preferenceEntries))
    }
    var seen = Set<String>()
    let shown = filters.filter { $0.type == .flair && seen.insert($0.text).inserted }
    if !shown.isEmpty || selected != nil {
      entries.append(.section(String(localized: "Flair"), [.choice(String(localized: "All Posts"), systemImage: "square.stack", isOn: selected == nil) { select(nil) }]
          + shown.map { filter in .choice(filter.text, isOn: selected?.text == filter.text) { select(filter) } }))
    }
    return ScreenAction(id: .feedOptions, title: String(localized: "Feed Options"), systemImage: selected == nil ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill", content: .menu(entries))
  }

  static func sortComments(_ sort: CommentSortOption?, jumpMode: CommentSkipperMode? = nil, setCollapsed: ((Bool) -> Void)? = nil, set: @escaping (CommentSortOption) -> Void) -> ScreenAction {
    var entries: [Entry] = CommentSortOption.allCases.map { opt in
      .choice(opt.rawVal.value.capitalized, systemImage: opt.rawVal.icon, isOn: sort == opt) { set(opt) }
    }
    if let jumpMode {
      entries.append(.submenu(String(localized: "Jump to"), systemImage: "chevron.down", CommentSkipperMode.allCases.map { mode in
        .choice(mode.label, isOn: mode == jumpMode) { Defaults[.CommentsSectionDefSettings].commentSkipperMode = mode }
      }))
    }
    if let setCollapsed {
      entries.append(.section(nil, [
        .choice(String(localized: "Collapse threads"), isOn: false) { setCollapsed(true) },
        .choice(String(localized: "Expand threads"), isOn: false) { setCollapsed(false) },
      ]))
    }
    return ScreenAction(id: .sortComments, title: String(localized: "Sort Comments"), systemImage: sort?.rawVal.icon ?? "arrow.up.arrow.down", content: .menu(entries))
  }

  static func findInComments(_ start: @escaping () -> Void) -> ScreenAction {
    ScreenAction(id: .findInComments, title: String(localized: "Find in Comments"), systemImage: "text.magnifyingglass", content: .button(start))
  }

  static func inboxFolder(_ folder: InboxFolder, set: @escaping (InboxFolder) -> Void) -> ScreenAction {
    ScreenAction(id: .inboxFolder, title: String(localized: "Show"), systemImage: folder.systemImage, content: .menu(InboxFolder.allCases.map { option in
      .choice(option.title, systemImage: option.systemImage, isOn: option == folder) { set(option) }
    }))
  }

  static func newPost(_ start: @escaping () -> Void) -> ScreenAction {
    ScreenAction(id: .newPost, title: String(localized: "New Post"), systemImage: "plus.bubble", content: .button(start))
  }

  static func markAllRead(_ run: @escaping () -> Void) -> ScreenAction {
    ScreenAction(id: .markAllRead, title: String(localized: "Mark All Read"), systemImage: "envelope.open", content: .button(run))
  }

  static func composeMessage(_ start: @escaping () -> Void) -> ScreenAction {
    ScreenAction(id: .composeMessage, title: String(localized: "New Message"), systemImage: "square.and.pencil", content: .button(start))
  }

  static func subredditInfo(_ sub: Subreddit, from place: NavPlace, nav: Nav) -> ScreenAction {
    ScreenAction(id: .subredditInfo, title: String(localized: "About r/\(sub.name?.name ?? "")"), systemImage: "info.circle", content: .button { [weak nav] in
      nav?.to(.subredditInfo(sub), from: place)
    })
  }

  static func openInBrowser(_ url: URL) -> ScreenAction {
    ScreenAction(id: .openInBrowser, title: String(localized: "Open in Browser"), systemImage: "safari", content: .button {
      UIApplication.shared.open(url)
    })
  }

  @MainActor
  static func switchAccount(
    manager: RedditCredentialsManager = .shared,
    selectedID: UUID? = nil,
    addAccount: @escaping @MainActor () -> Void = { WindowState.active.nav.present(.editingCredential(.init())) },
    logOut: @escaping @MainActor (RedditCredential) -> Void = { WindowState.active.logOut.ask($0) },
  ) -> ScreenAction? {
    guard let selected = selectedID.map({ manager.selectedCredential(id: $0) }) ?? manager.selectedCredential else { return nil }
    let credentials = manager.validCredentials
    var entries: [Entry] = []
    if credentials.contains(where: { $0.id != selected.id }) {
      entries.append(.section(nil, credentials.map { cred in
        .choice(cred.userName ?? String(localized: "Account"), isOn: cred.id == selected.id) {
          Defaults[.GeneralDefSettings].redditCredentialSelectedID = cred.id
        }
      }))
    }
    entries.append(.section(nil, [.choice(String(localized: "Add Account"), systemImage: "person.badge.plus", isOn: false) {
      addAccount()
    }]))
    entries.append(.section(nil, [.choice(LogOutConfirmation.title(selected), systemImage: "rectangle.portrait.and.arrow.right", isOn: false) {
      logOut(selected)
    }]))
    return ScreenAction(id: .switchAccount, title: String(localized: "Accounts"), systemImage: "person.2.circle", content: .menu(entries))
  }
}

struct ScreenActionToolbarButton: View {
  var action: ScreenAction

  var body: some View {
    switch action.content {
    case let .button(run):
      Button(action.title, systemImage: action.systemImage, action: run)
    case let .menu(entries):
      Menu {
        ScreenActionMenuItems(entries: entries)
      } label: {
        Label(action.title, systemImage: action.systemImage)
      }
    }
  }
}

struct ScreenActionMenuItems: View {
  var entries: [ScreenAction.Entry]

  var body: some View {
    ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
      EntryItem(entry: entry)
    }
  }

  private struct EntryItem: View {
    var entry: ScreenAction.Entry

    var body: some View {
      switch entry {
      case let .choice(title, _, isOn, select):
        Toggle(title, isOn: Binding(get: { isOn }, set: { _ in select() }))
      case let .submenu(title, systemImage, entries):
        Menu {
          ScreenActionMenuItems(entries: entries)
        } label: {
          if let systemImage {
            Label(title, systemImage: systemImage)
          } else {
            Text(title)
          }
        }
      case let .section(title?, entries):
        Section(title) {
          ScreenActionMenuItems(entries: entries)
        }
      case let .section(nil, entries):
        Section {
          ScreenActionMenuItems(entries: entries)
        }
      }
    }
  }
}

func toolbarEdit<T: Equatable>(from current: [T], to desired: [T]) -> (range: Range<Int>, insert: [T])? {
  guard current != desired else { return nil }
  var prefix = 0
  while prefix < current.count, prefix < desired.count, current[prefix] == desired[prefix] {
    prefix += 1
  }
  var suffix = 0
  while suffix < current.count - prefix, suffix < desired.count - prefix,
        current[current.count - 1 - suffix] == desired[desired.count - 1 - suffix]
  {
    suffix += 1
  }
  return (prefix ..< current.count - suffix, Array(desired[prefix ..< desired.count - suffix]))
}
