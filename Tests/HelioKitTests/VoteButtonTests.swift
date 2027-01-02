import SwiftUI
import Testing
@testable import HelioKit

@MainActor
#if targetEnvironment(macCatalyst)
  @Suite(.enabled(if: Bundle.main.bundleURL.pathExtension == "app", "Catalyst needs an application host to create a UIWindow"))
#endif
struct VoteButtonTests {
  private static func glassLayers(in layer: CALayer) -> Int {
    let own = NSStringFromClass(type(of: layer)) == "CABackdropLayer" ? 1 : 0
    return own + (layer.sublayers ?? []).map(glassLayers).reduce(0, +)
  }

  private static func glassLayers(active: Bool, onGlass: Bool) async throws -> Int {
    let button = VoteButton(active: active, color: .upvote, image: "arrow.up", label: "Upvote") {}
    let host = UIHostingController(rootView: button.environment(\.glassVoteButtons, onGlass))
    #if targetEnvironment(macCatalyst)
      let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
      let window = UIWindow(windowScene: scene)
    #else
      let window = UIWindow()
    #endif
    window.frame = CGRect(x: 0, y: 0, width: 200, height: 200)
    window.rootViewController = host
    window.isHidden = false
    defer { window.isHidden = true }
    window.layoutIfNeeded()
    try await Task.sleep(for: .milliseconds(200))
    window.layoutIfNeeded()
    return glassLayers(in: host.view.layer)
  }

  @Test func feedVotesShowTheScoreWithoutMovingTheButtons() throws {
    func render(_ score: Score) throws -> UIImage {
      let votes = VotesKit(score: score, ratio: 0.8, likes: nil, id: "abc")
      let cluster = VotesCluster(votesKit: votes, voteAction: { _ in true }, capsule: .feed, showUpVoteRatio: false)
      return try #require(ImageRenderer(content: cluster).uiImage)
    }

    let hidden = try render(.hidden)
    let short = try render(.shown(1))
    let thousands = try render(.shown(24800))
    #expect(short.size.height >= VoteButton.hitSize)
    #expect(short.size.width > 2 * VoteButton.hitSize)
    #expect(short.size == thousands.size)
    #expect(short.size == hidden.size)
    #expect(short.pngData() != thousands.pngData())
    #expect(short.pngData() != hidden.pngData())
  }

  @Test func longNamesKeepTheFeedFooterOnOneRow() throws {
    func footerHeight(subreddit: String, author: String, flair: String?, textSize: DynamicTypeSize = .large, tagged: Bool = false) throws -> CGFloat {
      var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as? [String: Any])
      json["subreddit"] = subreddit
      json["author"] = author
      json["author_flair_text"] = flair
      json["author_flair_richtext"] = nil
      let data = try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: json))
      let post = Post(data: data, fetchAvatar: false)
      var theme = defaultTheme.postLinks
      theme.theme.badge.forceSubsAsTags = tagged
      let row = try PostLinkNormal(post: post, helioData: #require(post.helioData), theme: theme, showSub: true, contentWidth: 361, defSettings: PostLinkDefSettings())
      let footer = VStack { row.footer(data) }.environment(\.contentTypeSize, textSize)
      return UIHostingController(rootView: footer).sizeThatFits(in: CGSize(width: 361, height: CGFloat.greatestFiniteMagnitude)).height
    }

    let short = try footerHeight(subreddit: "pics", author: "sam", flair: nil)
    let long = try footerHeight(subreddit: "interestingasfuck", author: "a_very_long_username", flair: "Verified contributor")
    #expect(short == VoteButton.hitSize)
    #expect(long == short)
    #expect(try footerHeight(subreddit: "pics", author: "sam", flair: nil, tagged: true) == short)
    #expect(try footerHeight(subreddit: "interestingasfuck", author: "a_very_long_username", flair: nil, tagged: true) > short + VoteButton.hitSize / 2)
    let largeText = try footerHeight(subreddit: "interestingasfuck", author: "a_very_long_username", flair: nil, textSize: .accessibility2)
    #expect(largeText > 2 * VoteButton.hitSize)
  }

  @Test func inlinePostActionsStackOnlyWhenTheyDoNotFit() throws {
    var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as? [String: Any])
    json["ups"] = 888_888
    json["score"] = 888_888
    json["hide_score"] = false
    let data = try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: json))
    let post = Post(data: data, fetchAvatar: false)
    func barHeight(width: CGFloat, textSize: DynamicTypeSize) -> CGFloat {
      let bar = VStack { PostFloatingPill(post: post, showUpVoteRatio: false, inline: true) }.environment(\.contentTypeSize, textSize)
      return UIHostingController(rootView: bar).sizeThatFits(in: CGSize(width: width, height: CGFloat.greatestFiniteMagnitude)).height
    }

    #expect(barHeight(width: 361, textSize: .large) == VoteButton.hitSize + 8)
    #expect(barHeight(width: 280, textSize: .accessibility2) > 2 * VoteButton.hitSize)
  }

  @Test(arguments: [true, false])
  func feedButtonsRenderNoGlass(active: Bool) async throws {
    #expect(try await Self.glassLayers(active: active, onGlass: false) == 0)
  }

  @Test func activeButtonsOnGlassRenderGlass() async throws {
    #expect(try await Self.glassLayers(active: true, onGlass: true) > 0)
  }
}
