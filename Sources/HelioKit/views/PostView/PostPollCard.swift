import Foundation
import SwiftUI

struct PollData: Codable, Hashable, Sendable {
  let options: [PollOption]?
  let total_vote_count: Int?
  let voting_end_timestamp: Double?
  let user_selection: String?
  let is_prediction: Bool?

  var normalizedOptions: [PollOption] {
    options ?? []
  }

  var totalVotes: Int {
    if let total_vote_count, total_vote_count >= 0 {
      return total_vote_count
    }
    return normalizedOptions.reduce(0) { $0 + max(0, $1.vote_count ?? 0) }
  }

  var endDate: Date? {
    guard let raw = voting_end_timestamp, raw > 0 else { return nil }
    let seconds = raw > 10_000_000_000 ? raw / 1000.0 : raw
    return Date(timeIntervalSince1970: seconds)
  }

  func isClosed(now: Date = Date()) -> Bool {
    guard let endDate else { return false }
    return endDate <= now
  }

  func showsVoteBreakdown(now: Date = Date()) -> Bool {
    if isClosed(now: now) || user_selection != nil {
      return true
    }
    return normalizedOptions.contains { $0.vote_count != nil }
  }

  func fraction(for option: PollOption) -> Double {
    guard let votes = option.vote_count, votes > 0, totalVotes > 0 else {
      return 0
    }
    return min(1, max(0, Double(votes) / Double(totalVotes)))
  }

  func percentage(for option: PollOption) -> Int {
    Int((fraction(for: option) * 100).rounded())
  }
}

struct PollOption: Codable, Hashable, Identifiable, Sendable {
  let id: String
  let text: String
  let vote_count: Int?
}

struct PostPollCard: View {
  let poll: PollData
  let permalink: String
  @Environment(\.nav) private var nav
  @Environment(\.navColumn) private var navColumn
  @Environment(\.openURL) private var openURL

  private var pollURL: URL? {
    if permalink.hasPrefix("http") {
      return URL(string: permalink)
    }
    let normalized = permalink.hasPrefix("/") ? permalink : "/\(permalink)"
    return URL(string: "https://www.reddit.com\(normalized)")
  }

  private func statusText(at now: Date) -> String {
    let votesLabel = poll.totalVotes == 1 ? "1 vote" : "\(poll.totalVotes.formatted()) votes"
    if poll.isClosed(now: now) {
      return "\(votesLabel) · Poll closed"
    }
    if let endDate = poll.endDate {
      let formatter = RelativeDateTimeFormatter()
      formatter.unitsStyle = .abbreviated
      let remaining = formatter.localizedString(for: endDate, relativeTo: now)
      return "\(votesLabel) · Closes \(remaining)"
    }
    return votesLabel
  }

  var body: some View {
    TimelineView(.periodic(from: .now, by: 30)) { context in
      let now = context.date
      let showBreakdown = poll.showsVoteBreakdown(now: now)
      VStack(alignment: .leading, spacing: 10) {
        HStack(spacing: 6) {
          Image(systemName: "chart.bar.xaxis")
            .foregroundStyle(.secondary)
          Text(poll.is_prediction == true ? "Prediction" : "Poll")
            .font(.subheadline.weight(.semibold))
          Spacer()
          Text(statusText(at: now))
            .font(.caption)
            .foregroundStyle(.secondary)
        }

        VStack(alignment: .leading, spacing: 8) {
          ForEach(poll.normalizedOptions) { option in
            let selected = poll.user_selection == option.id
            let frac = poll.fraction(for: option)
            VStack(alignment: .leading, spacing: 4) {
              HStack(alignment: .firstTextBaseline, spacing: 8) {
                if selected {
                  Image(systemName: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
                }
                Text(option.text)
                  .font(.subheadline)
                  .frame(maxWidth: .infinity, alignment: .leading)
                if showBreakdown, let count = option.vote_count {
                  Text("\(poll.percentage(for: option))% (\(count.formatted()))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
              }
              if showBreakdown, option.vote_count != nil {
                GeometryReader { geo in
                  ZStack(alignment: .leading) {
                    Capsule()
                      .fill(Color.secondary.opacity(0.16))
                    Capsule()
                      .fill(selected ? Color.accentColor : Color.accentColor.opacity(0.55))
                      .frame(width: max(0, geo.size.width * frac))
                  }
                }
                .frame(height: 6)
              }
            }
          }
        }

        if !poll.isClosed(now: now), let url = pollURL {
          Button {
            if nav.opensWebPageInApp(from: navColumn) {
              nav.to(.web(url), from: navColumn)
            } else {
              openURL(url)
            }
          } label: {
            Label("Vote on Reddit", systemImage: "safari")
              .font(.footnote.weight(.medium))
          }
          .buttonStyle(.bordered)
          .controlSize(.small)
        }
      }
      .padding(12)
      .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
  }
}
