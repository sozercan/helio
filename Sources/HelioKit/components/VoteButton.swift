import SwiftUI

extension Color {
  static let upvote = Color(UIColor(light: UIColor(hex: "FF5D00"), dark: UIColor(hex: "F36700")))
  static let downvote = Color(UIColor(light: UIColor(hex: "565FE3"), dark: UIColor(hex: "6263E1")))
  static let upvoteText = Color(UIColor(light: UIColor(hex: "C84300"), dark: UIColor(hex: "F36700")))
  static let downvoteText = Color(UIColor(light: UIColor(hex: "565FE3"), dark: UIColor(hex: "7B7CE8")))
}

extension EnvironmentValues {
  @Entry var glassVoteButtons = false
  @Entry var votesOverMedia = false
}

struct VoteButton: View, Equatable {
  static let size: CGFloat = 30
  static let glassSize: CGFloat = 34
  static let hitSize: CGFloat = 44

  static func == (lhs: VoteButton, rhs: VoteButton) -> Bool {
    lhs.active == rhs.active && lhs.color == rhs.color && lhs.image == rhs.image && lhs.label == rhs.label && lhs.inCapsule == rhs.inCapsule
  }

  var active: Bool
  var color: Color
  var image: String
  var label: LocalizedStringKey
  var inCapsule = false
  var action: () -> Void
  @Environment(\.glassVoteButtons) private var glass
  @Environment(\.votesOverMedia) private var overMedia
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    Button(action: action) {
      Image(systemName: image)
        .font(.system(size: 17, weight: .medium))
        .symbolEffect(active ? .bounce.up : .bounce.down, options: .speed(2.75), value: active)
        .foregroundStyle(active ? color.readableSymbolColor(in: colorScheme) : overMedia ? Color.white : Color.secondary)
        .frame(width: glass ? VoteButton.glassSize : VoteButton.size, height: glass ? VoteButton.glassSize : VoteButton.size)
        .background(color.opacity(active && !glass ? 1 : 0), in: RoundedRectangle(cornerRadius: inCapsule ? VoteButton.size / 2 : 8, style: .continuous))
        .modifier(VoteGlass(enabled: glass, tint: active ? color : nil))
        .frame(width: VoteButton.hitSize, height: VoteButton.hitSize)
        .contentShape(Rectangle())
        .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 10, style: .continuous).inset(by: 5))
    }
    .buttonStyle(.plain)
    .hoverEffect(.highlight)
    .accessibilityLabel(label)
    .accessibilityAddTraits(active ? .isSelected : [])
  }
}

private struct VoteGlass: ViewModifier {
  let enabled: Bool
  let tint: Color?

  func body(content: Content) -> some View {
    if enabled {
      content.glassEffect(tint.map { .regular.tint($0) } ?? .identity, in: Circle())
    } else {
      content
    }
  }
}
