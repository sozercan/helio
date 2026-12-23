import SwiftUI

struct RequestFailureView: View {
  let failure: RequestFailure
  let text: LocalizedStringKey
  let retryTitle: LocalizedStringKey
  let retry: () -> Void
  @Environment(\.nav) private var nav
  @Environment(\.navColumn) private var navColumn

  var body: some View {
    VStack(spacing: 10) {
      if case let .gated(warning) = failure {
        Label("Content Warning", systemImage: "exclamationmark.triangle.fill")
          .font(.headline)
          .foregroundStyle(.orange)
        Text(warning.message)
          .multilineTextAlignment(.center)
          .font(.subheadline)
        HStack(spacing: 12) {
          if let webURL = warning.webURL {
            Button("Open on Reddit", systemImage: "safari") {
              nav.openWebFallback(webURL, from: navColumn, source: .contentWarning)
            }
            .buttonStyle(.actionSecondary)
          }
          Button("Reload", systemImage: "arrow.clockwise", action: retry)
            .buttonStyle(.actionSecondary)
        }
      } else {
        Group {
          if let explanation {
            Text(explanation)
          } else {
            Text(text)
          }
        }
        .multilineTextAlignment(.center)
        if failure.retryCanWork {
          Button(retryTitle, systemImage: "arrow.clockwise", action: retry)
            .buttonStyle(.actionSecondary)
        }
      }
    }
    .compositingGroup()
    .opacity(isGated ? 1 : 0.6)
  }

  private var isGated: Bool {
    if case .gated = failure {
      true
    } else {
      false
    }
  }

  private var explanation: String? {
    if failure.explanation == nil || failure == .status(403), let suspension = RedditCredentialsManager.profile.suspensionMessage {
      return suspension
    }
    return failure.explanation
  }
}
