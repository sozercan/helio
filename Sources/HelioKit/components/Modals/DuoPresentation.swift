import SwiftUI

struct PostCompanion<Preview: View>: View {
  let subreddit: String
  let account: ScreenAccount?
  @Binding var rulesFor: String?
  var original = false
  @ViewBuilder let preview: () -> Preview

  var body: some View {
    VStack(spacing: 0) {
      Picker("Show", selection: Binding(get: { rulesFor == subreddit }, set: { rulesFor = $0 ? subreddit : nil })) {
        Text(original ? "Original" : "Live Preview").tag(false)
        Text("Rules").tag(true)
      }
      .pickerStyle(.segmented)
      .padding()
      if rulesFor == subreddit {
        if let name = SubredditName(subreddit) {
          List {
            Section("r/\(name.name)") {
              SubredditRulesTab(subreddit: Subreddit(.subreddit(name)))
            }
          }
          .listStyle(.plain)
          .environment(\.screenAccount, account)
          .id(name)
        } else {
          ContentUnavailableView("Choose a subreddit to see its rules", systemImage: "list.bullet")
        }
      } else {
        preview()
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(.background)
  }
}

extension View {
  func duoSheet<Item: Identifiable>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil, supportsPair: @escaping (Item) -> Bool = { _ in true }, @ViewBuilder content: @escaping (Item) -> some View) -> some View {
    modifier(DuoPresentation(item: item, onDismiss: onDismiss, supportsPair: supportsPair, sheetContent: content))
  }
}

private struct DuoPresentation<Item: Identifiable, Sheet: View>: ViewModifier {
  @Binding var item: Item?
  let onDismiss: (() -> Void)?
  let supportsPair: (Item) -> Bool
  let sheetContent: (Item) -> Sheet
  @Environment(\.windowMetrics) private var metrics
  @State private var choice: (id: Item.ID, full: Bool)?

  private func presentation(full: Bool) -> Binding<Item?> {
    guard let choice, choice.full == full else { return .constant(nil) }
    return Binding {
      item?.id == choice.id ? item : nil
    } set: { value in
      if item?.id == choice.id {
        item = value
      }
    }
  }

  func body(content: Content) -> some View {
    content
      .onChange(of: item?.id, initial: true) {
        choice = item.map { ($0.id, supportsPair($0) && metrics.duoPosture != nil) }
      }
      .sheet(item: presentation(full: false), onDismiss: onDismiss, content: sheetContent)
      .fullScreenCover(item: presentation(full: true), onDismiss: onDismiss, content: sheetContent)
  }
}

struct DuoComposer<Editor: View, Companion: View>: View {
  @Environment(\.windowMetrics) private var metrics
  @Environment(\.layoutDirection) private var direction
  var editorLeading = false
  var enabled = true
  @ViewBuilder let editor: (Bool) -> Editor
  @ViewBuilder let companion: () -> Companion

  var body: some View {
    GeometryReader { proxy in
      let split = enabled ? DuoDivision(frame: proxy.frame(in: .global), division: metrics.divisionFrame, active: metrics.divisionActive, direction: direction) : nil
      let stacked = split?.stacked == true
      let first = editorLeading && !stacked
      let layout = stacked ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
      layout {
        if let split, !first {
          companion()
            .frame(width: stacked ? nil : split.length, height: stacked ? split.length : nil)
          Divider().frame(width: stacked ? nil : split.gap, height: stacked ? split.gap : nil)
        }
        editor(split != nil)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .frame(width: first ? split?.length : nil)
        if let split, first {
          Divider().frame(width: split.gap)
          companion().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }
    }
  }
}
