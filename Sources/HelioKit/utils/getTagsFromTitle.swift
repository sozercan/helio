import Foundation
import SwiftUI
import UIKit

func getTagsFromTitle(_ data: PostData, uncoloredFlair: PostLinkTheme.TitleFlair? = nil) -> [PrependTag] {
  getTagsFromTitleRaw(data, uncoloredFlair: uncoloredFlair)
}

func getTagsFromTitleRaw(_ data: PostData, uncoloredFlair: PostLinkTheme.TitleFlair? = nil) -> [PrependTag] {
  var tags = data.sensitivity.map { kind in
    switch kind {
    case .nsfw:
      if let colors = uncoloredFlair, let background = colors.nsfwBackground {
        PrependTag(label: kind.label, bgColor: background.uiColor(), textColor: colors.text.uiColor())
      } else {
        PrependTag(label: kind.label, bgColor: UIColor(.red.opacity(0.9)), textColor: .white)
      }
    case .spoiler:
      PrependTag(neutral: kind.label, uncolored: uncoloredFlair)
    }
  }
  if let flair = Post.extractFlairData(data: data, uncolored: uncoloredFlair) {
    tags.append(flair)
  }
  return tags
}
