import Nuke
import Testing
@testable import HelioKit

@MainActor
struct AvatarVisibilityTests {
  @Test func profileRowsFollowTheCurrentThemeEvenWhenAuthorsOverlap() {
    var theme = defaultTheme
    let post = Post(id: "post")
    post.data = postSampleData
    post.data?.author_fullname = "t2_shared"
    let comment = HelioKit.Comment(data: CommentData(id: "comment", author_fullname: "t2_shared"))
    let rows: [RedditEntityType] = [.post(post), .comment(comment), .comment(HelioKit.Comment(data: CommentData(id: "deleted")))]

    #expect(UserView.postsNeedingAvatars(in: rows, theme: theme).isEmpty)
    #expect(UserView.commentsNeedingAvatars(in: rows, theme: theme).isEmpty)

    theme.comments.theme.badge.avatar.visible = true
    #expect(UserView.postsNeedingAvatars(in: rows, theme: theme).isEmpty)
    #expect(UserView.commentsNeedingAvatars(in: rows, theme: theme) == [comment])

    theme.comments.theme.badge.avatar.visible = false
    theme.postLinks.theme.badge.avatar.visible = true
    #expect(UserView.postsNeedingAvatars(in: rows, theme: theme) == [post])
    #expect(UserView.commentsNeedingAvatars(in: rows, theme: theme).isEmpty)

    theme.postLinks.theme.badge.avatar.visible = false
    theme.posts.badge.avatar.visible = true
    #expect(UserView.postsNeedingAvatars(in: rows, theme: theme) == [post])
    #expect(UserView.commentsNeedingAvatars(in: rows, theme: theme).isEmpty)
  }

  @Test func enablingAvatarsOnLoadedRowsOnlyRequestsMissingAuthors() {
    var theme = defaultTheme
    theme.postLinks.theme.badge.avatar.visible = true
    theme.comments.theme.badge.avatar.visible = true
    let post = Post(id: "post")
    post.data = postSampleData
    let original = Post(id: "original")
    original.data = postSampleData
    original.data?.author_fullname = "t2_original"
    post.helioData?.crosspostOriginal = original
    let comment = HelioKit.Comment(data: CommentData(id: "comment", author_fullname: "t2_comment"))
    let rows: [RedditEntityType] = [.post(post), .comment(comment)]
    #expect(UserView.postsNeedingAvatars(in: rows, theme: theme) == [post, original])
    #expect(UserView.commentsNeedingAvatars(in: rows, theme: theme) == [comment])

    post.helioData?.avatarImageRequest = ImageRequest(stringLiteral: "https://example.invalid/post.png")
    comment.helioData?.avatarImageRequest = ImageRequest(stringLiteral: "https://example.invalid/comment.png")
    #expect(UserView.postsNeedingAvatars(in: rows, theme: theme) == [original])
    #expect(UserView.commentsNeedingAvatars(in: rows, theme: theme).isEmpty)
  }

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
