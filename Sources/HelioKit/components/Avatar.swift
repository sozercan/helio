import Nuke
import SwiftUI

struct AvatarView: View, Equatable {
  static func == (lhs: AvatarView, rhs: AvatarView) -> Bool {
    lhs.saved == rhs.saved && lhs.avatarImgRequest?.url == rhs.avatarImgRequest?.url && lhs.theme == rhs.theme && lhs.avatarSize == rhs.avatarSize && lhs.author == rhs.author
  }

  var saved: Bool
  var avatarImgRequest: ImageRequest?
  var author: Author
  var theme: AvatarTheme?
  var avatarSize: CGFloat?

  init(saved: Bool, avatarImgRequest: ImageRequest? = nil, author: Author, theme: AvatarTheme? = nil, avatarSize: CGFloat? = nil) {
    self.saved = saved
    self.avatarImgRequest = avatarImgRequest
    self.author = author
    self.theme = theme
    self.avatarSize = avatarSize
  }

  init(saved: Bool, url: String, author: Author, theme: AvatarTheme? = nil, avatarSize: CGFloat? = nil) {
    self.saved = saved
    self.avatarImgRequest = .init(stringLiteral: url)
    self.author = author
    self.theme = theme
    self.avatarSize = avatarSize
  }

  var body: some View {
    let avatarSize = avatarSize ?? theme?.size ?? 0
    let cornerRadius = (theme?.cornerRadius ?? (avatarSize / 2))
    Group {
      if author == .deleted {
        Image(systemName: "trash")
          .foregroundColor(.red)
      } else {
        if let avatarImgRequest {
          ThumbReqImage(imgRequest: avatarImgRequest)
        } else {
          Text(author.label.prefix(1).uppercased())
            .fontSize(avatarSize / 2)
        }
      }
    }
    .frame(width: avatarSize, height: avatarSize)
    .background(RR(cornerRadius, .primary.opacity(0.15)).frame(avatarSize))
    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    .background(SavedFlag(cornerRadius: cornerRadius, saved: saved))
  }
}

struct SavedFlag: View, Equatable {
  private let flagY: CGFloat = 16
  static func == (lhs: SavedFlag, rhs: SavedFlag) -> Bool {
    lhs.saved == rhs.saved && lhs.cornerRadius == rhs.cornerRadius
  }

  var cornerRadius: Double
  var saved: Bool
  var body: some View {
    ZStack {
      Image(systemName: "bookmark.fill")
        .foregroundColor(.green)
        .animation(.easeOut(duration: 0.15).delay(saved ? 0 : 0.5)) { $0.opacity(saved ? 1 : 0) }
        .animation(.interpolatingSpring(stiffness: 150, damping: 12).delay(0.4)) { $0.offset(y: saved ? flagY : 0) }
    }
  }
}
