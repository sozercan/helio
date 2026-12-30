import Defaults
import NukeUI
import SwiftUI

struct UserView: View {
  @Environment(\.nav) private var nav
  var user: User
  var isOwnProfile = false
  @Default(.SubredditFeedDefSettings) private var subFeedSettings
  @Environment(\.screenAccount) private var account
  @Environment(\.useTheme) private var selectedTheme
  @Environment(\.navPlace) private var navPlace

  private let state: ScreenState
  @State private var kept: KeptModel<UserViewSession>
  private var selectedSection: UserListingSection {
    get { kept.model.selectedSection }
    nonmutating set { kept.model.selectedSection = newValue }
  }

  @State private var updatingFriend = false
  @State private var refreshingUser = false
  @State private var profileRefreshFailed = false
  @State private var userFetchID = UUID()

  init(user: User, isOwnProfile: Bool = false, state: ScreenState = ScreenState()) {
    self.user = user
    self.isOwnProfile = isOwnProfile
    self.state = state
    _kept = State(initialValue: state.keep { UserViewSession() })
  }

  private var isCurrentUser: Bool {
    if isOwnProfile {
      return true
    }
    return account?.user?.isNamed(user.name) == true
  }

  private var availableSections: [UserListingSection] {
    isCurrentUser ? UserListingSection.ownSections : UserListingSection.publicSections
  }

  private static func fetcher(for user: User, section: UserListingSection) -> FeedItemsManager.ItemsFetchFn {
    { after, _, _, _, context in
      let result = await user.refetchOverview(section: section, after, surface: context.surface, limit: context.limit, account: context.credential)
      if case let .success(page) = result, !Task.isCancelled {
        Self.loadCommentAvatars(in: page.items, theme: InMemoryTheme.shared.currentTheme)
      }
      return result
    }
  }

  private static func loadCommentAvatars(in rows: [RedditEntityType], theme: HelioTheme) {
    let comments = commentsNeedingAvatars(in: rows, theme: theme)
    guard !comments.isEmpty else { return }
    Task { await RedditAPI.shared.updateCommentsWithAvatar(comments: comments, avatarSize: theme.comments.theme.badge.avatar.size) }
  }

  static func commentsNeedingAvatars(in rows: [RedditEntityType], theme: HelioTheme) -> [Comment] {
    guard theme.comments.theme.badge.avatar.visible else { return [] }
    return rows.compactMap { row in
      guard case let .comment(comment) = row, comment.helioData?.avatarImageRequest == nil, comment.data?.author_fullname != nil else { return nil }
      return comment
    }
  }

  static func postsNeedingAvatars(in rows: [RedditEntityType], theme: HelioTheme) -> [Post] {
    guard theme.showsPostAvatars else { return [] }
    let posts = rows.compactMap { row -> Post? in
      guard case let .post(post) = row else { return nil }
      return post
    }
    return Post.avatarSubjects(for: posts).filter { $0.helioData?.avatarImageRequest == nil && $0.data?.author_fullname != nil }
  }

  private func toggleSection(_ section: UserListingSection) {
    withAnimation(.easeInOut(duration: 0.2)) {
      selectedSection = selectedSection == section ? .overview : section
    }
  }

  private func toggleFriend() {
    guard !updatingFriend, !refreshingUser, let currentFriend = user.data?.is_friend, let account, let credential = account.credential else { return }
    updatingFriend = true
    Task {
      let changed = await user.setFriend(!currentFriend, account: credential)
      guard ScreenAccount.selected == account else { return }
      if changed {
        user.data?.is_friend = !currentFriend
      }
      updatingFriend = false
    }
  }

  private func reloadUserForCurrentAccount() async {
    guard !updatingFriend else { return }
    let fetchID = UUID()
    userFetchID = fetchID
    let account = ScreenAccount.selected
    refreshingUser = true
    profileRefreshFailed = false
    user.data?.is_friend = nil
    let userName = user.name
    let fetched = if let credential = account?.credential {
      await RedditAPI.shared.fetchUser(userName, account: credential)
    } else {
      UserData?.none
    }
    guard userFetchID == fetchID,
          !Task.isCancelled,
          ScreenAccount.selected == account
    else { return }
    if let fetched {
      user.data = fetched
      profileRefreshFailed = false
    } else {
      profileRefreshFailed = true
    }
    refreshingUser = false
  }

