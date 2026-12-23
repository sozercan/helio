import SwiftUI
import Testing
@testable import HelioKit

@MainActor
struct PostLoadingTests {
  private func height(_ view: some View) -> CGFloat {
    UIHostingController(rootView: VStack(spacing: 0) { view }).sizeThatFits(in: CGSize(width: 400, height: CGFloat.greatestFiniteMagnitude)).height
  }

  private func page(_ data: PostData?) throws -> some View {
    let post = Post(id: "abc")
    post.data = data
    post.setupHelioData(contentWidth: 400, theme: defaultTheme, fetchAvatar: false)
    let helioData = try #require(post.helioData)
    return PostContent(post: post, helioData: helioData, recordReadHistory: false)
  }

  @Test func aPostThatHasNotLoadedShowsOnlyASpinner() throws {
    #expect(try height(page(nil)) < 20)
    #expect(try height(page(postSampleData)) > 200)
  }

  @Test func rowsFollowTheirOwnPostEvenWhenTheIDIsTheSame() throws {
    func row(_ post: Post) throws -> PostLink {
      try PostLink(post: post, sub: sub, helioData: #require(post.helioData), theme: defaultTheme.postLinks, compactPerSubreddit: nil, contentWidth: 400)
    }
    let sub = Subreddit(id: "example")
    let post = Post(data: postSampleData, fetchAvatar: false)
    let refreshed = Post(data: postSampleData, fetchAvatar: false)
    #expect(try row(post) == row(post))
    #expect(try row(post) != row(refreshed))
  }
}
