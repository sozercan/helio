import SwiftUI

extension EnvironmentValues {
  @Entry var commentSearchFocusID: String?
  @Entry var revealComment: CommentRevealer?
  @Entry var commentSort: CommentSortOption = .confidence
}

@MainActor
final class CommentRevealer {
  var proxy: ScrollViewProxy?

  func callAsFunction(_ id: String) {
    withAnimation(motionAware(spring)) { proxy?.scrollTo(id) }
  }
}

struct CommentSearchBar: View {
  @Binding var query: String
  var position: Int?
  var matchCount: Int
  var step: (Int) -> Void
  var done: () -> Void

  @FocusState private var fieldFocused: Bool

  private var status: String {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return "" }
    guard matchCount > 0 else { return String(localized: "No matches") }
    guard let position else { return String(localized: "\(matchCount) matches") }
    return String(localized: "\(position + 1) of \(matchCount)")
  }

  var body: some View {
    HStack(spacing: 8) {
      HStack(spacing: 6) {
        Image(systemName: "magnifyingglass")
          .foregroundStyle(.secondary)
        TextField("Find in loaded comments", text: $query)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .submitLabel(.search)
          .focused($fieldFocused)
          .onSubmit { step(1) }
        if !status.isEmpty {
          Text(status)
            .font(.footnote.monospacedDigit())
            .foregroundStyle(.secondary)
            .fixedSize()
        }
      }
      .padding(.horizontal, 12)
      .frame(height: 44)
      .glassEffect(.regular.interactive(), in: Capsule())

      Button {
        step(-1)
      } label: {
        Image(systemName: "chevron.up")
          .frame(width: 44, height: 44)
      }
      .disabled(matchCount < 1)
      .glassEffect(.regular.interactive(), in: Circle())
      .accessibilityLabel("Previous match")
      .keyboardShortcut("g", modifiers: [.command, .shift])

      Button {
        step(1)
      } label: {
        Image(systemName: "chevron.down")
          .frame(width: 44, height: 44)
      }
      .disabled(matchCount < 1)
      .glassEffect(.regular.interactive(), in: Circle())
      .accessibilityLabel("Next match")
      .keyboardShortcut("g", modifiers: .command)

      Button {
        done()
      } label: {
        Image(systemName: "xmark")
          .frame(width: 44, height: 44)
      }
      .glassEffect(.regular.interactive(), in: Circle())
      .accessibilityLabel("Done")
      .keyboardShortcut(.cancelAction)
    }
    .buttonStyle(.plain)
    .onAppear { fieldFocused = true }
  }
}
