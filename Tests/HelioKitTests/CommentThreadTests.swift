import CoreData
import Defaults
import Foundation
import Testing
@testable import HelioKit

@MainActor
struct CommentThreadTests {
  private typealias RedditComment = HelioKit.Comment

  private let root = ThingID(.comment, "root")

  private func ids(_ thread: CommentThread) -> [String] {
    CommentTree.rows(for: thread).compactMap { row in
      switch row.kind {
      case .rootTop, .rootBottom: nil
      default: row.id
      }
    }
  }

  @Test func deletingACommentWithoutRepliesRemovesItsRow() {
    let thread = CommentThread([.comment("root", replies: [.comment("mine"), .comment("other")])])
    thread.comment("mine").showDeleted()
    #expect(ids(thread) == ["roott1", "othert1"])
    thread.comment("other").showDeleted()
    thread.comment("root").showDeleted()
    #expect(ids(thread).isEmpty)
  }

  @Test func deletingACommentWithRepliesKeepsThemUnderADeletedOne() {
    let thread = CommentThread([.comment("root", body: "mine", author: "placeholder_user", replies: [.comment("reply")])])
    let mine = thread.comment("root")
    mine.showDeleted()
    #expect(ids(thread) == ["roott1", "replyt1"])
    #expect(mine.data?.badgeKit.author == .deleted)
    #expect(mine.data?.body == "[deleted]")
  }

  @Test func deletingACommentOutsideAThreadMarksIt() {
    let comment = RedditComment(data: getCommentSampleData())
    comment.showDeleted()
    #expect(comment.data?.badgeKit.author == .deleted)
  }

  @Test func repliesAppearWhereTheyWereSent() {
    let thread = CommentThread([.comment("root", replies: [.comment("a")])])
    thread.insert(RedditComment(data: CommentData(id: "mine")), under: root)
    thread.insert(RedditComment(data: CommentData(id: "top")), under: nil)
    thread.insert(RedditComment(data: CommentData(id: "top")), under: nil)
    #expect(ids(thread) == ["topt1", "roott1", "at1", "minet1"])
    thread.comment("mine").showDeleted()
    #expect(ids(thread) == ["topt1", "roott1", "at1"])
  }

  @Test func aReplyToThePostReachesItsOpenPage() {
    let post = Post(id: "p")
    let thread = CommentThread([.comment("a")])
    post.helioData?.openThreads.add(thread)
    post.showReply(CommentData(id: "mine"), account: nil)
    #expect(ids(thread) == ["minet1", "at1"])
  }

  @Test func aReplacedThreadIsReleased() {
    let session = PostSession(account: nil, sort: .confidence)
    session.thread = CommentThread([.comment("root", replies: [.comment("a")])])
    weak var old = session.thread
    weak var oldComment = session.thread.comment("a")
    session.thread = CommentThread([.comment("root")])
    #expect(old == nil)
    #expect(oldComment == nil)
  }

  private func more(_ children: [String], count: Int) -> MoreComments {
    MoreComments(id: "m", parent_id: root.fullname, depth: 1, count: count, children: children)
  }

  @Test func loadedRepliesTakeTheStubsPlace() async {
    let stub = more(["b", "b1"], count: 2)
    let thread = CommentThread([.comment("root", replies: [.comment("a"), .more(stub)])])
    let b = ThingID(.comment, "b")
    let added = await thread.replace(stub, asked: 2, with: [
      .comment("b", parent: root),
      .comment("b1", parent: b),
      .more("_", under: b, depth: 2),
      .comment("a", parent: root),
      .comment("lost", parent: ThingID(.comment, "unknown")),
    ], account: nil)
    #expect(ids(thread) == ["roott1", "at1", "bt1", "b1t1", "bt1-continue"])
    #expect(added.map(\.identity.bareID) == ["b", "b1"])
  }

  @Test func aLongStubStaysForTheRepliesItStillHides() async {
    let stub = more(["b", "c", "d"], count: 3)
    let thread = CommentThread([.comment("root", replies: [.more(stub)])])
    await thread.replace(stub, asked: 2, with: [.comment("b", parent: root), .comment("c", parent: root)], account: nil)
    #expect(ids(thread) == ["roott1", "bt1", "ct1", "mmore"])
    #expect(CommentTree.rows(for: thread).contains { $0.kind == .more(more(["d"], count: 1)) })
  }
}

@MainActor
@Suite(.serialized)
struct CollapsedCommentTests {
  private func store(_ context: NSManagedObjectContext) -> CollapsedCommentStore {
    CollapsedCommentStore(context: { context })
  }

  private func context() throws -> NSManagedObjectContext {
    try PersistenceController(managedObjectModel: helioModel("Helio 2", entity: "CollapsedComment"), storeURL: nil, inMemory: true).primaryBGContext
  }

  private func rows(_ context: NSManagedObjectContext) async throws -> Int {
    try await context.perform { try context.count(for: CollapsedComment.fetchRequest()) }
  }

  @Test func whatTheReaderChoseSurvivesARefresh() async throws {
    let context = try context(), store = store(context)
    let items: [CommentItem] = [.comment("crowd", collapsed: true), .comment("plain")]
    let opened = CommentThread(items, collapsed: store)
    opened.comments.forEach { $0.toggleCollapsed(store: store) }
    #expect(opened.comments.map(\.isCollapsed) == [false, true])
    let refreshed = CommentThread(items, collapsed: store)
    #expect(refreshed.comments.map(\.isCollapsed) == [false, true])
    refreshed.comments.forEach { $0.toggleCollapsed(store: store) }
    #expect(refreshed.comments.map(\.isCollapsed) == [true, false])
    #expect(try await rows(context) == 0)
  }

  @Test func anAutomaticCollapseIsNotSaved() async throws {
    let previous = Defaults[.CommentsSectionDefSettings]
    defer { Defaults[.CommentsSectionDefSettings] = previous }
    var notice = CommentData(id: "notice")
    notice.author = "AutoModerator"
    notice.depth = 0
    var reply = notice
    reply.depth = 1
    let context = try context(), store = store(context)
    func collapsed() -> [Bool] {
      [notice, reply].map { CommentThread([.comment($0)], collapsed: store).comments[0].isCollapsed }
    }
    Defaults[.CommentsSectionDefSettings].collapseAutoModerator = true
    #expect(collapsed() == [true, false])
    #expect(try await rows(context) == 0)
    Defaults[.CommentsSectionDefSettings].collapseAutoModerator = false
    #expect(collapsed() == [false, false])
  }

  @Test func rowsSavedByTheReleasedAppStillCollapse() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appending(path: "Helio.sqlite")
    do {
      let old = try PersistenceController(managedObjectModel: helioModel("Helio", entity: "CollapsedComment"), storeURL: url)
      let context = old.container.viewContext
      NSEntityDescription.insertNewObject(forEntityName: "CollapsedComment", into: context).setValue("abct1", forKey: "commentID")
      try context.save()
      for store in old.container.persistentStoreCoordinator.persistentStores {
        try old.container.persistentStoreCoordinator.remove(store)
      }
    }
    let current = try PersistenceController(managedObjectModel: helioModel("Helio 2", entity: "CollapsedComment"), storeURL: url)
    #expect(current.storeLoadStatus != .inMemoryFallback)
    #expect(store(current.primaryBGContext).load(["abct1", "otht1"]) == ["abct1": true])
  }
}
