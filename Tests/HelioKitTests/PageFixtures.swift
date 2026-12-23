@testable import HelioKit

extension Result where Failure == RequestFailure {
  static var failed: Self {
    .failure(.network(nil))
  }

  static func page<Item>(_ items: [Item], _ after: String?) -> Self where Success == Page<Item> {
    .success(Page(items: items, after: after))
  }

  var value: Success? {
    try? get()
  }
}

extension Result {
  var failure: Failure? {
    if case let .failure(failure) = self {
      failure
    } else {
      nil
    }
  }
}
