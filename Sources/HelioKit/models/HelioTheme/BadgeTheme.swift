import Foundation
import SwiftUI

struct BadgeTheme: Codable, Hashable {
  var avatar: AvatarTheme
  @Boxed var authorText: ThemeText
  @Boxed var subColor: ColorSchemes<ThemeColor>
  @Boxed var flairText: ThemeText
  @Boxed var flairBackground: ColorSchemes<ThemeColor>
  @Boxed var statsText: ThemeText
  var spacing: CGFloat
  var forceSubsAsTags: Bool
  @Boxed var upvoteText: ColorSchemes<ThemeColor>? = nil
  @Boxed var downvoteText: ColorSchemes<ThemeColor>? = nil
  @Boxed var newCommentsText: ColorSchemes<ThemeColor>? = nil
  @Boxed var scoreText: ColorSchemes<ThemeColor>? = nil

  var neutralScoreColor: Color {
    scoreText?.color() ?? .gray
  }

  var upvoteFill: Color {
    upvoteText?.color() ?? .upvote
  }

  var downvoteFill: Color {
    downvoteText?.color() ?? .downvote
  }

  func voteColor(_ likes: Bool?, neutral: Color) -> Color {
    switch likes {
    case true: upvoteText?.color() ?? .upvoteText
    case false: downvoteText?.color() ?? .downvoteText
    default: neutral
    }
  }
}

extension Color {
  func readableSymbolColor(in colorScheme: ColorScheme) -> Color {
    var environment = EnvironmentValues()
    environment.colorScheme = colorScheme
    let fill = resolve(in: environment)
    let luminance = 0.2126 * Double(fill.linearRed) + 0.7152 * Double(fill.linearGreen) + 0.0722 * Double(fill.linearBlue)
    return luminance > 0.3 ? .black : .white
  }
}

extension BadgeTheme {
  init(from decoder: Decoder) throws {
    let t = badgeTheme
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.avatar = try container.decodeIfPresent(AvatarTheme.self, forKey: .avatar) ?? t.avatar
    self.authorText = try container.decodeIfPresent(ThemeText.self, forKey: .authorText) ?? t.authorText
    self.subColor = try container.decodeIfPresent(ColorSchemes<ThemeColor>.self, forKey: .subColor) ?? t.subColor
    self.flairText = try container.decodeIfPresent(ThemeText.self, forKey: .flairText) ?? t.flairText
    self.flairBackground = try container.decodeIfPresent(ColorSchemes<ThemeColor>.self, forKey: .flairBackground) ?? t.flairBackground
    self.statsText = try container.decodeIfPresent(ThemeText.self, forKey: .statsText) ?? t.statsText
    self.spacing = try container.decodeIfPresent(CGFloat.self, forKey: .spacing) ?? t.spacing
    self.forceSubsAsTags = try container.decodeIfPresent(Bool.self, forKey: .forceSubsAsTags) ?? t.forceSubsAsTags
    self.upvoteText = try container.decodeIfPresent(ColorSchemes<ThemeColor>.self, forKey: .upvoteText)
    self.downvoteText = try container.decodeIfPresent(ColorSchemes<ThemeColor>.self, forKey: .downvoteText)
    self.newCommentsText = try container.decodeIfPresent(ColorSchemes<ThemeColor>.self, forKey: .newCommentsText)
    self.scoreText = try container.decodeIfPresent(ColorSchemes<ThemeColor>.self, forKey: .scoreText)
  }
}