  var body: some View {
    let section = selectedSection
    RedditListingFeed(showSubInPosts: true, title: "\(subFeedSettings.showPrefixOnFeedTitle ? "u/" : "")\(user.data?.name ?? "Loading...")", theme: selectedTheme.lists.bg, fetch: Self.fetcher(for: user, section: section), header: {
      VStack(spacing: 16) {
        if let data = user.data {
          Group {
            ZStack {
              if let bannerImgFull = data.subreddit?.banner_img, !bannerImgFull.isEmpty, let bannerImg = rootURL(bannerImgFull) {
                URLImage(url: bannerImg)
                  .scaledToFill()
                  .frame(maxWidth: .infinity, minHeight: 160, maxHeight: 160)
                  .mask(RR(16, Color.black))
              }
              if let iconFull = data.subreddit?.icon_img, !iconFull.isEmpty, let icon = rootURL(iconFull) {
                URLImage(url: icon)
                  .scaledToFill()
                  .frame(width: 125, height: 125)
                  .mask(Circle())
                  .offset(y: data.subreddit?.banner_img == "" || data.subreddit?.banner_img == nil ? 0 : 80)
              }
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, data.subreddit?.banner_img == "" || data.subreddit?.banner_img == nil ? 0 : 78)

            if let description = data.subreddit?.public_description, !description.isEmpty {
              Text(description.inline)
                .fontSize(15)
                .multilineTextAlignment(.center)
            }

            if !isCurrentUser {
              let name = data.name
              HStack(spacing: 8) {
                Button {
                  nav.present(.userTag(name))
                } label: {
                  if let tag = UserTags.shared.tag(for: name) {
                    UserTagChip(tag: tag, fontSize: 15)
                  } else {
                    Label("Add Tag", systemImage: "tag")
                  }
                }
                Button("Message", systemImage: "envelope") {
                  nav.present(.composeMessage(name, account))
                }
              }
              .fontSize(14, .medium)
              .buttonStyle(.bordered)
              .controlSize(.small)
            }

            if !isCurrentUser {
              if refreshingUser {
                ProgressView()
                  .controlSize(.small)
                  .padding(.vertical, 8)
              } else if let isFriend = data.is_friend {
                Button(action: toggleFriend) {
                  HStack(spacing: 6) {
                    if updatingFriend {
                      ProgressView()
                        .controlSize(.small)
                    } else {
                      Image(systemName: isFriend ? "person.badge.minus" : "person.badge.plus")
                    }
                    Text(isFriend ? "Remove Friend" : "Add Friend")
                  }
                  .fontSize(15, .semibold)
                  .padding(.horizontal, 16)
                  .padding(.vertical, 8)
                  .foregroundStyle(isFriend ? selectedTheme.postLinks.theme.titleText.color() : selectedTheme.general.onAccentColor())
                  .background(isFriend ? Color.secondary.opacity(0.2) : selectedTheme.general.accentColor(), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(updatingFriend)
              } else if profileRefreshFailed {
                Button {
                  Task { await reloadUserForCurrentAccount() }
                } label: {
                  Label("Retry Friend Status", systemImage: "arrow.clockwise")
                    .fontSize(15, .semibold)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .foregroundStyle(selectedTheme.postLinks.theme.titleText.color())
                    .background(Color.secondary.opacity(0.2), in: Capsule())
                }
                .buttonStyle(.plain)
              }
            }

            VStack {
              let accentColor = selectedTheme.general.accentColor()
              HStack {
                if let postKarma = data.link_karma {
                  DataBlock(
                    icon: "highlighter",
                    label: "Post karma",
                    value: "\(formatBigNumber(postKarma))",
                    iconColor: accentColor,
                    labelColor: selectedTheme.postLinks.theme.badge.statsText.color(),
                    valueColor: selectedTheme.postLinks.theme.titleText.color(),
                  )
                  .transition(.opacity)
                  .onTapGesture {
                    toggleSection(.submitted)
                  }
                  .accessibleButton { toggleSection(.submitted) }
                  .accessibilityAddTraits(selectedSection == .submitted ? .isSelected : [])
                  .overlay(selectedSection == .submitted ?
                    accentColor.opacity(0.2)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .allowsHitTesting(false)
                    : nil)
                }

                if let commentKarma = data.comment_karma {
                  DataBlock(
                    icon: "checkmark.message.fill",
                    label: "Comment karma",
                    value: "\(formatBigNumber(commentKarma))",
                    iconColor: accentColor,
                    labelColor: selectedTheme.postLinks.theme.badge.statsText.color(),
                    valueColor: selectedTheme.postLinks.theme.titleText.color(),
                  )
                  .transition(.opacity)
                  .onTapGesture {
                    toggleSection(.comments)
                  }
                  .accessibleButton { toggleSection(.comments) }
                  .accessibilityAddTraits(selectedSection == .comments ? .isSelected : [])
                  .overlay(selectedSection == .comments ?
                    accentColor.opacity(0.2)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .allowsHitTesting(false)
                    : nil)
                }
              }
              if let created = data.created {
                DataBlock(
                  icon: "star.fill",
                  label: "User since",
                  value: "\(Date(timeIntervalSince1970: TimeInterval(created)).joinedLabel)",
                  iconColor: accentColor,
                  labelColor: selectedTheme.postLinks.theme.badge.statsText.color(),
                  valueColor: selectedTheme.postLinks.theme.titleText.color(),
                )
                .transition(.opacity)
              }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            .transition(.opacity)
          }

          if isCurrentUser, user.data?.is_mod == true {
            Button {
              nav.to(.modQueue, from: navPlace)
            } label: {
              HStack(spacing: 12) {
                Image(systemName: "shield.lefthalf.filled")
                  .fontSize(18, .semibold)
                  .foregroundStyle(selectedTheme.general.accentColor())
                Text("Mod Queue")
                  .fontSize(16, .semibold)
                  .foregroundStyle(selectedTheme.postLinks.theme.titleText.color())
                Spacer()
                Image(systemName: "chevron.right")
                  .font(.caption.weight(.semibold))
                  .foregroundStyle(.tertiary)
              }
              .padding(.horizontal, 16)
              .padding(.vertical, 12)
              .themedListRowLikeBG()
              .mask(RR(16, Color.black))
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 8)
          }

          if isCurrentUser {
            Button {
              nav.to(.recentlyRead, from: navPlace)
            } label: {
              HStack(spacing: 12) {
                Image(systemName: "clock.arrow.circlepath")
                  .fontSize(18, .semibold)
                  .foregroundStyle(selectedTheme.general.accentColor())
                Text("Recently Read")
                  .fontSize(16, .semibold)
                  .foregroundStyle(selectedTheme.postLinks.theme.titleText.color())
                Spacer()
                Image(systemName: "chevron.right")
                  .font(.caption.weight(.semibold))
                  .foregroundStyle(.tertiary)
              }
              .padding(.horizontal, 16)
              .padding(.vertical, 12)
              .themedListRowLikeBG()
              .mask(RR(16, Color.black))
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 8)

            Button {
              nav.to(.friends, from: navPlace)
            } label: {
              HStack(spacing: 12) {
                Image(systemName: "person.2.fill")
                  .fontSize(18, .semibold)
                  .foregroundStyle(selectedTheme.general.accentColor())
                Text("Friends")
                  .fontSize(16, .semibold)
                  .foregroundStyle(selectedTheme.postLinks.theme.titleText.color())
                Spacer()
                Image(systemName: "chevron.right")
                  .font(.caption.weight(.semibold))
                  .foregroundStyle(.tertiary)
              }
              .padding(.horizontal, 16)
              .padding(.vertical, 12)
              .themedListRowLikeBG()
              .mask(RR(16, Color.black))
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 8)
          }

          ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
              ForEach(availableSections) { section in
                let isSelected = selectedSection == section
                Button {
                  withAnimation(.easeInOut(duration: 0.2)) {
                    selectedSection = section
                  }
                } label: {
                  Label(section.label, systemImage: section.systemImage)
                    .fontSize(14, .semibold)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .foregroundStyle(isSelected ? Color.white : selectedTheme.postLinks.theme.titleText.color())
                    .background(isSelected ? selectedTheme.general.accentColor() : Color.secondary.opacity(0.15), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
              }
            }
            .padding(.horizontal, 8)
          }

          Text(selectedSection.heading)
            .fontSize(20, .bold)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
        } else if profileRefreshFailed {
          VStack(spacing: 8) {
            Text("Unable to load profile details")
              .fontSize(15)
              .foregroundStyle(selectedTheme.postLinks.theme.badge.statsText.color())
            Button {
              Task { await reloadUserForCurrentAccount() }
            } label: {
              Label("Retry Profile", systemImage: "arrow.clockwise")
                .fontSize(15, .semibold)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .foregroundStyle(selectedTheme.postLinks.theme.titleText.color())
                .background(Color.secondary.opacity(0.2), in: Capsule())
            }
            .buttonStyle(.plain)
          }
          .frame(maxWidth: .infinity)
          .padding(.vertical, 12)
        }
      }
      .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
      .listRowSeparator(.hidden)
      .listRowBackground(Color.clear)
      .transition(.opacity)
    }, disableSearch: true, source: section, refresher: kept.model.refresher, moderationApplies: { section != .hidden }, hidesUnhidden: { section == .hidden }, state: state, nothingSentText: isCurrentUser ? nil : section.nothingSentText(for: user.name), onRefresh: reloadUserForCurrentAccount)
      .navigationBarTitleDisplayMode(.inline)
      .task(id: selectedTheme.comments.theme.badge.avatar.visible) {
        guard let rows = kept.model.refresher.manager?.entities else { return }
        Self.loadCommentAvatars(in: rows, theme: selectedTheme)
      }
      .task(id: selectedTheme.showsPostAvatars) {
        guard let rows = kept.model.refresher.manager?.entities else { return }
        let missing = Self.postsNeedingAvatars(in: rows, theme: selectedTheme)
        guard !missing.isEmpty else { return }
        await RedditAPI.shared.updatePostsWithAvatar(posts: missing, avatarSize: selectedTheme.postLinks.theme.badge.avatar.size)
      }
      .task {
        if user.data == nil || !isCurrentUser {
          await reloadUserForCurrentAccount()
        }
      }
      .onChange(of: account) { _, _ in
        updatingFriend = false
        if !isCurrentUser, selectedSection.isPrivate {
          selectedSection = .overview
        }
        if !isOwnProfile {
          Task { await reloadUserForCurrentAccount() }
        }
      }
  }
}

@MainActor
@Observable
final class UserViewSession {
  let refresher = FeedRefresher()
  var selectedSection: UserListingSection = .overview
}
