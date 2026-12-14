import Testing
@testable import HelioKit

@MainActor
struct CommentMenuTests {
  @Test func selectTextAppearsOnceInTheCommentMenu() {
    let ids = CommentLinkActions.swipeActions.map(\.id)
    #expect(!ids.contains(CommentSwipe.selectText.id))
    #expect(ids.count == CommentSwipe.allCases.count - 1)
  }
}
