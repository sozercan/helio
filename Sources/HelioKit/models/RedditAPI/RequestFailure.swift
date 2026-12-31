import Alamofire
import Foundation

enum RequestFailure: Error, Equatable, Sendable {
  case notSignedIn
  case cancelled
  case rateLimited(until: Date?)
  case gated(GatedSubredditWarning)
  case refused
  case status(Int)
  case network(URLError.Code?)
  case unreadable

  init(_ error: AFError) {
    self = switch error {
    case .explicitlyCancelled: .cancelled
    case .responseSerializationFailed: .unreadable
    case let .sessionTaskFailed(underlying): .network((underlying as? URLError)?.code)
    default: error.responseCode.map { .status($0) } ?? .network(nil)
    }
  }

  var statusCode: Int? {
    switch self {
    case let .status(code): code
    case .gated, .refused: 403
    case .rateLimited: 429
    case .notSignedIn, .cancelled, .network, .unreadable: nil
    }
  }

  var isTransient: Bool {
    switch self {
    case let .status(code): (500 ... 599).contains(code)
    case let .network(code): [.timedOut, .networkConnectionLost, .notConnectedToInternet, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed].contains(code)
    case .notSignedIn, .cancelled, .rateLimited, .gated, .refused, .unreadable: false
    }
  }

  var isLostConnection: Bool {
    if case let .network(code) = self {
      isTransient || code == .dataNotAllowed || code == .internationalRoamingOff
    } else {
      false
    }
  }

  var retryCanWork: Bool {
    self != .status(403) && self != .status(404)
  }

  var explanation: String? {
    switch self {
    case .notSignedIn: String(localized: "Couldn't sign in to Reddit. Try again, or sign in again in Settings.")
    case let .rateLimited(until?): RedditRateLimit.retryText(until: until)
    case let .gated(warning): warning.message
    case .status(403), .status(404): String(localized: "Reddit says this isn't available.")
    case .cancelled, .rateLimited, .refused, .status, .network, .unreadable: nil
    }
  }

  var logKind: String {
    switch self {
    case .notSignedIn: "sign-in"
    case .cancelled: "cancelled"
    case .rateLimited: "rate limit"
    case .gated: "gated"
    case .refused: "refused"
    case let .status(code): "status \(code)"
    case let .network(code): "network \(code?.rawValue ?? 0)"
    case .unreadable: "unreadable"
    }
  }
}

struct Page<Item> {
  var items: [Item]
  var after: String?
  var leftOut = 0
  var skipped = 0
}

extension Page {
  func compactMap<New>(_ transform: (Item) -> New?) -> Page<New> {
    let kept = items.compactMap(transform)
    return Page<New>(items: kept, after: after, leftOut: leftOut + items.count - kept.count, skipped: skipped)
  }

  func mapItems<New>(_ transform: ([Item]) -> [New]) -> Page<New> {
    Page<New>(items: transform(items), after: after, leftOut: leftOut, skipped: skipped)
  }
}

extension Page where Item: Codable & Hashable {
  init?(_ listing: Listing<Item>) {
    guard let data = listing.data, let children = data.children else { return nil }
    items = children.compactMap(\.data)
    after = data.after
    skipped = data.skippedChildren + children.count - items.count
  }
}

typealias PageResult<Item> = Result<Page<Item>, RequestFailure>
