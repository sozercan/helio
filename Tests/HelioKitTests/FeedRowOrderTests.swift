import SwiftUI
import Testing
@testable import HelioKit

@MainActor
struct FeedRowOrderTests {
  private func row(_ fields: [String: Any]) throws -> (post: Post, view: PostLinkNormal) {
    var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(postSampleData)) as? [String: Any])
    json.merge(fields) { $1 }
    let data = try JSONDecoder().decode(PostData.self, from: JSONSerialization.data(withJSONObject: json))
    let post = Post(data: data, fetchAvatar: false)
    var theme = defaultTheme.postLinks
    let magenta = ThemeColor(hex: "ff00ff")
    theme.theme.bodyText.color = .init(light: magenta, dark: magenta)
    return try (post, PostLinkNormal(post: post, helioData: #require(post.helioData), theme: theme, contentWidth: 400, defSettings: PostLinkDefSettings()))
  }

  private func textTop(_ view: some View) throws -> Int {
    let image = try #require(ImageRenderer(content: view.frame(width: 400)).cgImage)
    let bytesPerRow = image.width * 4
    let context = try #require(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
    let firstMagenta = stride(from: 0, to: bytesPerRow * image.height, by: 4).first { pixels[$0] > 200 && pixels[$0 + 1] < 60 && pixels[$0 + 2] > 200 && pixels[$0 + 3] > 200 }
    return try withExtendedLifetime(context) { try #require(firstMagenta) / bytesPerRow }
  }

  @Test func feedTextFollowsTheMediaLikeThePostPage() throws {
    let plain = try row(["url": "https://www.reddit.com/r/Apple/comments/abc/", "is_self": true])
    #expect(plain.post.helioData?.extractedMedia == nil)
    #expect(try textTop(plain.view) < 150)

    let photo = try row(["url": "https://i.redd.it/abc.jpg", "is_self": false, "preview": ["images": [["source": ["url": "https://preview.redd.it/abc.jpg?s=sig", "width": 1000, "height": 500]]]]])
    let mediaHeight = try #require(photo.post.helioData?.postDimensions.mediaSize?.height)
    #expect(mediaHeight > 150)
    #expect(try textTop(photo.view) > Int(mediaHeight))
  }
}
