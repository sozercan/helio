import Defaults
import Foundation

enum CommentSkipperMode: String, CaseIterable, Equatable, Hashable, Codable, Defaults.Serializable, Identifiable {
  case threads
  case newComments
  case originalPoster

  var id: String {
    rawValue
  }

  var label: String {
    switch self {
    case .threads:
      String(localized: "Threads")
    case .newComments:
      String(localized: "New Comments")
    case .originalPoster:
      String(localized: "Original Poster")
    }
  }
}

struct CommentsSectionDefSettings: Equatable, Hashable, Codable, Defaults.Serializable {
  var collapseAutoModerator: Bool = false
  var preferredSort: CommentSortOption = .confidence
  var usesSuggestedSort: Bool = true
  var commentSkipper: Bool = true
  var commentSkipperMode: CommentSkipperMode = .threads

  var jumpButton: CommentSkipperMode? {
    get { commentSkipper ? commentSkipperMode : nil }
    set {
      commentSkipper = newValue != nil
      if let newValue {
        commentSkipperMode = newValue
      }
    }
  }

  enum CodingKeys: String, CodingKey {
    case collapseAutoModerator
    case preferredSort
    case usesSuggestedSort
    case commentSkipper
    case commentSkipperMode
  }

  init(
    collapseAutoModerator: Bool = false,
    preferredSort: CommentSortOption = .confidence,
    usesSuggestedSort: Bool = true,
    commentSkipper: Bool = true,
    commentSkipperMode: CommentSkipperMode = .threads,
  ) {
    self.collapseAutoModerator = collapseAutoModerator
    self.preferredSort = preferredSort
    self.usesSuggestedSort = usesSuggestedSort
    self.commentSkipper = commentSkipper
    self.commentSkipperMode = commentSkipperMode
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    collapseAutoModerator = try container.decodeIfPresent(Bool.self, forKey: .collapseAutoModerator) ?? false
    preferredSort = try container.decodeIfPresent(CommentSortOption.self, forKey: .preferredSort) ?? .confidence
    usesSuggestedSort = try container.decodeIfPresent(Bool.self, forKey: .usesSuggestedSort) ?? true
    commentSkipper = try container.decodeIfPresent(Bool.self, forKey: .commentSkipper) ?? true
    commentSkipperMode = try container.decodeIfPresent(CommentSkipperMode.self, forKey: .commentSkipperMode) ?? .threads
  }
}
