import Defaults
import SwiftUI

struct PostSwipePanel: View {
  @Default(.PostLinkDefSettings) private var settings

  var body: some View {
    SwipePanel(actions: $settings.swipeActions)
      .navigationTitle("Posts Swipe Settings")
  }
}

struct CommentSwipePanel: View {
  @Default(.CommentLinkDefSettings) private var settings

  var body: some View {
    SwipePanel(actions: $settings.swipeActions)
      .navigationTitle("Comments Swipe Settings")
  }
}

private struct SwipePanel<Action: SwipeAction>: View {
  @Environment(\.useTheme) private var theme
  @Binding var actions: SwipeActionsSet<Action>

  var body: some View {
    List {
      Section {
        picker("Drag Left", image: "dragLeft", selection: $actions.leftFirst)
        picker("Drag Right", image: "dragRight", selection: $actions.rightFirst)
        picker("Long Drag Left", image: "longDragLeft", selection: $actions.leftSecond)
        picker("Long Drag Right", image: "longDragRight", selection: $actions.rightSecond)
      }
      .themedListSection()
    }
    .themedListBG(theme.lists.bg)
    .navigationBarTitleDisplayMode(.inline)
  }

  private func picker(_ title: LocalizedStringKey, image: String, selection: Binding<Action>) -> some View {
    Picker(selection: selection) {
      ForEach(Action.allCases) { action in
        let style = action.command.style
        Label(style.label, systemImage: style.icon.normal).tag(action)
      }
    } label: {
      Label(title, image: image)
    }
  }
}
