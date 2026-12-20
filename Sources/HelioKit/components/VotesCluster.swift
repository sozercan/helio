import Defaults
import Pow
import SwiftUI

struct VotesKit: Equatable, Identifiable {
  let ups: Int
  let ratio: Double
  let likes: Bool?
  let id: String
  var scoreHidden = false
}

struct VotesCluster: View, Equatable {
  static let verticalWidth: Double = VoteButton.hitSize
  static func == (lhs: VotesCluster, rhs: VotesCluster) -> Bool {
    lhs.votesKit == rhs.votesKit
  }

  var votesKit: VotesKit
  var voteAction: (RedditAPI.VoteAction) async -> Bool?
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
        VotesClusterHorizontal(id: votesKit.id, likes: votesKit.likes, ups: votesKit.ups, scoreHidden: votesKit.scoreHidden, upvote_ratio: votesKit.ratio, upvote: upvote, downvote: downvote, showUpVoteRatio: showUpVoteRatio)
      }
    }
    .appSensoryFeedback(.impact(weight: .medium), trigger: hapticTrigger)
  }
}

struct VotesClusterHorizontal: View, Equatable {
  static func == (lhs: VotesClusterHorizontal, rhs: VotesClusterHorizontal) -> Bool {
    lhs.id == rhs.id && lhs.likes == rhs.likes && lhs.ups == rhs.ups && lhs.scoreHidden == rhs.scoreHidden && lhs.upvote_ratio == rhs.upvote_ratio && lhs.showUpVoteRatio == rhs.showUpVoteRatio
  }

  let id: String
  let likes: Bool?
  let ups: Int
  var scoreHidden = false
  let upvote_ratio: Double
  let upvote: () -> Void
  let downvote: () -> Void
  var showUpVoteRatio: Bool
  @Environment(\.useTheme) private var theme
  @Environment(\.controlSize) private var controlSize

  var body: some View {
    HStack(spacing: controlSize == .small ? 0 : showUpVoteRatio ? 4 : 8) {
      VoteButton(active: likes ?? false, color: theme.posts.badge.upvoteFill, image: "arrow.up", label: "Upvote", action: upvote)

      VotesClusterInfo(ups: ups, scoreHidden: scoreHidden, likes: likes, likeRatio: upvote_ratio, showUpVoteRatio: showUpVoteRatio)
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
  var ups: Int
  var scoreHidden = false
  var likes: Bool?
  var likeRatio: CGFloat?
  var showUpVoteRatio: Bool

  @State var flyingNumber: FlyingNumberInfo
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.useTheme) private var theme

  init(ups: Int, scoreHidden: Bool = false, likes: Bool? = nil, likeRatio: CGFloat? = nil, showUpVoteRatio: Bool) {
    self.ups = ups
    self.scoreHidden = scoreHidden
    self.likes = likes
    self.likeRatio = likeRatio
    self.showUpVoteRatio = showUpVoteRatio
    self._flyingNumber = .init(initialValue: FlyingNumberInfo(counter: 0, color: likes))
  }

  var body: some View {
    VStack(spacing: 0) {
      Text(scoreHidden ? " " : formatBigNumber(ups))
        .contentTransition(.numericText())
        .foregroundStyle(theme.posts.badge.voteColor(likes, neutral: theme.posts.badge.neutralScoreColor))
        .fontSize(16, .semibold)
        .accessibilityLabel(scoreHidden ? String(localized: "Score hidden") : "\(formatBigNumber(ups)) points")
        .changeEffect(
          .rise(origin: UnitPoint(x: 0.75, y: 0.25)) {
            Text(flyingNumber.value > 0 ? "+\(flyingNumber.value)" : "\(flyingNumber.value)")
              .foregroundStyle(theme.posts.badge.voteColor(flyingNumber.color, neutral: theme.posts.badge.neutralScoreColor))
              .font(.system(size: 12, weight: .semibold))
          },
          value: flyingNumber,
          isEnabled: !reduceMotion && !scoreHidden,
        )
      if showUpVoteRatio {
        if likeRatio != nil, let ratio = likeRatio {
          HStack(spacing: 1) {
            Image(systemName: "face.smiling")
            Text(String(Int(ratio * 100)) + "%")
          }
          .fontSize(12, .medium)
          .foregroundStyle(theme.posts.badge.neutralScoreColor)
        }
      }
    }
    .onChange(of: ups) { oldValue, newValue in
      flyingNumber.counter += 1
      flyingNumber.value = newValue - oldValue
      flyingNumber.color = likes
    }
  }
}
