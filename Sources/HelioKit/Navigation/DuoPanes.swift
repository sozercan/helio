import SwiftUI

enum DuoPosture: String, Codable, CaseIterable {
  case folded, flat, book, laptop

  var title: LocalizedStringKey {
    switch self {
    case .folded: "Folded"
    case .flat: "Fully Open"
    case .book: "Book"
    case .laptop: "Laptop"
    }
  }

  static func resolve(frame: CGRect, division: CGRect?, active: Bool, verticalBar: Bool) -> Self? {
    guard !frame.isEmpty else { return nil }
    guard let division else { return verticalBar ? .folded : nil }
    let vertical = division.height > division.width
    guard vertical ? division.minX > frame.minX && division.maxX < frame.maxX : division.minY > frame.minY && division.maxY < frame.maxY else { return nil }
    return active ? (vertical ? .book : .laptop) : .flat
  }
}

extension WindowMetrics {
  var duoPosture: DuoPosture? {
    DuoPosture.resolve(frame: contentFrame, division: divisionFrame, active: divisionActive, verticalBar: usesVerticalBar && !isWide)
  }
}

struct DuoDivision: Equatable {
  let stacked: Bool
  let length: CGFloat
  let gap: CGFloat

  init?(frame: CGRect, division: CGRect?, active: Bool, direction: LayoutDirection = .leftToRight) {
    guard let division, let posture = DuoPosture.resolve(frame: frame, division: division, active: active, verticalBar: false) else { return nil }
    stacked = division.width >= division.height
    guard !stacked || posture == .laptop else { return nil }
    let leading = direction == .rightToLeft ? frame.maxX - division.maxX : division.minX - frame.minX
    length = stacked ? division.minY - frame.minY : leading
    gap = stacked ? division.height : division.width
  }
}

struct DuoPair<First: View, Second: View>: View {
  @Environment(\.windowMetrics) private var metrics
  @Environment(\.layoutDirection) private var direction
  var enabled = true
  @ViewBuilder let first: (DuoDivision?) -> First
  @ViewBuilder let second: (DuoDivision) -> Second

  var body: some View {
    GeometryReader { proxy in
      let split = enabled ? DuoDivision(frame: proxy.frame(in: .global), division: metrics.divisionFrame, active: metrics.divisionActive, direction: direction) : nil
      let stacked = split?.stacked == true
      let layout = stacked ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
      layout {
        first(split)
          .environment(\.paneHingeEdges, split == nil || stacked ? [] : .trailing)
          .frame(width: stacked ? nil : split?.length, height: stacked ? split?.length : nil)
          .frame(maxWidth: split == nil || stacked ? .infinity : nil, maxHeight: stacked ? nil : .infinity)
        if let split {
          Divider().frame(width: stacked ? nil : split.gap, height: stacked ? split.gap : nil)
          second(split)
            .environment(\.paneHingeEdges, stacked ? [] : .leading)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }
    }
  }
}

enum ReadingPane {
  case combined, details, activity
}

extension EnvironmentValues {
  @Entry var readingPane = ReadingPane.combined
  @Entry var inspectMessage: Binding<Message?>?
}

struct DuoTabStack<Root: View>: View {
  let tab: Nav.TabIdentifier
  @Bindable var router: Router
  var ownProfile: DuoDestination?
  @ViewBuilder let root: () -> Root
  @Environment(\.nav) private var nav
  @Environment(\.useTheme) private var theme
  @Environment(\.screenAccount) private var account
  @State private var stack = Stack()
  @State private var message: Message?

  private final class Stack {}

  private var destination: DuoDestination? {
    if let entry = router.paneRootPath.last {
      return DuoDestination(entry: entry, stack: stack)
    }
    return router.showsProfileShortcut ? nil : ownProfile
  }

