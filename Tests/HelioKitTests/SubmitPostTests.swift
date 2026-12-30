import Foundation
import Testing
@testable import HelioKit

struct SubmitPostTests {
  private func body(_ kind: RedditAPI.SubmitKind, title: String = "A title", url: String = "", image: Data? = nil) -> RedditAPI.Submission.Body? {
    PostForm(kind: kind, title: title, text: "body", url: url).submission(to: "swift", image: image)?.body
  }

  @Test func requiresATitleAndWhatTheKindNeeds() {
    #expect(body(.text, url: "https://ignored.example") == .text("body"))
    #expect(body(.text, title: "   ") == nil)
    #expect(body(.link, url: "HTTPS://example.com") == .link("HTTPS://example.com"))
    #expect(body(.text, title: String(repeating: "a", count: 301)) == nil)
    #expect(body(.link, url: "not a url") == nil)
    #expect(body(.link, url: " https://example.com ") == .link("https://example.com"))
    #expect(body(.image) == nil)
    #expect(body(.image, image: Data([1])) == .image(Data([1])))
  }

  @Test func buildsTheUploadedMediaURLFromTheLease() throws {
    let json = #"{"args":{"action":"//reddit-uploaded-media.s3-accelerate.amazonaws.com","fields":[{"name":"key","value":"rte_images/abc/image.jpg"},{"name":"policy","value":"p"}]}}"#
    let lease = try JSONDecoder().decode(RedditAPI.MediaLease.self, from: Data(json.utf8))
    #expect(lease.uploadURL?.absoluteString == "https://reddit-uploaded-media.s3-accelerate.amazonaws.com")
    #expect(lease.mediaURL == "https://reddit-uploaded-media.s3-accelerate.amazonaws.com/rte_images/abc/image.jpg")
  }

  @Test func uploadsOnlyToRedditsMediaBucket() throws {
    #expect(try RedditAPI.isRedditUploadHost(#require(URL(string: "https://reddit-uploaded-media.s3-accelerate.amazonaws.com"))))
    #expect(try !RedditAPI.isRedditUploadHost(#require(URL(string: "https://evil.example.com"))))
    #expect(try !RedditAPI.isRedditUploadHost(#require(URL(string: "http://reddit-uploaded-media.s3-accelerate.amazonaws.com"))))
  }

  @Test func readsRejectionsFromTheSubmitResponse() throws {
    let json = #"{"json":{"errors":[["SUBREDDIT_NOTALLOWED","you aren't allowed to post there.","sr"]]}}"#
    let response = try JSONDecoder().decode(RedditAPI.SubmitResponse.self, from: Data(json.utf8))
    #expect(response.errorMessage == "you aren't allowed to post there.")
  }

  @Test func readsImagePostProcessingEvents() throws {
    #expect(RedditAPI.mediaPostOutcome(from: #"{"type":"success","payload":{"redirect":"https://www.reddit.com/r/swift/comments/abc/title/"}}"#) == .posted(URL(string: "https://www.reddit.com/r/swift/comments/abc/title/")))
    #expect(RedditAPI.mediaPostOutcome(from: #"{"type":"failed","payload":{}}"#) == .failed)
    #expect(RedditAPI.mediaPostOutcome(from: #"{"type":"progress"}"#) == nil)
    #expect(try RedditAPI.isRedditMediaSocket(#require(URL(string: "wss://ws-0123.wss.redditmedia.com/rte_images/abc?m=x"))))
    #expect(try !RedditAPI.isRedditMediaSocket(#require(URL(string: "wss://example.com/socket"))))
  }

  @Test func treatsAnImageSubmitWithASocketAsProcessing() throws {
    let json = #"{"json":{"errors":[],"data":{"user_submitted_page":"https://www.reddit.com/user/x/submitted/","websocket_url":"wss://ws-1.wss.redditmedia.com/rte_images/abc"}}}"#
    let response = try JSONDecoder().decode(RedditAPI.SubmitResponse.self, from: Data(json.utf8))
    #expect(response.json?.data?.id == nil)
    #expect(response.json?.data?.websocket_url == "wss://ws-1.wss.redditmedia.com/rte_images/abc")
  }

  @Test func treatsASubmitWithoutAPostAsUnconfirmed() {
    #expect(RedditAPI.postedResult(id: nil, url: nil) == .failed)
    #expect(RedditAPI.postedResult(id: "", url: nil) == .failed)
    #expect(RedditAPI.postedResult(id: "abc", url: nil) == .posted(id: "abc", url: nil))
  }

  @Test func offersNewPostOnlyInRealSubreddits() {
    #expect(SubredditPosts.acceptsPosts(Subreddit(name: "swift")))
    #expect(!SubredditPosts.acceptsPosts(Subreddit(.all)))
    #expect(!SubredditPosts.acceptsPosts(Subreddit(name: "/r/all/")))
    #expect(!SubredditPosts.acceptsPosts(Subreddit(name: "/r/Popular/")))
    #expect(!SubredditPosts.acceptsPosts(Subreddit(.home)))
  }
}
