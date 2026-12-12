import Testing
@testable import HelioKit

@MainActor
struct AvatarVisibilityTests {
  @Test func theThemeEditorSampleGetsItsAvatarWhenTheSavedThemeHidesAvatars() async {
    let saved = InMemoryTheme.shared.currentTheme
    defer { InMemoryTheme.shared.currentTheme = saved }
    var hidden = saved
    hidden.postLinks.theme.badge.avatar.visible = false
    hidden.posts.badge.avatar.visible = false
    InMemoryTheme.shared.currentTheme = hidden

    var draft = hidden
    draft.postLinks.theme.badge.avatar.visible = true
    let sample = Post(data: postSampleData, theme: draft, fetchAvatar: false)
    sample.helioData?.avatarImageRequest = nil

    await RedditAPI.shared.updatePostsWithAvatar(posts: [sample], avatarSize: 30)

    #expect(sample.helioData?.avatarImageRequest != nil)
  }
}
