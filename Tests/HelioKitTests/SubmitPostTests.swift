import Foundation
import Testing
@testable import HelioKit

struct SubmitPostTests {
  private func submission(_ kind: RedditAPI.SubmitKind, title: String = "A title", url: String = "") -> RedditAPI.Submission {
    RedditAPI.Submission(subreddit: "swift", kind: kind, title: title, text: "body", url: url)
  }

  @Test func requiresATitleAndWhatTheKindNeeds() {
    #expect(SubmitPostSheet.canPost(submission(.text), hasImage: false))
    #expect(!SubmitPostSheet.canPost(submission(.text, title: "   "), hasImage: false))
    #expect(!SubmitPostSheet.canPost(submission(.text, title: String(repeating: "a", count: 301)), hasImage: false))
    #expect(!SubmitPostSheet.canPost(submission(.link, url: "not a url"), hasImage: false))
    #expect(SubmitPostSheet.canPost(submission(.link, url: "https://example.com"), hasImage: false))
    #expect(!SubmitPostSheet.canPost(submission(.image), hasImage: false))
    #expect(SubmitPostSheet.canPost(submission(.image), hasImage: true))
  }

  @Test func sendsOnlyTheFieldsForTheChosenKind() {
    let text = RedditAPI.SubmitPayload(submission(.text, url: "https://ignored.example"))
    #expect(text.kind == "self")
    #expect(text.text == "body")
    #expect(text.url == nil)
    let link = RedditAPI.SubmitPayload(submission(.link, url: " https://example.com "))
    #expect(link.kind == "link")
    #expect(link.text == nil)
    #expect(link.url == "https://example.com")
    let image = RedditAPI.SubmitPayload(submission(.image), mediaURL: "https://reddit-uploaded-media.s3-accelerate.amazonaws.com/key")
    #expect(image.kind == "image")
    #expect(image.url == "https://reddit-uploaded-media.s3-accelerate.amazonaws.com/key")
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
}
