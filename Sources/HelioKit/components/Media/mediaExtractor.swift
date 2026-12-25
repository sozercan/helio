import Alamofire
import Foundation
import Nuke
import NukeUI
import SwiftUI
import YouTubePlayerKit

struct ImgExtracted: Equatable, Identifiable {
  static func == (lhs: ImgExtracted, rhs: ImgExtracted) -> Bool {
    lhs.id == rhs.id && lhs.size == rhs.size && lhs.request.url == rhs.request.url && lhs.posterURL == rhs.posterURL && lhs.videoURL == rhs.videoURL && lhs.previewURLs == rhs.previewURLs
  }

  let url: URL
  let size: MediaSize?
  let request: ImageRequest
  var posterURL: URL?
  var videoURL: URL?
  var previewURLs: [URL] = []
  var id: String {
    self.url.absoluteString
  }

  var prefetchRequest: ImageRequest? {
    videoURL == nil ? request : posterURL.map { ImageRequest(url: $0) }
  }
}

struct YTMediaExtracted: Equatable, Identifiable {
  static func == (lhs: YTMediaExtracted, rhs: YTMediaExtracted) -> Bool {
    lhs.id == rhs.id && lhs.startSeconds == rhs.startSeconds && lhs.sourceURL == rhs.sourceURL
  }

  let videoID: String
  let size: MediaSize
  let thumbnailURL: URL
  let thumbnailRequest: ImageRequest
  let player: YouTubePlayer
  let author: String
  let authorURL: URL
  let sourceURL: URL?
  let startSeconds: Int?
  var id: String {
    self.videoID
  }

  init(
    videoID: String,
    size: MediaSize,
    thumbnailURL: URL,
    thumbnailRequest: ImageRequest,
    player: YouTubePlayer,
    author: String,
    authorURL: URL,
    sourceURL: URL? = nil,
    startSeconds: Int? = nil,
  ) {
    self.videoID = videoID
    self.size = size
    self.thumbnailURL = thumbnailURL
    self.thumbnailRequest = thumbnailRequest
    self.player = player
    self.author = author
    self.authorURL = authorURL
    self.sourceURL = sourceURL
    self.startSeconds = startSeconds
  }
}

func imgurGifvVideoURL(_ urlString: String) -> URL? {
  guard let url = URL(string: urlString), let host = url.host()?.lowercased(), host == "imgur.com" || host.hasSuffix(".imgur.com"), url.pathExtension.lowercased() == "gifv" else { return nil }
  var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
  components?.scheme = "https"
  components?.host = "i.imgur.com"
  components?.path = (url.path as NSString).deletingPathExtension + ".mp4"
  return components?.url
}

struct StreamableCached: Equatable {
  let url: URL
  let size: MediaSize?
}

enum MediaExtractedType: Equatable {
  case link(PreviewModel)
  case video(SharedVideo)
  case imgs([ImgExtracted])
  case yt(YTMediaExtracted)
  case hosted(HostedVideo)
  case linked(RedditLink)
}

extension MediaExtractedType {
  var shown: MediaExtractedType {
    guard case let .hosted(video) = self else { return self }
    return switch video.state {
    case .unresolved, .resolving: self
    case let .ready(sharedVideo): .video(sharedVideo)
    case .failed: .link(PreviewModel.shared(video.pageURL, compact: false, fetch: false))
    }
  }

  func isTappableInFeed(mediaTappable: Bool, compact: Bool) -> Bool {
    switch shown {
    case .link: true
    case let .linked(link):
      if case .comment = link.entity {
        compact || mediaTappable
      } else {
        true
      }
    default: mediaTappable
    }
  }
}

func decodingFilling(_ side: Double) -> ImageRequest.ThumbnailOptions {
  ImageRequest.ThumbnailOptions(size: CGSize(width: side, height: side), unit: .points, contentMode: .aspectFill)
}

