import Testing
@testable import HelioKit

@MainActor
struct LiveTextAnalysesTests {
  @Test(.timeLimit(.minutes(1))) func unansweredAnalysesHoldBackTheNextOnes() async throws {
    let analyses = LiveTextAnalyses()
    var started: [Int] = []
    var answers: [CheckedContinuation<Void, Never>] = []
    let pages = (0 ..< LiveTextAnalyses.limit + 2).map { page in
      Task {
        try await analyses.run {
          started.append(page)
          await withCheckedContinuation { answers.append($0) }
        }
      }
    }
    while started.count < LiveTextAnalyses.limit {
      try await Task.sleep(for: .milliseconds(5))
    }
    try await Task.sleep(for: .milliseconds(250))
    try #require(started == Array(0 ..< LiveTextAnalyses.limit))

    let gone = LiveTextAnalyses.limit, shown = LiveTextAnalyses.limit + 1
    pages[gone].cancel()
    await #expect(throws: CancellationError.self) { try await pages[gone].value }

    answers.removeFirst().resume()
    try await pages[0].value
    while !started.contains(shown) {
      try await Task.sleep(for: .milliseconds(5))
    }
    #expect(!started.contains(gone))
    answers.forEach { $0.resume() }
    try await pages[shown].value
  }

  @Test func aFailedAnalysisLetsTheNextOneStart() async throws {
    let analyses = LiveTextAnalyses()
    for _ in 0 ... LiveTextAnalyses.limit {
      await #expect(throws: Failure.self) { try await analyses.run { throw Failure() } }
    }
    #expect(try await analyses.run { "text" } == "text")
  }

  private struct Failure: Error {}
}
