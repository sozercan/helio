import Foundation
import Testing
@testable import HelioKit

struct FullnameTests {
  @Test func everyWayOfBuildingACommentNamesTheSameThing() {
    let data = CommentData(id: "abc1234")
    #expect(Comment(identity: ThingID(.comment, "abc1234")).fullname == "t1_abc1234")
    #expect(Comment(data: data).fullname == "t1_abc1234")
    #expect(Comment(data: data, kind: .more).fullname == "t1_abc1234")
    #expect(ThingID(fullname: "t1_abc1234") == Comment(data: data).identity)
  }

  @Test func rowIDsKeepTheirSavedShape() {
    #expect(ThingID(.comment, "abc").rowID == "abct1")
    #expect(ThingID(.more, "abc").rowID == "abcmore")
    #expect(ThingID(.post, "abc").rowID == "abc")
    #expect(Username("Some_One").rowID == "some_one")
  }

  @Test func onlyFullnamesParse() {
    #expect(ThingID(fullname: "t3_abc")?.kind == .post)
    #expect(ThingID(fullname: "t3_abc")?.bareID == "abc")
    #expect(ThingID(fullname: "abc") == nil)
    #expect(ThingID(fullname: "t3_") == nil)
    #expect(ThingID(fullname: "more_abc") == nil)
    #expect(ThingID(fullname: "t5_t3_abc")?.bareID == "t3_abc")
  }

  @Test func detailsNeverChangeWhatAnEntityIs() throws {
    let json = #"{"name": "t5_2qh1f", "id": "2qh1f", "display_name": "Apple", "url": "/r/Apple/", "public_description": ""}"#
    let details = try JSONDecoder().decode(SubredditData.self, from: Data(json.utf8))
    let byName = Subreddit(name: "apple")
    let row = byName.id
    byName.data = details
    #expect(byName.id == row)
    #expect(byName.id == Subreddit(data: details).id)
    #expect(byName == Subreddit(data: details))
  }
}
