import Defaults
import Nuke
import NukeExtensions
import NukeUI
import SwiftUI
import VisionKit

@MainActor
@Observable
final class GIFAutoplayPolicy {
  static let shared = GIFAutoplayPolicy()

  private(set) var enabled: Bool
  @ObservationIgnored private var defaultsTask: Task<Void, Never>?
  @ObservationIgnored private var accessibilityObserver: NSObjectProtocol?

  private init() {
    enabled = UIAccessibility.isVideoAutoplayEnabled && Defaults[.VideoDefSettings].autoPlay
    defaultsTask = Task { @MainActor [weak self] in
      for await settings in Defaults.updates(.VideoDefSettings) {
        self?.enabled = UIAccessibility.isVideoAutoplayEnabled && settings.autoPlay
      }
    }
    accessibilityObserver = NotificationCenter.default.addObserver(
      forName: UIAccessibility.videoAutoplayStatusDidChangeNotification,
      object: nil,
      queue: .main,
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        self?.enabled = UIAccessibility.isVideoAutoplayEnabled && Defaults[.VideoDefSettings].autoPlay
      }
    }
  }
}

struct URLImage: View, Equatable {
  static func == (lhs: URLImage, rhs: URLImage) -> Bool {
    lhs.url == rhs.url && lhs.imgRequest?.url == rhs.imgRequest?.url && lhs.showOverlay == rhs.showOverlay && lhs.gifScrubber === rhs.gifScrubber && lhs.posterURL == rhs.posterURL && lhs.videoURL == rhs.videoURL && lhs.mediaSize == rhs.mediaSize && lhs.previewURLs == rhs.previewURLs
  }

  let url: URL
  var doLiveText: Bool = false
  var showOverlay: Bool = false
  var imgRequest: ImageRequest?
  var processors: [ImageProcessing]?
  var size: CGSize?
  var posterURL: URL?
  var videoURL: URL?
  var mediaSize: MediaSize?
  var previewURLs: [URL] = []
  var gifScrubber: GIFScrubber?
  var hideErrorOverlay: Bool = false
  @State private var failedVideoURL: URL?

  var body: some View {
    image.accessibilityIgnoresInvertColors()
  }

  private var shouldAutoplayGIF: Bool {
    gifScrubber != nil || GIFAutoplayPolicy.shared.enabled
  }

  private var playableVideoURL: URL? {
    videoURL == failedVideoURL ? nil : videoURL
  }

  private func loopingVideo(_ videoURL: URL) -> some View {
    LoopingVideo(url: videoURL, posterURL: posterURL) { failedVideoURL = videoURL }
      .id(videoURL)
  }

  private func originalImage(retrying request: ImageRequest) -> some View {
    LazyImageOpt(request: ImageRequest(url: url, processors: request.processors, userInfo: request.userInfo)) { state in
      if let image = state.image {
        image
          .resizable()
          .scaledToFill()
          .frame(width: size?.width, height: size?.height)
      } else {
        CachedPreview(urls: previewURLs, size: size) { EmptyView() }
      }
    }
    .onDisappear(.cancel)
  }

