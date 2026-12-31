import Pow
import SwiftUI

struct VotesKit: Equatable, Identifiable {
  let score: Score
  let ratio: Double
  let likes: Bool?
  let id: String
}

struct VotesCluster: View, Equatable {
  static let verticalWidth: Double = VoteButton.hitSize
  static func == (lhs: VotesCluster, rhs: VotesCluster) -> Bool {
    lhs.votesKit == rhs.votesKit
  }

  var votesKit: VotesKit
  var voteAction: (RedditAPI.VoteAction) async -> Bool
  var vertical = false
  var showScore = true
  var showUpVoteRatio: Bool
  @State private var hapticTrigger = 0
  @Environment(\.useTheme) private var theme

  func upvote() {
    hapticTrigger += 1
    Task(priority: .background) {
      _ = await voteAction(.up)
    }
  }

  func downvote() {
    hapticTrigger += 1
    Task(priority: .background) {
      _ = await voteAction(.down)
    }
  }

  var body: some View {
    Group {
      if vertical {
        VotesClusterVertical(id: votesKit.id, likes: votesKit.likes, upvote: upvote, downvote: downvote)
      } else if !showScore {
        HStack(spacing: 0) {
          VoteButton(active: votesKit.likes ?? false, color: theme.posts.badge.upvoteFill, image: "arrow.up", label: "Upvote", action: upvote)
          VoteButton(active: !(votesKit.likes ?? true), color: theme.posts.badge.downvoteFill, image: "arrow.down", label: "Downvote", action: downvote)
        }
      } else {
        VotesClusterHorizontal(id: votesKit.id, likes: votesKit.likes, score: votesKit.score, upvote_ratio: votesKit.ratio, upvote: upvote, downvote: downvote, showUpVoteRatio: showUpVoteRatio)
      }
    }
    .appSensoryFeedback(.impact(weight: .medium), trigger: hapticTrigger)
  }
}

struct VotesClusterHorizontal: View, Equatable {
  static func == (lhs: VotesClusterHorizontal, rhs: VotesClusterHorizontal) -> Bool {
    lhs.id == rhs.id && lhs.likes == rhs.likes && lhs.score == rhs.score && lhs.upvote_ratio == rhs.upvote_ratio && lhs.showUpVoteRatio == rhs.showUpVoteRatio
  }

  let id: String
  let likes: Bool?
  let score: Score
  let upvote_ratio: Double
  let upvote: () -> Void
  let downvote: () -> Void
  var showUpVoteRatio: Bool
  @Environment(\.useTheme) private var theme
  @Environment(\.controlSize) private var controlSize

  var body: some View {
    HStack(spacing: controlSize == .small ? 0 : showUpVoteRatio ? 4 : 8) {
      VoteButton(active: likes ?? false, color: theme.posts.badge.upvoteFill, image: "arrow.up", label: "Upvote", action: upvote)

      VotesClusterInfo(score: score, likes: likes, likeRatio: upvote_ratio, showUpVoteRatio: showUpVoteRatio)
        .allowsHitTesting(false)
        .id(id)

      VoteButton(active: !(likes ?? true), color: theme.posts.badge.downvoteFill, image: "arrow.down", label: "Downvote", action: downvote)
    }
    .scaleEffect(1)
  }
}

struct VotesClusterVertical: View, Equatable {
  static func == (lhs: VotesClusterVertical, rhs: VotesClusterVertical) -> Bool {
    lhs.likes == rhs.likes && lhs.id == rhs.id
  }

  var id: String
  let likes: Bool?
  let upvote: () -> Void
  let downvote: () -> Void
  @Environment(\.useTheme) private var theme
  var body: some View {
    VStack(spacing: 0) {
      VoteButton(active: likes ?? false, color: theme.posts.badge.upvoteFill, image: "arrow.up", label: "Upvote", action: upvote)

      VoteButton(active: !(likes ?? true), color: theme.posts.badge.downvoteFill, image: "arrow.down", label: "Downvote", action: downvote)
    }
    .frame(width: VotesCluster.verticalWidth, alignment: .top)
  }
}

struct FlyingNumberInfo: Equatable {
  var counter: Int
  var value: Int = 0
  var color: Bool?
}

struct VotesClusterInfo: View {
  var score: Score
  var likes: Bool?
  var likeRatio: CGFloat?
  var showUpVoteRatio: Bool

  @State var flyingNumber: FlyingNumberInfo
  @Environment(\.votesOverMedia) private var overMedia
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.useTheme) private var theme

  init(score: Score, likes: Bool? = nil, likeRatio: CGFloat? = nil, showUpVoteRatio: Bool) {
    self.score = score
    self.likes = likes
    self.likeRatio = likeRatio
    self.showUpVoteRatio = showUpVoteRatio
    self._flyingNumber = .init(initialValue: FlyingNumberInfo(counter: 0, color: likes))
  }

  var body: some View {
    VStack(spacing: 0) {
      Text(score.text ?? " ")
        .contentTransition(.numericText())
        .foregroundStyle(theme.posts.badge.voteColor(overMedia ? nil : likes, neutral: theme.posts.badge.neutralScoreColor))
        .fontSize(16, .semibold)
        .accessibilityLabel(score.spokenText)
        .changeEffect(
          .rise(origin: UnitPoint(x: 0.75, y: 0.25)) {
            Text(flyingNumber.value > 0 ? "+\(flyingNumber.value)" : "\(flyingNumber.value)")
              .foregroundStyle(theme.posts.badge.voteColor(flyingNumber.color, neutral: theme.posts.badge.neutralScoreColor))
              .font(.system(size: 12, weight: .semibold))
          },
          value: flyingNumber,
          isEnabled: !reduceMotion && score != .hidden,
        )
      if showUpVoteRatio {
        if likeRatio != nil, let ratio = likeRatio {
          HStack(spacing: 1) {
            Image(systemName: "face.smiling")
            Text(Double(ratio), format: .percent.precision(.fractionLength(0)))
          }
          .fontSize(12, .medium)
          .foregroundStyle(theme.posts.badge.neutralScoreColor)
        }
      }
    }
    .onChange(of: score) { old, new in
      guard let oldValue = old.points, let newValue = new.points else { return }
      flyingNumber.counter += 1
      flyingNumber.value = newValue - oldValue
      flyingNumber.color = likes
    }
  }
}
