import Pow
import SwiftUI

struct VotesKit: Equatable, Identifiable {
  let score: Score
  let ratio: Double
  let likes: Bool?
  let id: String
}

struct VotesCluster: View, Equatable {
  enum CapsulePlace {
    case feed, postPage
  }

  static let verticalWidth: Double = VoteButton.hitSize
  static func == (lhs: VotesCluster, rhs: VotesCluster) -> Bool {
    lhs.votesKit == rhs.votesKit && lhs.vertical == rhs.vertical && lhs.capsule == rhs.capsule && lhs.showUpVoteRatio == rhs.showUpVoteRatio
  }

  var votesKit: VotesKit
  var voteAction: (RedditAPI.VoteAction) async -> Bool
  var vertical = false
  var capsule: CapsulePlace?
  var showUpVoteRatio: Bool
  @State private var hapticTrigger = 0
  @Environment(\.useTheme) private var theme
  @Environment(\.colorScheme) private var colorScheme

  private func capsuleScoreColor(_ badge: BadgeTheme, title: ThemeText) -> Color {
    let neutral = badge.scoreText?.color() ?? title.color()
    guard let likes = votesKit.likes else { return neutral }
    let color = badge.voteColor(likes, neutral: neutral)
    return color.mix(with: .primary, by: colorScheme == .dark ? 0.32 : 0.1)
  }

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
      } else if let capsule {
        let onPostPage = capsule == .postPage
        let badge = onPostPage ? theme.posts.badge : theme.postLinks.theme.badge
        let title = onPostPage ? theme.posts.titleText : theme.postLinks.theme.titleText
        let upvoteFill = onPostPage ? badge.voteColor(true, neutral: .upvoteText) : badge.upvoteFill
        let downvoteFill = onPostPage ? badge.voteColor(false, neutral: .downvoteText) : badge.downvoteFill
        let score = votesKit.score
        HStack(spacing: 0) {
          VoteButton(active: votesKit.likes == true, color: upvoteFill, image: "arrow.up", label: "Upvote", inCapsule: true, action: upvote)
          Text(score.text ?? "–")
            .contentFont(14, .semibold, relativeTo: .meta)
            .monospacedDigit()
            .foregroundStyle(capsuleScoreColor(badge, title: title))
            .contentTransition(.numericText())
            .frame(minWidth: VoteButton.hitSize)
            .accessibilityLabel(score.spokenText)
          VoteButton(active: votesKit.likes == false, color: downvoteFill, image: "arrow.down", label: "Downvote", inCapsule: true, action: downvote)
        }
        .fixedSize()
        .background {
          Capsule().fill(Color(uiColor: .tertiarySystemFill)).padding(.vertical, 4)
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
      VoteButton(active: likes ?? false, color: theme.posts.badge.upvoteFill, image: "arrow.up", label: "Upvote", inCapsule: true, action: upvote)

      VoteButton(active: !(likes ?? true), color: theme.posts.badge.downvoteFill, image: "arrow.down", label: "Downvote", inCapsule: true, action: downvote)
    }
    .frame(width: VotesCluster.verticalWidth, alignment: .top)
    .background {
      Capsule().fill(Color(uiColor: .tertiarySystemFill)).padding(.horizontal, 4)
    }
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
