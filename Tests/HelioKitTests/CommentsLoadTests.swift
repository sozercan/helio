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

  @Test func commentsShowAsSoonAsTheyLoad() {
    let session = PostSession(account: nil, sort: .confidence)
    _ = session.commentsLoad.begin()
    #expect(session.hideElements)

    session.finishLoading(showsAtOnce: true)
    #expect(session.commentsLoad.loaded)
    #expect(!session.hideElements)
  }

  @Test func aPageThatJumpsToACommentWaitsForItsTimer() {
    let session = PostSession(account: nil, sort: .confidence)
    _ = session.commentsLoad.begin()
    session.finishLoading(showsAtOnce: false)
    #expect(session.commentsLoad.loaded)
    #expect(session.hideElements)
  }

  @Test func aFailedLoadShowsItsErrorAndKeepsShowingWhileItRetries() {
    let session = PostSession(account: nil, sort: .confidence)
    _ = session.commentsLoad.begin()
    session.finishLoading(.refused, showsAtOnce: true)
    #expect(session.commentsLoad.failure == .refused)
    #expect(!session.hideElements)

    _ = session.commentsLoad.begin()
    #expect(!session.commentsLoad.loaded)
    #expect(!session.hideElements)
  }
}
