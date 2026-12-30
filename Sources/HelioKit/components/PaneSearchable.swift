import SwiftUI

extension View {
  func paneSearchable(text: Binding<String>, isPresented: Binding<Bool>, focused: FocusState<Bool>.Binding, placement: SearchFieldPlacement = .automatic, prompt: LocalizedStringKey? = nil, inList: Bool = false) -> some View {
    modifier(PaneSearchable(text: text, isPresented: isPresented, focused: focused, placement: placement, prompt: prompt, inList: inList))
  }
}

private struct PaneSearchable: ViewModifier {
  @Binding var text: String
  @Binding var isPresented: Bool
  var focused: FocusState<Bool>.Binding
  let placement: SearchFieldPlacement
  let prompt: LocalizedStringKey?
  let inList: Bool
  @Environment(\.paneHingeEdges) private var paneHingeEdges

  func body(content: Content) -> some View {
    if inList || paneHingeEdges.contains(.trailing) {
      ScrollViewReader { proxy in
        content
          .onChange(of: isPresented) { _, presented in
            if presented {
              withAnimation { proxy.scrollTo(PaneSearchRow.rowID, anchor: .top) }
            }
          }
      }
    } else {
      content
        .searchable(text: $text, isPresented: $isPresented, placement: placement, prompt: prompt.map { Text($0) })
        .searchFocused(focused)
    }
  }
}

struct PaneSearchRow: View {
  static let rowID = "pane-search-row"

  @Binding var text: String
  @Binding var isPresented: Bool
  var focused: FocusState<Bool>.Binding
  var prompt: LocalizedStringKey = "Search"
  var horizontalPadding: CGFloat = 16
  var inList = false
  @Environment(\.paneHingeEdges) private var paneHingeEdges

  var body: some View {
    if inList || paneHingeEdges.contains(.trailing) {
      PaneSearchField(text: $text, focused: focused, prompt: prompt, horizontalPadding: horizontalPadding)
        .onAppear(perform: focusIfRequested)
        .onChange(of: isPresented) { focusIfRequested() }
        .id(Self.rowID)
        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 0, trailing: 0))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .selectionDisabled()
    }
  }

  private func focusIfRequested() {
    guard isPresented else { return }
    isPresented = false
    Task { @MainActor in focused.wrappedValue = true }
  }
}

private struct PaneSearchField: View {
  @Binding var text: String
  var focused: FocusState<Bool>.Binding
  let prompt: LocalizedStringKey
  let horizontalPadding: CGFloat

  var body: some View {
    HStack(spacing: 8) {
      HStack(spacing: 8) {
        Image(systemName: "magnifyingglass")
          .accessibilityHidden(true)
        TextField(prompt, text: $text)
          .focused(focused)
          .submitLabel(.search)
        if !text.isEmpty {
          Button("Clear search", systemImage: "xmark.circle.fill") { text = "" }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
        }
      }
      .padding(.horizontal, 14)
      .padding(.vertical, 6)
      .frame(minHeight: 44)
      .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
      .contentShape(Capsule())
      .onTapGesture { focused.wrappedValue = true }

      if focused.wrappedValue {
        Button {
          text = ""
          focused.wrappedValue = false
        } label: {
          Image(systemName: "xmark")
            .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
        .accessibilityLabel("Cancel search")
      }
    }
    .animation(.default, value: focused.wrappedValue)
    .padding(.horizontal, horizontalPadding)
    .padding(.bottom, 10)
  }
}