  var body: some View {
    DuoPair { split in
      NavigationStack(path: split == nil ? $router.fullPath : $router.tabPrimaryPath) {
        root()
          .ignoresPaneHingeInsets()
          .injectInTabDestinations(.tab(tab))
          .navigationDestination(isPresented: Binding(get: { split == nil && message != nil }, set: { presented in
            if !presented, router.pairedTab == nil {
              message = nil
            }
          })) {
            if let message {
              MessageDetail(message: message)
            }
          }
      }
      .columnContentWidth()
      .environment(\.readingPane, split == nil ? .combined : .details)
      .environment(\.inspectMessage, split != nil && tab == .inbox ? $message : nil)
      .onChange(of: split != nil, initial: true) { _, paired in
        router.pairedTab = paired ? tab : nil
      }
    } second: { _ in
      let place = NavPlace(tab: tab, column: .post)
      if let destination {
        DuoDetailStack(destination: destination, router: router, place: place)
      } else {
        NavigationStack(path: $router.tabDetailPath) {
          Group {
            if let selection = router.tabSelection {
              RouterDestinationView(dest: selection, place: place)
                .id(selection.route)
            } else if let message {
              MessageDetail(message: message)
            } else {
              ContentUnavailableView("No Selection", systemImage: "rectangle.split.2x1", description: Text("Choose an item to see it here."))
            }
          }
          .themedListBG(theme.lists.bg)
          .ignoresPaneHingeInsets()
          .attachViewControllerToRouter(tabID: tab)
          .injectInTabDestinations(place, measuresWidth: true)
          .toolbar {
            if router.tabSelection != nil || message != nil {
              ToolbarItem(placement: .topBarLeading) {
                Button("Close", systemImage: "xmark") {
                  router.fullPath = router.tabPrimaryPath
                  message = nil
                }
              }
            }
          }
        }
        .environment(\.navPlace, place)
        .columnContentWidth()
      }
    }
    .environment(\.screenStack, stack)
    .onChange(of: router.tabSelection) {
      if router.tabSelection != nil {
        message = nil
      }
    }
    .onChange(of: nav.inboxRoute.id) {
      if tab == .inbox {
        message = nil
      }
    }
    .onChange(of: account?.authorization) { message = nil }
  }
}

struct DuoDestination {
  enum Content {
    case profile(User, own: Bool)
    case community(Subreddit)
    case multireddit
  }

  let content: Content
  let state: ScreenState

  init(user: User, state: ScreenState) {
    content = .profile(user, own: true)
    self.state = state
  }

  @MainActor init?(entry: NavEntry, stack: AnyObject) {
    switch entry.route {
    case let .user(name): content = .profile(entry.user(name), own: false)
    case let .subredditInfo(feed): content = .community(entry.subreddit(feed))
    case .multiInfo: content = .multireddit
    default: return nil
    }
    state = entry.state(in: stack)
  }
}

struct DuoDetailStack: View {
  let destination: DuoDestination
  @Bindable var router: Router
  let place: NavPlace

  var body: some View {
    NavigationStack(path: $router.paneDetails) {
      Group {
        switch destination.content {
        case let .profile(user, own): UserView(user: user, isOwnProfile: own, state: destination.state)
        case let .community(subreddit): SubredditInfo(subreddit: subreddit, state: destination.state)
        case .multireddit:
          ContentUnavailableView("No Community Selected", systemImage: "rectangle.stack", description: Text("Choose a community to see its posts."))
        }
      }
      .environment(\.readingPane, .activity)
      .id(ObjectIdentifier(destination.state))
      .ignoresPaneHingeInsets()
      .attachViewControllerToRouter(tabID: place.tab)
      .injectInTabDestinations(place, measuresWidth: true)
    }
    .environment(\.navPlace, place)
    .columnContentWidth()
  }
}

private struct MessageDetail: View {
  let message: Message
  @Environment(\.composeMessage) private var compose
  @Environment(\.screenAccount) private var account

  var body: some View {
    if let data = message.data {
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          Text(data.subject ?? String(localized: "Message")).font(.headline)
          if let sender = data.author {
            Text("u/\(sender)").foregroundStyle(.secondary)
          }
          Text((data.body ?? "").inline).textSelection(.enabled)
          if let compose, message.identity.kind == .message, account?.user?.isNamed(data.author) != true {
            Button("Reply", systemImage: "arrowshape.turn.up.left") { compose(.reply(message)) }
          }
        }.frame(maxWidth: .infinity, alignment: .leading).padding()
      }
    }
  }
}