func singleImageProcessing(compact: Bool, contentWidth: Double, url: URL, knownSize: Bool = true, compactThumbnailsGIFs: Bool = false) -> (processors: [ImageProcessing], userInfo: [ImageRequest.UserInfoKey: Any]) {
  guard contentWidth > 0 || compact else { return ([], [:]) }
  guard compact else {
    guard knownSize else {
      let square = CGSize(width: contentWidth, height: contentWidth)
      let processors: [ImageProcessing] = [ImageProcessors.Resize(size: square, unit: .points, contentMode: .aspectFill, crop: false, upscale: true)]
      return (processors, url.isGIF ? [:] : [.thumbnailKey: decodingFilling(contentWidth)])
    }
    let processors: [ImageProcessing] = [ImageProcessors.Resize(width: contentWidth, unit: .points, upscale: true)]
    guard !url.isGIF else { return (processors, [:]) }
    return (processors, [.thumbnailKey: ImageRequest.ThumbnailOptions(size: CGSize(width: contentWidth, height: 1_000_000), unit: .points, contentMode: .aspectFit)])
  }
  let square = CGSize(width: scaledCompactModeThumbSize(), height: scaledCompactModeThumbSize())
  let processors: [ImageProcessing] = contentWidth == 0 ? [] : [ImageProcessors.Resize(size: square, unit: .points, contentMode: .aspectFill, crop: false, upscale: true)]
  guard compactThumbnailsGIFs || !url.isGIF else { return (processors, [:]) }
  return (processors, [.thumbnailKey: ImageRequest.ThumbnailOptions(size: square, unit: .points, contentMode: .aspectFill)])
}

private func isGenuineYouTubeHost(_ urlString: String) -> Bool {
  guard let host = URLComponents(string: urlString)?.host?.lowercased() else { return false }
  return host == "youtube.com"
    || host.hasSuffix(".youtube.com")
    || host == "youtu.be"
    || host == "www.youtu.be"
    || host == "youtube-nocookie.com"
    || host.hasSuffix(".youtube-nocookie.com")
}

private func parseYouTubeStartSeconds(from rawURL: String) -> Int? {
  guard let components = URLComponents(string: rawURL),
        let raw = components.queryItems?.first(where: { $0.name == "t" || $0.name == "start" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines),
        !raw.isEmpty
  else {
    return nil
  }
  if let plain = Int(raw), plain > 0 {
    return plain
  }
  let pattern = #"^(?:(\d+)h)?(?:(\d+)m)?(?:(\d+)s?)?$"#
  guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
        let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw))
  else {
    return nil
  }
  func intGroup(_ idx: Int) -> Int? {
    let range = match.range(at: idx)
    guard range.location != NSNotFound else { return 0 }
    guard let swiftRange = Range(range, in: raw) else { return nil }
    return Int(raw[swiftRange])
  }
  guard let hours = intGroup(1),
        let minutes = intGroup(2),
        let seconds = intGroup(3)
  else {
    return nil
  }
  let (hourSec, hOverflow) = hours.multipliedReportingOverflow(by: 3600)
  let (minSec, mOverflow) = minutes.multipliedReportingOverflow(by: 60)
  let (hmSec, hmOverflow) = hourSec.addingReportingOverflow(minSec)
  let (total, totalOverflow) = hmSec.addingReportingOverflow(seconds)
  guard !hOverflow, !mOverflow, !hmOverflow, !totalOverflow, total > 0 else {
    return nil
  }
  return total
}

private func makeYouTubePlayer(videoID: String, startSeconds: Int?) -> YouTubePlayer {
  YouTubePlayer(
    source: .video(id: videoID),
    configuration: .init(startTime: startSeconds),
  )
}

