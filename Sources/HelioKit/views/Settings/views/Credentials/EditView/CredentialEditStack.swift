import SwiftUI

struct CredentialEditStack: View {
  @State private var player = AVLooperPlayer(url: Bundle.main.url(forResource: "auth-ext", withExtension: "mov")!)
  @State private var draft: CredentialDraft
  @State private var navPath: [Mode] = []

  init(draft: CredentialDraft) {
    _draft = State(initialValue: draft)
  }

  enum Mode: Int, Hashable { case assistant, advanced, webLogin }

  var body: some View {
    NavigationStack(path: $navPath) {
      CredentialEditView(draft: $draft, navPath: $navPath)
        .navigationDestination(for: Mode.self) { mode in
          switch mode {
          case .assistant: CredentialEditAssistantMode(player: player, draft: $draft, nav: $navPath)
          case .advanced: CredentialEditAdvancedMode(draft: $draft)
          case .webLogin: RedditWebLoginView(credential: draft.original)
          }
        }
    }
  }
}
