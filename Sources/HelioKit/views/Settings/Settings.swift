import Defaults
import SwiftUI
import VisionKit

struct Settings: View {
  @State var router: Router
  @Environment(\.useTheme) private var theme
  @Environment(\.windowMetrics) private var metrics
  @Default(.AppearanceDefSettings) private var appearance
  @Default(.BehaviorDefSettings) private var behavior
  @State private var query = ""
  @State private var searchPresented = false
  @FocusState private var searchFocused: Bool
  @State private var selected: SettingsSearchResult?

  private var hinge: CGRect? {
    guard let divider = metrics.divisionFrame, divider.height > divider.width,
          divider.minX > metrics.contentFrame.minX, divider.maxX < metrics.contentFrame.maxX else { return nil }
    return divider
  }

  private var wide: Bool {
    hinge != nil || (metrics.isWide && metrics.contentFrame.width >= 700)
  }

  var body: some View {
    Group {
      if wide {
        HStack(spacing: 0) {
          NavigationStack {
            directory
              .listStyle(.sidebar)
              .paneSearchable(text: $query, isPresented: $searchPresented, focused: $searchFocused, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search settings")
              .ignoresPaneHingeInsets()
          }
          .environment(\.paneHingeEdges, hinge == nil ? [] : .trailing)
          .frame(width: hinge.map { $0.minX - metrics.contentFrame.minX } ?? min(320, max(250, metrics.contentFrame.width * 0.32)))
          Divider().frame(width: hinge?.width ?? 1)
          NavigationStack(path: $router.settingsDetailPath) {
            destination(router.settingsCategory)
              .id(router.settingsCategory)
              .navigationDestination(for: NavEntry.self, destination: destination)
          }
          .environment(\.paneHingeEdges, hinge == nil ? [] : .leading)
          .columnContentWidth()
        }
      } else {
        NavigationStack(path: $router.fullPath) {
          directory
            .listStyle(.insetGrouped)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search settings")
            .readableWidth()
            .navigationDestination(for: NavEntry.self, destination: destination)
        }
        .columnContentWidth()
      }
    }
    .onChange(of: wide, initial: true) { _, wide in
      router.firstIsSidebarSelection = wide
    }
    .onChange(of: router.fullPath.last) { _, destination in
      if let selected, destination != selected.path(swipeAnywhere: behavior.enableSwipeAnywhere).last {
        self.selected = nil
      }
    }
  }

  private var directory: some View {
    List {
      PaneSearchRow(text: $query, isPresented: $searchPresented, focused: $searchFocused, prompt: "Search settings", horizontalPadding: 0)
      if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        Section {
          rows(SettingsSearchResult.app)
        }
        Section("Reading") {
          rows(SettingsSearchResult.reading)
        }
        Section("More") {
          rows(SettingsSearchResult.more)
        }
      } else {
        let results = SettingsSearchResult.matching(
          query, supportsCredentialSync: RedditCredentialsManager.shared.supportsCredentialSync,
          supportsLiveText: ImageAnalyzer.isSupported, supportsAppLock: Biometrics.supportsAppLock,
          showsDarkBackground: appearance.showsDarkBackground(themeID: theme.id),
        )
        if results.isEmpty {
          ContentUnavailableView.search(text: query)
        }
        rows(results)
      }
    }
    .themedListBG(theme.lists.bg)
    .listSectionSpacing(14)
    .navigationTitle("Settings")
    #if targetEnvironment(macCatalyst)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }

  private func rows(_ items: [SettingsSearchResult]) -> some View {
    ForEach(items) { item in
      let active = wide && router.settingsCategory == .setting(item.panel) && item.icon != nil
      Button {
        let path = item.path(swipeAnywhere: behavior.enableSwipeAnywhere)
        searchFocused = false
        selected = item.icon == nil ? item : nil
        router.fullPath = path
      } label: {
        HStack {
          if let icon = item.icon {
            Label(item.title, systemImage: icon)
              .labelStyle(NormalLabelStyle())
              .fontWeight(active ? .semibold : .regular)
          } else {
            VStack(alignment: .leading, spacing: 2) {
              Text(item.title)
              if let category = item.category {
                Text(category.title).font(.caption).foregroundStyle(Color.secondaryText)
              }
            }
          }
          Spacer()
          if !wide {
            Image(systemName: "chevron.right")
              .font(.footnote.weight(.semibold))
              .foregroundStyle(.tertiary)
              .accessibilityHidden(true)
          }
        }
        .frame(minHeight: 28)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityAddTraits(active ? .isSelected : [])
      .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
      .listRowBackground(rowBackground(active: active))
    }
  }

  @ViewBuilder
  private func rowBackground(active: Bool) -> some View {
    if wide {
      RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(active ? 0.14 : 0))
    } else {
      ThemedForegroundBG(theme: theme.lists.foreground)
    }
  }

  private func destination(_ destination: NavEntry) -> some View {
    ScrollViewReader { proxy in
      RouterDestinationView(dest: destination, place: .tab(.settings), tabID: .settings)
        .simultaneousGesture(
          DragGesture().onChanged { drag in
            if selected != nil, abs(drag.translation.height) > abs(drag.translation.width) {
              selected = nil
            }
          },
        )
        .task(id: selected?.id) {
          guard let selected, destination == router.fullPath.last else { return }
          await Task.yield()
          guard !Task.isCancelled else { return }
          proxy.scrollTo(selected.id, anchor: .center)
        }
    }
  }
}

extension Router {
  var settingsCategory: NavEntry {
    firstSelected ?? .setting(.appearance)
  }

  var settingsDetailPath: [NavEntry] {
    get { path }
    set {
      guard firstSelected != nil || !newValue.isEmpty else { return }
      fullPath = [settingsCategory] + newValue
    }
  }
}