private func extractYouTubeMedia(_ data: PostData, contentWidth: Double, theme: HelioTheme?) -> YTMediaExtracted? {
  if data.media?.type == "youtube.com",
     let oembed = data.media?.oembed,
     let html = oembed.html,
     let ytID = extractYoutubeIdFromOEmbed(html),
     let thumbURL = oembed.thumbnail_url.flatMap(URL.init(string:)) ?? URL(string: "https://i.ytimg.com/vi/\(ytID)/hqdefault.jpg"),
     let watchURL = URL(string: "https://www.youtube.com/watch?v=\(ytID)")
  {
    let originalURL = URL(string: data.url)
    let startSeconds = parseYouTubeStartSeconds(from: data.url)
    let thumbReq = youTubeThumbnailRequest(thumbURL, contentWidth: contentWidth, theme: theme)
    let size = MediaSize(width: oembed.width, height: oembed.height) ?? .widescreen
    return YTMediaExtracted(videoID: ytID, size: size, thumbnailURL: thumbURL, thumbnailRequest: thumbReq, player: makeYouTubePlayer(videoID: ytID, startSeconds: startSeconds), author: oembed.author_name ?? "", authorURL: oembed.author_url.flatMap(URL.init(string:)) ?? watchURL, sourceURL: originalURL ?? watchURL, startSeconds: startSeconds)
  }

  if isGenuineYouTubeHost(data.url),
     case let .youtube(ytID) = parseRedditURL(data.url),
     !ytID.isEmpty,
     let thumbURL = previewPosterURL(data) ?? URL(string: "https://i.ytimg.com/vi/\(ytID)/hqdefault.jpg"),
     let watchURL = URL(string: "https://www.youtube.com/watch?v=\(ytID)")
  {
    let originalURL = URL(string: data.url)
    let startSeconds = parseYouTubeStartSeconds(from: data.url)
    let thumbReq = youTubeThumbnailRequest(thumbURL, contentWidth: contentWidth, theme: theme)
    return YTMediaExtracted(videoID: ytID, size: .widescreen, thumbnailURL: thumbURL, thumbnailRequest: thumbReq, player: makeYouTubePlayer(videoID: ytID, startSeconds: startSeconds), author: data.media?.oembed?.author_name ?? "", authorURL: data.media?.oembed?.author_url.flatMap(URL.init(string:)) ?? watchURL, sourceURL: originalURL ?? watchURL, startSeconds: startSeconds)
  }
  return nil
}

private struct MediaSpace {
  let compact: Bool
  let contentWidth: Double
  let widestShown: Double
  let windowHeight: Double
  let displayScale: Double

  func uncroppedWidth(of size: MediaSize?, in width: Double) -> Double {
    let isCapped = CachedDefaults[.PostLinkDefSettings].maxMediaHeightScreenPercentage != .original && windowHeight > 0
    return isCapped ? SizedMedia.width(fitting: size, contentWidth: width, height: windowHeight) : width
  }
}

