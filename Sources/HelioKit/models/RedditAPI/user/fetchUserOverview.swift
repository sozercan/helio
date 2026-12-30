import Defaults
import Foundation
import os

private let userOverviewLogger = Logger(subsystem: "com.sertacozercan.helio", category: "UserOverview")

enum UserListingSection: String, CaseIterable, Hashable, Identifiable {
  case overview
  case submitted
  case comments
  case upvoted
  case downvoted
  case saved
  case hidden
  case friends

  var id: String {
    rawValue
  }

  static let publicSections: [Self] = [.overview, .submitted, .comments]
  static let ownSections: [Self] = Self.allCases

  var label: String {
    switch self {
    case .overview: "Overview"
    case .submitted: "Posts"
    case .comments: "Comments"
    case .upvoted: "Upvoted"
    case .downvoted: "Downvoted"
    case .saved: "Saved"
    case .hidden: "Hidden"
    case .friends: "Friends"
    }
  }

  var heading: String {
    switch self {
    case .overview: "Latest activity"
    case .submitted: "Latest posts"
    case .comments: "Latest comments"
    case .upvoted: "Upvoted"
    case .downvoted: "Downvoted"
    case .saved: "Saved"
    case .hidden: "Hidden"
    case .friends: "Friends' posts"
    }
  }

  var systemImage: String {
    switch self {
    case .overview: "clock"
    case .submitted: "doc.text"
    case .comments: "bubble.left"
    case .upvoted: "arrow.up"
    case .downvoted: "arrow.down"
    case .saved: "bookmark"
    case .hidden: "eye.slash"
    case .friends: "person.2"
    }
  }

  func nothingSentText(for userName: String) -> String? {
    switch self {
    case .overview: String(localized: "Nothing to show. u/\(userName) may be hiding their posts and comments.")
    case .submitted: String(localized: "No posts to show. u/\(userName) may be hiding them.")
    case .comments: String(localized: "No comments to show. u/\(userName) may be hiding them.")
    case .upvoted, .downvoted, .saved, .hidden, .friends: nil
    }
  }

  var endpointSegment: String {
    rawValue
  }

  var isPrivate: Bool {
    switch self {
    case .overview, .submitted, .comments: false
    case .upvoted, .downvoted, .saved, .hidden, .friends: true
    }
  }

  func endpointPath(for userName: String) -> String? {
    if self == .friends {
      return "/r/friends.json"
    }
    guard let encodedName = userName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed), !encodedName.isEmpty else {
      return nil
    }
    return "/user/\(encodedName)/\(endpointSegment).json"
  }
}

extension RedditAPI {
  func fetchUserOverview(
    _ userName: String,
    section: UserListingSection = .overview,
    _ after: String? = nil,
    limit: Int = Defaults[.SubredditFeedDefSettings].chunkLoadSize,
    account: RedditCredential,
  ) async -> PageResult<Either<PostData, CommentData>> {
    guard let path = section.endpointPath(for: userName) else { return .failure(.unreadable) }
    let result: PageResult<Either<PostData, CommentData>> = await fetchPage("\(RedditAPI.redditApiURLBase)\(path)", params: UserListingPayload(limit: limit, after: after), account: account)
    if case let .failure(error) = result {
      userOverviewLogger.error("Failed to fetch user listing \(section.rawValue, privacy: .public): \(error.logKind, privacy: .public)")
    }
    return result
  }

  private struct UserListingPayload: Encodable {
    let limit: Int
    let after: String?
    let raw_json = 1
  }
}