  @ViewBuilder
  private var image: some View {
    if url.isGIF {
      if !shouldAutoplayGIF {
        LazyImageOpt(url: posterURL ?? url) { posterState in
          if let image = posterState.image {
            image
              .resizable()
              .scaledToFill()
              .frame(width: size?.width, height: size?.height)
          } else if posterState.error != nil {
            if hideErrorOverlay {
              Color.clear
            } else {
              Color.red.opacity(0.1)
                .overlay(Image(systemName: "xmark.circle.fill").foregroundStyle(.red))
            }
          } else {
            URLImageLoader(size: 50).scaledToFit()
          }
        }
        .onDisappear(.cancel)
        .processors(processors)
      } else if gifScrubber == nil, let playableVideoURL {
        loopingVideo(playableVideoURL)
          .frame(width: size?.width, height: size?.height)
      } else {
        LazyImageOpt(url: url) { state in
          if let imageData = state.imageContainer?.data {
            if let gifScrubber {
              ScrubbableGIF(data: imageData, scrubber: gifScrubber)
                .scaledToFit()
                .frame(width: size?.width, height: size?.height)
            } else {
              GIFImage(data: imageData, size: size)
                .scaledToFit()
                .frame(width: size?.width, height: size?.height)
            }
          } else if let playableVideoURL, let mediaSize {
            loopingVideo(playableVideoURL)
              .aspectRatio(mediaSize.cgSize, contentMode: .fit)
          } else if state.error != nil {
            if !hideErrorOverlay {
              Color.red.opacity(0.1)
                .overlay(Image(systemName: "xmark.circle.fill").foregroundStyle(.red))
            }
          } else {
            ZStack {
              if let posterURL {
                LazyImageOpt(url: posterURL) { posterState in
                  posterState.image?
                    .resizable()
                    .scaledToFill()
                }
              }
              URLImageLoader(size: 50).scaledToFit()
            }
          }
        }
        .onDisappear(.cancel)
        .processors(processors)
      }
    } else {
      if let imgRequest {
        LazyImageOpt(request: imgRequest, transaction: .init(animation: .default)) { state in
          if let image = state.image {
            if doLiveText, ImageAnalyzer.isSupported {
              LiveTextInteraction(image: image, showOverlay: showOverlay)
                .scaledToFill()
                .frame(width: size?.width, height: size?.height)
            } else {
              image
                .resizable()
                .scaledToFill()
                .frame(width: size?.width, height: size?.height)
            }
          } else if state.error != nil, imgRequest.url != url {
            originalImage(retrying: imgRequest)
          } else {
            CachedPreview(urls: previewURLs.filter { $0 != imgRequest.url }, size: size) { EmptyView() }
          }
        }
        .onDisappear(.cancel)
      } else {
        LazyImageOpt(url: url) { state in
          if let image = state.image {
            if doLiveText, ImageAnalyzer.isSupported {
              LiveTextInteraction(image: image, showOverlay: showOverlay)

                .frame(width: size?.width, height: size?.height)
                .scaledToFit()
            } else {
              image
                .resizable()
                .frame(width: size?.width, height: size?.height)
                .scaledToFit()
            }
          } else {
            CachedPreview(urls: previewURLs, size: size) {
              if state.error == nil {
                URLImageLoader(size: 50).scaledToFit()
              } else if !hideErrorOverlay {
                Color.red.opacity(0.1)
                  .overlay(Image(systemName: "xmark.circle.fill").foregroundStyle(.red))
              }
            }
          }
        }
        .onDisappear(.cancel)
        .processors(processors)
      }
    }
  }
}

private struct CachedPreview<Fallback: View>: View {
  let urls: [URL]
  let size: CGSize?
  @ViewBuilder let fallback: Fallback
  @State private var cachedURL: URL?

  var body: some View {
    ZStack {
      if let cachedURL {
        LazyImageOpt(request: ImageRequest(url: cachedURL, options: .returnCacheDataDontLoad)) { state in
          if let image = state.image {
            image
              .resizable()
              .aspectRatio(contentMode: size == nil ? .fit : .fill)
              .frame(width: size?.width, height: size?.height)
          } else if state.error != nil {
            fallback
          }
        }
      } else {
        fallback
      }
    }
    .task(id: urls) { cachedURL = await largestCachedImage(of: urls) }
  }
}

func largestCachedImage(of urls: [URL], in pipeline: ImagePipeline = .shared) async -> URL? {
  urls.last { pipeline.cache.containsData(for: ImageRequest(url: $0)) }
}

struct ThumbReqImage: View, Equatable {
  static func == (lhs: ThumbReqImage, rhs: ThumbReqImage) -> Bool {
    lhs.imgRequest.url == rhs.imgRequest.url
  }

  var imgRequest: ImageRequest

  var body: some View {
    image.accessibilityIgnoresInvertColors()
  }

  private var image: some View {
    LazyImageOpt(request: imgRequest, transaction: .init(animation: .default)) { state in
      if let image = state.image {
        image
      } else {
        Color.acceptablePrimary.opacity(0.3)
      }
    }
    .onDisappear(.cancel)
  }
}

struct URLImageLoader: View, Equatable {
  let size: Double

  var body: some View {
    Image(.loader)
      .resizable()
      .scaledToFit()
      .mask(Circle())
      .opacity(0.5)
      .frame(maxWidth: size, maxHeight: size)
  }
}