func mediaExtractor(compact: Bool, contentWidth: Double, windowHeight: Double = .infinity, displayScale: Double = CGFloat.screenScale, _ data: PostData, theme: HelioTheme? = nil, fetchLinkMetadata: Bool = true) -> MediaExtractedType? {
  guard !data.is_self, data.crosspostOriginal == nil else { return nil }

  let rowWidth = contentWidth
  let contentWidth = contentWidth - ((theme?.postLinks.theme.innerPadding.horizontal ?? 0) * 2) - ((theme?.postLinks.theme.outerHPadding ?? 0) * 2)
  let isFullBleed = theme?.postLinks.theme.outerHPadding == 0
  let space = MediaSpace(compact: compact, contentWidth: contentWidth, widestShown: isFullBleed ? rowWidth : contentWidth, windowHeight: windowHeight, displayScale: displayScale)

  if let gallery = extractGalleryImages(data, in: space) {
    return .imgs(gallery)
  }

  if let videoPreview = data.preview?.reddit_video_preview, let videoURL = (videoPreview.hls_url ?? videoPreview.fallback_url).flatMap(URL.init(string:)) {
    return .video(SharedVideo.get(url: videoURL, size: videoSize(data, width: videoPreview.width, height: videoPreview.height), posterURL: previewPosterURL(data), dashURL: videoPreview.dash_url.flatMap(URL.init(string:)), fallbackURL: videoPreview.fallback_url.flatMap(URL.init(string:))))
  }

  if let redditVideo = data.media?.reddit_video, let videoURL = (redditVideo.hls_url ?? redditVideo.fallback_url).flatMap(URL.init(string:)) {
    return .video(SharedVideo.get(url: videoURL, size: videoSize(data, width: redditVideo.width.map(Double.init), height: redditVideo.height.map(Double.init)), posterURL: previewPosterURL(data), dashURL: redditVideo.dash_url.flatMap(URL.init(string:)), fallbackURL: redditVideo.fallback_url.flatMap(URL.init(string:))))
  }

  if let yt = extractYouTubeMedia(data, contentWidth: contentWidth, theme: theme) {
    return .yt(yt)
  }

  if let mp4 = imgurGifvVideoURL(data.url) {
    return .video(SharedVideo.get(url: mp4, size: videoSize(data, width: nil, height: nil), posterURL: previewPosterURL(data)))
  }

  if let redgifsID = HostedVideo.redgifsID(from: data.url), let pageURL = URL(string: data.url) {
    return .hosted(HostedVideo(.redgifs, shortCode: redgifsID, pageURL: pageURL))
  }

  if let url = directImageURL(data) {
    let source = data.preview?.images?.first?.source
    return .imgs([extractSingleImage(data, url: url, size: MediaSize(width: source?.width, height: source?.height), in: space)])
  }

  if let images = data.preview?.images, !images.isEmpty, let image = images[0].source, let rawSrc = image.url, !rawSrc.contains("external-preview"), let imgURL = rootURL(rawSrc.replacing("/preview.", with: "/i.").escape) ?? loadableMediaURL(rawSrc.escape), let width = image.width, let height = image.height {
    return .imgs([extractSingleImage(data, url: imgURL, size: MediaSize(width: width, height: height), in: space, compactThumbnailsGIFs: true)])
  }

  if VIDEOS_FORMATS.contains(where: { data.url.hasSuffix($0) }), let url = URL(string: data.url) {
    return .video(SharedVideo.get(url: url, size: videoSize(data, width: nil, height: nil), posterURL: previewPosterURL(data)))
  }

  if data.url.contains("streamable.com"), let pageURL = URL(string: data.url) {
    return .hosted(HostedVideo(.streamable, shortCode: HostedVideo.streamableShortCode(from: data.url), pageURL: pageURL))
  }

  return extractLink(data, compact: compact, fetchLinkMetadata: fetchLinkMetadata)
}

private func extractSingleImage(_ data: PostData, url: URL, size: MediaSize?, in space: MediaSpace, compactThumbnailsGIFs: Bool = false) -> ImgExtracted {
  let compact = space.compact
  let contentWidth = compact ? space.contentWidth : space.uncroppedWidth(of: size, in: space.contentWidth)
  let (processors, userInfo) = singleImageProcessing(compact: compact, contentWidth: contentWidth, url: url, knownSize: size != nil, compactThumbnailsGIFs: compactThumbnailsGIFs)
  let preview = data.preview?.images?.first
  let previews = SizedMedia.uncropped(preview?.resolutions ?? [], of: size)
  let widthShown = compact ? SizedMedia.width(filling: CGSize(scaledCompactModeThumbSize()), size: size) : space.uncroppedWidth(of: size, in: space.widestShown)
  let pixels = widthShown * space.displayScale
  let sizedURL = previews.smallest(covering: pixels)?.url
  let isGIF = url.isGIF
  let videoURL: URL? = if isGIF, let mp4 = preview?.variants?.mp4 {
    SizedMedia.uncropped(mp4.resolutions ?? [], of: size).smallest(covering: pixels)?.url ?? mp4.source?.url.flatMap { loadableMediaURL($0.escape) }
  } else {
    nil
  }
  return ImgExtracted(
    url: url,
    size: size,
    request: ImageRequest(url: isGIF ? url : sizedURL ?? url, processors: processors + [ImageProcessors.ScaleFixer()], userInfo: userInfo),
    posterURL: isGIF ? sizedURL ?? previewPosterURL(data) : nil,
    videoURL: videoURL,
    previewURLs: isGIF ? [] : previews.map(\.url),
  )
}

