import Foundation
import Nuke
import SwiftUI
import Synchronization
import Testing
@testable import HelioKit

@MainActor
struct FeedImagePrefetchTests {
  private func gallery(_ count: Int) throws -> [ImgExtracted] {
    try (0 ..< count).map { index in
      let url = try #require(URL(string: "https://example.com/\(index).jpg"))
      let thumbnail = try #require(URL(string: "https://example.com/thumb-\(index).jpg"))
      return ImgExtracted(url: url, size: .square, request: ImageRequest(url: thumbnail))
    }
  }

  @Test(arguments: [(1, 1), (2, 2), (3, 3), (4, 4), (5, 3), (20, 3)])
  func prefetchesOnlyTheThumbnailsShownByEachRow(count: Int, largeCount: Int) throws {
    let images = try gallery(count)
    let post = Post(id: "gallery", subreddit: nil)
    let data = try #require(post.helioData)
    data.extractedMedia = .imgs(images)
    for compact in [true, false] {
      data.layoutCompact = compact
      let requests = FeedItemsManager.imageRequests(in: [.post(post)])
      #expect(requests.map(\.url) == images.prefix(compact ? 1 : largeCount).map(\.request.url))
      #expect(LightBoxMedia.of(data.extractedMedia).compactMap(\.image) == images)
    }
  }

  @Test func anImageAtTheSameURLRedrawsWhenItsSizeChanges() throws {
    let image = try #require(gallery(1).first)
    func row(_ width: CGFloat) -> URLImage {
      URLImage(url: image.url, imgRequest: image.request, size: CGSize(width: width, height: width))
    }
    #expect(row(55) == row(55))
    #expect(row(55) != row(390))
  }

  @Test func missingPosterDoesNotPullInAHiddenImage() throws {
    var images = try gallery(5)
    images[0].videoURL = URL(string: "https://example.com/video.mp4")
    images[1].videoURL = images[0].videoURL
    images[1].posterURL = URL(string: "https://example.com/poster.jpg")
    let post = Post(id: "gallery", subreddit: nil)
    let data = try #require(post.helioData)
    data.extractedMedia = .imgs(images)
    data.layoutCompact = true
    #expect(FeedItemsManager.imageRequests(in: [.post(post)]).isEmpty)
    data.layoutCompact = false
    #expect(FeedItemsManager.imageRequests(in: [.post(post)]).map(\.url) == [images[1].posterURL, images[2].request.url])
  }

  @Test(arguments: [false, nil] as [Bool?])
  func disappearanceCancelsTheOriginalGalleryAfterLayoutChanges(compact: Bool?) throws {
    let images = try gallery(20)
    let post = Post(id: "gallery", subreddit: nil)
    let data = try #require(post.helioData)
    data.extractedMedia = .imgs(images)
    data.layoutCompact = compact
    let prefetches = FeedImagePrefetches()
    var cancelled: [ImageRequest] = []
    let started = FeedItemsManager.imageRequests(in: [.post(post)])
    var window: FeedImagePrefetches.Window? = prefetches.record(started) { cancelled += $0 }

    data.layoutCompact = true
    #expect(FeedItemsManager.imageRequests(in: [.post(post)]).count == 1)
    _ = try #require(window)
    window = nil
    #expect(Set(cancelled.compactMap(\.url)) == Set(images.prefix(3).compactMap(\.request.url)))
  }

  @Test func overlappingWindowsKeepSharedRequestsButCancelOldSizes() throws {
    let url = try #require(URL(string: "https://example.com/image.jpg"))
    let large = ImageRequest(url: url, processors: [ImageProcessors.Resize(width: 300)])
    let compact = ImageRequest(url: url, processors: [ImageProcessors.Resize(width: 90)])
    let shared = ImageRequest(url: url)
    let prefetches = FeedImagePrefetches()
    var cancelled: [ImageRequest] = []
    var first: FeedImagePrefetches.Window? = prefetches.record([large, shared, shared]) { cancelled += $0 }
    var second: FeedImagePrefetches.Window? = prefetches.record([compact, shared]) { cancelled += $0 }

    #expect(first != nil && second != nil)
    first = nil
    #expect(cancelled.map(ImageCacheKey.init(request:)) == [ImageCacheKey(request: large)])
    cancelled.removeAll()
    second = nil
    #expect(Set(cancelled.map(ImageCacheKey.init(request:))) == Set([compact, shared].map(ImageCacheKey.init(request:))))
  }

