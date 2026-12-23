import Foundation

enum Sensitivity: CaseIterable {
  case nsfw, spoiler

  var label: String {
    switch self {
    case .nsfw: String(localized: "NSFW")
    case .spoiler: String(localized: "Spoiler")
    }
  }

  static func veil(over marks: [Sensitivity], blurNSFW: Bool, blurSpoilers: Bool) -> Sensitivity? {
    marks.first { $0 == .nsfw ? blurNSFW : blurSpoilers }
  }
}

extension PostData {
  var crosspostOriginal: PostData? {
    crosspost_parent_list?.first
  }

  var sensitivity: [Sensitivity] {
    let original = crosspostOriginal
    return Sensitivity.allCases.filter { isMarked($0) || original?.isMarked($0) == true }
  }

  private func isMarked(_ kind: Sensitivity) -> Bool {
    switch kind {
    case .nsfw: over_18 ?? false
    case .spoiler: spoiler ?? false
    }
  }
}