private func extractLink(_ data: PostData, compact: Bool, fetchLinkMetadata: Bool) -> MediaExtractedType? {
  let isRedditPath = data.url.hasPrefix("/r/") || data.url.hasPrefix("/u/")
  let linkedURL = isRedditPath ? "https://reddit.com\(data.url)" : data.url
  if let link = RedditLink(parseRedditURL(linkedURL)) {
    if fetchLinkMetadata {
      link.load()
    }
    return .linked(link)
  }

  if isRedditPath || data.post_hint == "link" || !data.domain.isEmpty, let linkURL = URL(string: linkedURL) {
    return .link(PreviewModel.shared(linkURL, compact: compact, fetch: fetchLinkMetadata))
  }

  return nil
}

extension URL {
  var isGIF: Bool {
    pathExtension.lowercased() == "gif"
  }
}

private func extractGalleryImages(_ data: PostData, in space: MediaSpace) -> [ImgExtracted]? {
  guard data.is_gallery == true, let galleryData = data.gallery_data?.items, let metadata = data.media_metadata else {
    return nil
  }
  let compact = space.compact
  let contentWidth = space.contentWidth
  let halfWidth = (contentWidth - ImageMediaPost.gallerySpacing) / 2
  let sizes = [
    1: [0: contentWidth],
    2: [0: halfWidth, 1: halfWidth],
    3: [0: halfWidth, 1: halfWidth, 2: contentWidth],
  ]
  let thumbnailInfo = galleryThumbnailInfo(from: data.thumbnail)
  let fallbackExtension = if let ext = thumbnailInfo?.extension, ext != "gif" {
    ext
  } else {
    "jpeg"
  }

  let items = galleryData.compactMap { item -> (meta: MediaMetadataItem, resolved: (url: URL, size: MediaSize?))? in
    let id = item.media_id
    guard case let .some(itemMeta?) = metadata[id], let resolved = resolvedGalleryImage(
      mediaID: id,
      itemMeta: itemMeta,
      thumbnailInfo: thumbnailInfo,
      fallbackExtension: fallbackExtension,
    ) else { return nil }
    return (itemMeta, resolved)
  }

  let images = items.enumerated().map { i, item in
    let (itemMeta, resolved) = item
    let actualWidth = sizes[items.count]?[i] ?? halfWidth
    let sizeSimple = compact ? scaledCompactModeThumbSize() : actualWidth
    let processors: [ImageProcessing] = contentWidth == 0 ? [] : [ImageProcessors.Resize(size: .init(width: sizeSimple, height: sizeSimple), unit: .points, contentMode: .aspectFill, crop: false, upscale: true)]
    var userInfo: [ImageRequest.UserInfoKey: Any] = [:]
    if compact, !resolved.url.isGIF {
      userInfo[.thumbnailKey] = ImageRequest.ThumbnailOptions(size: .init(width: scaledCompactModeThumbSize(), height: scaledCompactModeThumbSize()), unit: .points, contentMode: .aspectFill)
    } else if contentWidth != 0, !resolved.url.isGIF {
      userInfo[.thumbnailKey] = decodingFilling(sizeSimple)
    }
    let isGIF = resolved.url.isGIF
    let previews = SizedMedia.uncropped((itemMeta.p ?? []).map { PreviewImg(url: $0.u, width: $0.x, height: $0.y, id: nil) }, of: resolved.size)
    let shownHalf = (space.widestShown - ImageMediaPost.gallerySpacing) / 2
    let cell = compact ? CGSize(sizeSimple) : CGSize(width: items.count == 3 && i == 2 ? space.widestShown : shownHalf, height: shownHalf)
    let widthShown = items.count == 1 && !compact ? space.uncroppedWidth(of: resolved.size, in: space.widestShown) : SizedMedia.width(filling: cell, size: resolved.size)
    let sizedURL = previews.smallest(covering: widthShown * space.displayScale)?.url
    return ImgExtracted(
      url: resolved.url,
      size: resolved.size,
      request: ImageRequest(url: isGIF ? resolved.url : sizedURL ?? resolved.url, processors: processors + [ImageProcessors.ScaleFixer()], userInfo: userInfo),
      posterURL: isGIF ? sizedURL ?? itemMeta.p?.last?.u.flatMap { URL(string: $0.escape) } : nil,
      videoURL: isGIF ? itemMeta.s?.mp4.flatMap { loadableMediaURL($0.escape) } : nil,
      previewURLs: isGIF ? [] : previews.map(\.url),
    )
  }
  return images.isEmpty ? nil : images
}

