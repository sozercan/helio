import Testing
@testable import HelioKit

extension FeedItemsManagerTests {
  @Test func aNewSourceDropsTheOldOnesRequestItemsAndCursor() async {
    let (gate, open) = AsyncStream.makeStream(of: Void.self)
    var requested: [String] = []
    let manager = FeedItemsManager(sorting: nil, currentCredential: { Self.testCredential }, fetchFn: { after, _, _, _, _ in
      requested.append("comments \(after ?? "first")")
      for await _ in gate {}
      return .page([self.post("a", read: false)], "a2")
    })
    let old = Task { await manager.reload() }
    while requested.isEmpty {
      await Task.yield()
    }

    manager.changeSource(to: { after, _, _, _, _ in
      requested.append("posts \(after ?? "first")")
      return after == nil ? .page([self.post("b", read: false)], "b2") : .page([self.post("c", read: false)], nil)
    }, moderationApplies: { true }, hidesUnhidden: { false })
    #expect(manager.entities.isEmpty)
    #expect(!manager.canLoadMore)
    await manager.reload(clearItems: true)
    open.finish()
    await old.value
    #expect(ids(manager.entities) == ["b"])

    await manager.loadMore()
    #expect(ids(manager.entities) == ["b", "c"])
    #expect(requested == ["comments first", "posts first", "posts b2"])
  }

  @Test func refreshingWhileAnotherRefreshLoadsStartsAgain() async {
    let (gate, open) = AsyncStream.makeStream(of: Void.self)
    var requests = 0
    let manager = FeedItemsManager(sorting: nil, currentCredential: { Self.testCredential }, fetchFn: { _, _, _, _, _ in
      requests += 1
      if requests == 1 {
        for await _ in gate {}
      }
      return .page([self.post("\(requests)", read: false)], nil)
    })
    let refresher = FeedRefresher()
    refresher.manager = manager
    refresher.refresh()
    while requests < 1 {
      await Task.yield()
    }
    refresher.refresh()
    while manager.entities.isEmpty {
      await Task.yield()
    }
    open.finish()
    #expect(requests == 2)
    #expect(ids(manager.entities) == ["2"])
  }
}