  @Test func replacingVisibleRowCancelsObsoleteRequestsEvenWhileSwiftUIRetainsOldState() throws {
    let requests = try gallery(3).map(\.request)
    let prefetches = FeedImagePrefetches()
    var cancelled: [ImageRequest] = []
    let large = prefetches.record(requests) { cancelled += $0 }
    let compact = prefetches.record([requests[0]]) { cancelled += $0 }
    large.cancel()
    large.cancel()
    #expect(cancelled.map(\.url) == requests.dropFirst().map(\.url))
    compact.cancel()
    #expect(cancelled.last?.url == requests[0].url)
    #expect(cancelled.count == 3)
  }
}

private final class PendingThumbnails: DataLoading {
  private final class Download: Nuke.Cancellable, @unchecked Sendable {
    let onCancel: () -> Void

    init(_ cancel: @escaping () -> Void) {
      self.onCancel = cancel
    }

    func cancel() {
      onCancel()
    }
  }

  private let pending = Mutex<[UUID: URL]>([:])

  var active: Set<URL> {
    pending.withLock { Set($0.values) }
  }

  func loadData(with request: URLRequest, didReceiveData: @escaping (Data, URLResponse) -> Void, completion: @escaping (Error?) -> Void) -> any Nuke.Cancellable {
    let id = UUID()
    pending.withLock { $0[id] = request.url }
    return Download {
      if self.pending.withLock({ $0.removeValue(forKey: id) }) != nil {
        completion(URLError(.cancelled))
      }
    }
  }
}

@Observable
private final class PrefetchListPosition {
  var row = 0
}

extension FeedImagePrefetchTests {
  private func requireActive(_ loader: PendingThumbnails, _ urls: Set<URL>, sourceLocation: SourceLocation = #_sourceLocation) async throws {
    let deadline = ContinuousClock.now + .seconds(5)
    while loader.active != urls, ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(20))
    }
    let active = loader.active
    try #require(active == urls, sourceLocation: sourceLocation)
  }

  #if targetEnvironment(macCatalyst)
    @Test(.enabled(if: Bundle.main.bundleURL.pathExtension == "app", "Catalyst needs an application host to create a UIWindow"))
  #else
    @Test
  #endif
  func listReleasesAndReacquiresThumbnailsAcrossLayoutScrollAndNavigation() async throws {
    let loader = PendingThumbnails()
    var pipelineConfig = ImagePipeline.Configuration(dataLoader: loader)
    pipelineConfig.imageCache = nil
    let pipeline = ImagePipeline(configuration: pipelineConfig)
    defer { pipeline.invalidate() }
    let credential = RedditCredential(apiAppID: "placeholder-client-id", refreshToken: "placeholder-grant")
    let post = Post(id: "gallery", subreddit: nil)
    let entity = RedditEntityType.post(post)
    let manager = FeedItemsManager(sorting: nil, currentCredential: { credential }, fetchFn: { _, _, _, _, _ in .page([entity], nil) })
    manager.prefetcher = ImagePrefetcher(pipeline: pipeline, maxConcurrentRequestCount: 10)
    await manager.reload()
    let data = try #require(post.helioData)
    let images = try gallery(5)
    data.extractedMedia = .imgs(images)
    data.layoutCompact = false
    let position = PrefetchListPosition()
    let host = UIHostingController(rootView: ScrollViewReader { proxy in
      List {
        Text("Gallery").frame(height: 100).modifier(FeedRowLifecycle(manager: manager, entity: entity)).id(0)
        ForEach(1 ..< 30, id: \.self) { row in
          Text("Row \(row)").frame(height: 100)
        }
      }
      .onChange(of: position.row) { proxy.scrollTo(position.row, anchor: .top) }
    })
    let navigation = UINavigationController(rootViewController: host)
    #if targetEnvironment(macCatalyst)
      let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
      let window = UIWindow(windowScene: scene)
    #else
      let window = UIWindow()
    #endif
    window.frame = CGRect(x: 0, y: 0, width: 340, height: 420)
    window.rootViewController = navigation
    window.isHidden = false
    defer { window.isHidden = true }
    window.layoutIfNeeded()

    let large = Set(images.prefix(3).compactMap(\.request.url))
    let compact = Set(images.prefix(1).compactMap(\.request.url))
    try await requireActive(loader, large)
    data.layoutCompact = true
    try await requireActive(loader, compact)
    data.layoutCompact = false
    try await requireActive(loader, large)
    position.row = 20
    try await requireActive(loader, [])
    position.row = 0
    try await requireActive(loader, large)
    navigation.pushViewController(UIViewController(), animated: false)
    try await requireActive(loader, [])
    navigation.popViewController(animated: false)
    try await requireActive(loader, large)
    position.row = 20
    try await requireActive(loader, [])
  }
}