private let galleryImageExtensions: Set<String> = ["jpg", "jpeg", "png", "gif", "webp"]

private func isPlainRedditMediaID(_ mediaID: String) -> Bool {
  !mediaID.isEmpty && mediaID.count <= 64 && mediaID.unicodeScalars.allSatisfy {
    ("a" ... "z").contains($0) || ("A" ... "Z").contains($0) || ("0" ... "9").contains($0)
  }
}

private func galleryThumbnailInfo(from thumbnail: String?) -> (mediaID: String, extension: String)? {
  guard
    let thumbnail,
    let url = URL(string: thumbnail.escape),
    let host = url.host?.lowercased(),
    host == "preview.redd.it" || host == "i.redd.it"
  else { return nil }
  let filename = url.lastPathComponent
  let ext = url.pathExtension.lowercased()
  guard galleryImageExtensions.contains(ext) else { return nil }
  let mediaID = (filename as NSString).deletingPathExtension
  guard isPlainRedditMediaID(mediaID) else { return nil }
  return (mediaID, ext)
}

private func isRedditHostedGIFSourceURL(_ raw: String) -> Bool {
  guard let components = URLComponents(string: raw.escape), let host = components.host?.lowercased() else {
    return false
  }
  if host == "i.redd.it" {
    return (components.path as NSString).pathExtension.lowercased() == "gif"
  }
  if host == "preview.redd.it" {
    return components.queryItems?.contains(where: { $0.name.lowercased() == "format" && $0.value?.lowercased() == "mp4" }) == true
  }
  return false
}

private func isRedditHostedGIFMetadata(mediaID: String, item: MediaMetadataItem) -> Bool {
  guard !mediaID.isEmpty, !mediaID.hasPrefix("giphy|") else { return false }
  if item.m?.lowercased() == "image/gif" || item.e == "AnimatedImage" {
    return true
  }
  let sourceURLs = [item.s?.gif, item.s?.mp4, item.s?.u].compactMap(\.self)
  return sourceURLs.contains(where: isRedditHostedGIFSourceURL)
}

private func mimeExtension(from mime: String?) -> String? {
  guard let parts = mime?.split(separator: "/"), parts.count == 2 else { return nil }
  let subtype = String(parts[1]).lowercased()
  return galleryImageExtensions.contains(subtype) ? subtype : nil
}

func recoveredFailedGalleryImageURL(mediaID: String, itemMeta: MediaMetadataItem, thumbnail: String?) -> URL? {
  let thumbnailInfo = galleryThumbnailInfo(from: thumbnail)
  let fallbackExtension = thumbnailInfo.flatMap { $0.extension == "gif" ? nil : $0.extension } ?? "jpeg"
  return resolvedGalleryImage(
    mediaID: mediaID,
    itemMeta: itemMeta,
    thumbnailInfo: thumbnailInfo,
    fallbackExtension: fallbackExtension,
  )?.url
}

