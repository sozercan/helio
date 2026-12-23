import Testing
@testable import HelioKit

@MainActor
struct CommentsLoadTests {
  @Test func theNewestRequestWins() {
    let load = CommentsLoad()
    #expect(!load.started && !load.loaded)
    let first = load.begin()
    let refresh = load.begin()
    #expect(load.started)
    #expect(!load.isCurrent(first))
    #expect(load.isCurrent(refresh))
    #expect(!load.loaded)
    load.finish()
    #expect(load.loaded)
  }

  @Test func failedLoadReportsFailureAndResetsSpinnerOnRetry() {
    let load = CommentsLoad()
    _ = load.begin()
    load.finish(.refused)
    #expect(load.loaded)
    #expect(load.failure == .refused)

    _ = load.begin()
    #expect(!load.loaded)
    #expect(load.failure == nil)

    load.finish()
    #expect(load.loaded)
    #expect(load.failure == nil)
  }
}
