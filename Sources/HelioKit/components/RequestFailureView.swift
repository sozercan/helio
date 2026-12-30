import SwiftUI

struct RequestFailureView: View {
  let failure: RequestFailure
  let text: LocalizedStringKey
  let retryTitle: LocalizedStringKey
  let retry: () -> Void
  @Environment(\.nav) private var nav
  @Environment(\.navPlace) private var navPlace
  @Environment(\.screenAccount) private var account
  @State private var accepting = false
  @State private var acceptFailure: RequestFailure?

  var body: some View {
    VStack(spacing: 10) {
      if case let .gated(warning) = failure {
        Label("Content Warning", systemImage: "exclamationmark.triangle.fill")
          .font(.headline)
          .foregroundStyle(.orange)
        Text(warning.message)
          .multilineTextAlignment(.center)
          .font(.subheadline)
        if let acceptHint = acceptHint(for: warning) {
          Text(acceptHint)
            .multilineTextAlignment(.center)
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        Group {
          if canAccept {
            continueButton(warning)
          }
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { warningButtons(warning) }
            VStack(spacing: 12) { warningButtons(warning) }
          }
        }
        .disabled(accepting)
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

  private func continueButton(_ warning: GatedSubredditWarning) -> some View {
    Button {
      accept(warning)
    } label: {
      Text("Continue")
        .opacity(accepting ? 0 : 1)
        .overlay {
          if accepting {
            ProgressView()
          }
        }
    }
    .buttonStyle(.action)
  }

  @ViewBuilder
  private func warningButtons(_ warning: GatedSubredditWarning) -> some View {
    if let webURL = warning.webURL {
      Button("Open on Reddit", systemImage: "safari") {
        nav.openWebFallback(webURL, from: navPlace, source: .contentWarning)
      }
      .buttonStyle(.actionSecondary)
    }
    Button("Reload", systemImage: "arrow.clockwise", action: retry)
      .buttonStyle(.actionSecondary)
  }

  private var canAccept: Bool {
    account?.credential?.isWebSession == true
  }

  private func acceptHint(for warning: GatedSubredditWarning) -> String? {
    let user = account?.user.map { "u/\($0.name)" } ?? String(localized: "this account")
    let refused = String(localized: "Reddit didn't accept that from Helio. Accept the warning on Reddit, signed in as \(user), then reload.")
    return switch acceptFailure {
    case let failure? where failure.isTransient: String(localized: "Couldn't reach Reddit. Try again.")
    case let .rateLimited(until?): RedditRateLimit.retryText(until: until)
    case .some: refused
    case nil where canAccept && AcceptedContentWarnings.shared.contains(warning.subreddit, for: account): refused
    case nil: canAccept ? nil : String(localized: "Accept the warning on Reddit, signed in as \(user), then reload.")
    }
  }

  private func accept(_ warning: GatedSubredditWarning) {
    guard !accepting, let credential = account?.credential else { return }
    accepting = true
    acceptFailure = nil
    Task {
      let result = await RedditAPI.shared.acceptContentWarning(for: warning.subreddit, account: credential)
      accepting = false
      switch result {
      case .success:
        AcceptedContentWarnings.shared.insert(warning.subreddit, for: account)
        retry()
      case let .failure(failure): acceptFailure = failure
      }
    }
  }

  private var isGated: Bool {
    if case .gated = failure {
      true
    } else {
      false
    }
  }

  private var explanation: String? {
    if failure.explanation == nil || failure == .status(403), let suspension = RedditCredentialsManager.profile.suspensionMessage(for: account?.authorization) {
      return suspension
    }
    return failure.explanation
  }
}