private func resolvedGalleryImage(
  mediaID: String,
  itemMeta: MediaMetadataItem,
  thumbnailInfo: (mediaID: String, extension: String)?,
  fallbackExtension: String,
) -> (url: URL, size: MediaSize?)? {
  if let extArr = itemMeta.m?.split(separator: "/"), let rawExt = extArr.last, !rawExt.isEmpty, let size = itemMeta.s, let imgURL = URL(string: "https://i.redd.it/\(mediaID).\(rawExt)") {
    return (imgURL, MediaSize(width: size.x, height: size.y))
  }

  if isRedditHostedGIFMetadata(mediaID: mediaID, item: itemMeta), isPlainRedditMediaID(mediaID), let gifURL = URL(string: "https://i.redd.it/\(mediaID).gif") {
    return (gifURL, MediaSize(width: itemMeta.s?.x, height: itemMeta.s?.y))
  }

  guard itemMeta.status.lowercased() == "failed", isPlainRedditMediaID(mediaID) else {
    return nil
  }
  let ext = mimeExtension(from: itemMeta.m)
    ?? (thumbnailInfo?.mediaID == mediaID ? thumbnailInfo?.extension : nil)
    ?? fallbackExtension
  guard let imgURL = URL(string: "https://i.redd.it/\(mediaID).\(ext)") else {
    return nil
  }
  return (imgURL, nil)
}

func directImageURL(_ data: PostData) -> URL? {
  guard let url = URL(string: data.url.escape), IMAGES_FORMATS.contains(".\(url.pathExtension.lowercased())") else { return nil }
  return loadableMediaURL(url)
}

func youTubeThumbnailRequest(_ url: URL, contentWidth: Double, theme: HelioTheme?) -> ImageRequest {
  ImageRequest(url: url, processors: [.resize(width: getPostContentWidth(contentWidth: contentWidth, theme: theme))], priority: .normal)
}

func previewPosterURL(_ data: PostData) -> URL? {
  data.preview?.images?.first?.source?.url.flatMap { loadableMediaURL($0.escape) }
}

private func videoSize(_ data: PostData, width: Double?, height: Double?) -> MediaSize? {
  let source = data.preview?.images?.first?.source
  return MediaSize(width: width, height: height) ?? MediaSize(width: source?.width, height: source?.height)
}

private func loadableMediaURL(_ url: URL) -> URL {
  guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
        let items = components.queryItems, !items.isEmpty else { return url }
  let kept = items.filter { !isTrackingParameter($0.name) }
  guard kept.count < items.count else { return url }
  components.queryItems = kept.isEmpty ? nil : kept
  return components.url ?? url
}

private func isTrackingParameter(_ name: String) -> Bool {
  let name = name.lowercased()
  return name.hasPrefix("utm_") || ["fbclid", "gclid", "igshid", "mc_cid", "mc_eid", "ref", "ref_src"].contains(name)
}

func loadableMediaURL(_ string: String) -> URL? {
  URL(string: string).map(loadableMediaURL)
}

private func extractYoutubeIdFromOEmbed(_ text: String) -> String? {
  let pattern = "(?<=www\\.youtube\\.com/embed/)[A-Za-z0-9_-]+"
  let regex = try? NSRegularExpression(pattern: pattern)
  return regex?.firstMatch(in: text, options: [], range: NSRange(text.startIndex..., in: text)).map {
    String(text[Range($0.range, in: text)!])
  }
}

struct StreamableAPIResponse: Codable {
  let status: Int?
  let files: StreamableAPIFiles?

  var playableVideo: (url: URL, size: MediaSize?)? {
    guard status == 2, let mp4 = files?.mp4 ?? files?.mp4Mobile else { return nil }
    let normalized = mp4.url.hasPrefix("//") ? "https:\(mp4.url)" : mp4.url
    guard let url = URL(string: normalized), url.scheme?.lowercased() == "https" else { return nil }
    return (url, MediaSize(width: mp4.width, height: mp4.height))
  }
}

struct StreamableAPIFiles: Codable {
  let mp4: StreamableAPIFile?
  let mp4Mobile: StreamableAPIFile?

  enum CodingKeys: String, CodingKey {
    case mp4
    case mp4Mobile = "mp4-mobile"
  }
}

struct StreamableAPIFile: Codable {
  let url: String
  let width: Int
  let height: Int
}
