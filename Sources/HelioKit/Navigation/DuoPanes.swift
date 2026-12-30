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

extension EnvironmentValues {
  @Entry var inspectMessage: Binding<Message?>?
}

struct DuoTabStack<Root: View>: View {
  let tab: Nav.TabIdentifier
  @Bindable var router: Router
  var ownProfile: DuoProfile?
  @ViewBuilder let root: () -> Root
  @Environment(\.nav) private var nav
  @Environment(\.useTheme) private var theme
  @Environment(\.screenAccount) private var account
  @State private var stack = Stack()
  @State private var message: Message?

  private final class Stack {}

  private var profile: DuoProfile? {
    if let entry = router.profilePath.last { return DuoProfile(entry: entry, stack: stack) }
    return router.showsProfileShortcut ? nil : ownProfile
  }

  var body: some View {
    DuoPair { split in
      NavigationStack(path: split == nil ? $router.fullPath : $router.tabPrimaryPath) {
        root()
          .ignoresPaneHingeInsets()
          .injectInTabDestinations(.tab(tab))
          .navigationDestination(isPresented: Binding(get: { split == nil && message != nil }, set: { presented in
            if !presented, router.pairedTab == nil { message = nil }
          })) {
            if let message { MessageDetail(message: message) }
          }
      }
      .columnContentWidth()
      .environment(\.profilePane, split == nil ? .combined : .details)
      .environment(\.inspectMessage, split != nil && tab == .inbox ? $message : nil)
      .onChange(of: split != nil, initial: true) { _, paired in
        router.pairedTab = paired ? tab : nil
      }
    } second: { _ in
      let place = NavPlace(tab: tab, column: .post)
      if let profile {
        DuoProfileActivity(profile: profile, router: router, place: place)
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
    .onChange(of: router.tabSelection) { if router.tabSelection != nil { message = nil } }
    .onChange(of: nav.inboxRoute.id) { if tab == .inbox { message = nil } }
    .onChange(of: account?.authorization) { message = nil }
  }
}

struct DuoProfile {
  let user: User
  let state: ScreenState
  let own: Bool

  init(user: User, state: ScreenState) {
    self.user = user
    self.state = state
    own = true
  }

  @MainActor init?(entry: NavEntry, stack: AnyObject) {
    guard case let .user(name) = entry.route else { return nil }
    user = entry.user(name)
    state = entry.state(in: stack)
    own = false
  }
}

struct DuoProfileActivity: View {
  let profile: DuoProfile
  @Bindable var router: Router
  let place: NavPlace

  var body: some View {
    NavigationStack(path: $router.profileDetails) {
      UserView(user: profile.user, isOwnProfile: profile.own, state: profile.state)
        .environment(\.profilePane, .activity)
        .id(ObjectIdentifier(profile.state))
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
          if let sender = data.author { Text("u/\(sender)").foregroundStyle(.secondary) }
          Text((data.body ?? "").inline).textSelection(.enabled)
          if let compose, message.identity.kind == .message, account?.user?.isNamed(data.author) != true {
            Button("Reply", systemImage: "arrowshape.turn.up.left") { compose(.reply(message)) }
          }
        }.frame(maxWidth: .infinity, alignment: .leading).padding()
      }
    }
  }
}
