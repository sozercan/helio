import Defaults
import SwiftUI

struct UserTag: Codable, Hashable, Defaults.Serializable {
  enum Tint: String, Codable, CaseIterable, Identifiable {
    case blue, green, orange, pink, purple, red, gray

    var id: Self {
      self
    }

    var title: String {
      switch self {
      case .blue: String(localized: "Blue")
      case .green: String(localized: "Green")
      case .orange: String(localized: "Orange")
      case .pink: String(localized: "Pink")
      case .purple: String(localized: "Purple")
      case .red: String(localized: "Red")
      case .gray: String(localized: "Gray")
      }
    }

    var color: Color {
      switch self {
      case .blue: .blue
      case .green: .green
      case .orange: .orange
      case .pink: .pink
      case .purple: .purple
      case .red: .red
      case .gray: .gray
      }
    }
  }

  var text: String
  var tint: Tint

  static let maxLength = 40
}

extension Defaults.Keys {
  static let userTags = Key<[String: UserTag]>("userTags", default: [:])
}

@MainActor
@Observable
final class UserTags {
  static let shared = UserTags(observesDefaults: true)

  private(set) var tags: [String: UserTag]
  private let store: (([String: UserTag]) -> Void)?
  @ObservationIgnored private var observation: Task<Void, Never>?

  init(tags: [String: UserTag] = Defaults[.userTags], store: (([String: UserTag]) -> Void)? = { Defaults[.userTags] = $0 }, observesDefaults: Bool = false) {
    self.tags = tags
    self.store = store
    guard observesDefaults else { return }
    observation = Task { @MainActor [weak self] in
      for await updated in Defaults.updates(.userTags, initial: false) {
        guard let self else { return }
        self.refresh(from: updated)
      }
    }
  }

  func refresh(from stored: [String: UserTag]) {
    if stored != tags {
      tags = stored
    }
  }

  static func key(_ username: String) -> String {
    ContentFilter.normalizedUser(username)
  }

  func tag(for username: String) -> UserTag? {
    guard !tags.isEmpty else { return nil }
    return tags[Self.key(username)]
  }

  func setTag(_ tag: UserTag?, for username: String) {
    let key = Self.key(username)
    guard !key.isEmpty else { return }
    if var tag {
      tag.text = String(tag.text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(UserTag.maxLength))
      tags[key] = tag.text.isEmpty ? nil : tag
    } else {
      tags[key] = nil
    }
    store?(tags)
  }
}

struct UserTagChip: View {
  var tag: UserTag
  var fontSize: CGFloat

  var body: some View {
    Text(tag.text)
      .contentFont(max(fontSize - 2, 10), .semibold, relativeTo: .meta)
      .lineLimit(1)
      .padding(.horizontal, 6)
      .padding(.vertical, 1)
      .foregroundStyle(tag.tint.color)
      .background(tag.tint.color.opacity(0.15), in: Capsule())
      .accessibilityLabel("Tag: \(tag.text)")
  }
}

struct UserTagSheet: View {
  var username: String

  @Environment(\.dismiss) private var dismiss
  @State private var text = ""
  @State private var tint = UserTag.Tint.blue

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("Tag", text: $text)
            .onChange(of: text) {
              if text.count > UserTag.maxLength {
                text = String(text.prefix(UserTag.maxLength))
              }
            }
          Picker("Color", selection: $tint) {
            ForEach(UserTag.Tint.allCases) { tint in
              Label(tint.title, systemImage: "circle.fill")
                .foregroundStyle(tint.color)
                .tag(tint)
            }
          }
        } footer: {
          Text("Tags are private. They stay on your devices and are never sent to Reddit.")
        }
        if UserTags.shared.tag(for: username) != nil {
          Section {
            Button("Remove Tag", role: .destructive) {
              UserTags.shared.setTag(nil, for: username)
              dismiss()
            }
          }
        }
      }
      .navigationTitle("Tag u/\(username)")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            UserTags.shared.setTag(UserTag(text: text, tint: tint), for: username)
            dismiss()
          }
          .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }
    }
    .commandTarget(CommandTargets.Target(kind: .modal, place: .posts(.feed)))
    .onAppear {
      if let existing = UserTags.shared.tag(for: username) {
        text = existing.text
        tint = existing.tint
      }
    }
  }
}
