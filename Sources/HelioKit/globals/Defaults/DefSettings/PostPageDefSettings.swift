import Defaults

struct PostPageDefSettings: Equatable, Hashable, Codable, Defaults.Serializable {
  var blurNSFW: Bool = false
  var preferredSearchSort: SubListingSortOption = .best
  var perPostSort: Bool = false
  var postSorts: [String: CommentSortOption] = .init()
  var showUpVoteRatio: Bool = true
  var floatingActions: Bool = true

  enum CodingKeys: String, CodingKey {
    case blurNSFW, preferredSearchSort, perPostSort, postSorts, showUpVoteRatio, floatingActions
  }

  init() {}

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let d = PostPageDefSettings()
    blurNSFW = try container.decodeIfPresent(Bool.self, forKey: .blurNSFW) ?? d.blurNSFW
    preferredSearchSort = try container.decodeIfPresent(SubListingSortOption.self, forKey: .preferredSearchSort) ?? d.preferredSearchSort
    perPostSort = try container.decodeIfPresent(Bool.self, forKey: .perPostSort) ?? d.perPostSort
    postSorts = try container.decodeIfPresent([String: CommentSortOption].self, forKey: .postSorts) ?? d.postSorts
    showUpVoteRatio = try container.decodeIfPresent(Bool.self, forKey: .showUpVoteRatio) ?? d.showUpVoteRatio
    floatingActions = try container.decodeIfPresent(Bool.self, forKey: .floatingActions) ?? d.floatingActions
  }
}
