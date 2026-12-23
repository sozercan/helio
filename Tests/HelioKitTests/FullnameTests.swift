import Testing
@testable import HelioKit

struct FullnameTests {
  @Test func everyWayOfBuildingACommentNamesTheSameThing() {
    let data = CommentData(id: "abc1234")
    #expect(Comment(id: "abc1234", typePrefix: Comment.prefix).fullname == "t1_abc1234")
    #expect(Comment(data: data).fullname == "t1_abc1234")
    #expect(Comment(data: data, kind: "t1").fullname == "t1_abc1234")
  }

  @Test func aPostReachedThroughALinkKeepsItsUnderscore() {
    #expect(Post(id: "abc123", typePrefix: Post.prefix).fullname == "t3_abc123")
    #expect(Post(id: "abc123", typePrefix: "t3_").fullname == "t3_abc123")
  }

  @Test func anIdThatIsAlreadyAFullnameIsKept() {
    #expect(Subreddit(id: "t5_2qh1i").fullname == "t5_2qh1i")
  }
}
