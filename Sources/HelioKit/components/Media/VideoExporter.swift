import AVFoundation
import Foundation
import Photos

enum VideoExporter {
  struct ExportTracks: Equatable, Sendable {
    let videoURL: URL
    let audioURL: URL?
    let expectsAudio: Bool

    init(videoURL: URL, audioURL: URL?, expectsAudio: Bool = false) {
      self.videoURL = videoURL
      self.audioURL = audioURL
      self.expectsAudio = expectsAudio || audioURL != nil
    }
  }

  static func bestDASHTracks(fromDASHData data: Data, baseURL: URL) -> ExportTracks? {
    guard let tracks = RedditVideoPlaylistRecovery.bestExportTracks(fromDASHData: data, baseURL: baseURL) else {
      return nil
    }
    return ExportTracks(videoURL: tracks.videoURL, audioURL: tracks.audioURL, expectsAudio: tracks.expectsAudio)
  }

  static func exportToTemporaryMP4(
    url: URL,
    dashURL: URL?,
    fallbackURL: URL?,
    session: URLSession = .shared,
  ) async -> URL? {
    let shouldTryDASH = RedditVideoPlaylistRecovery.isRedditHLSPlaylist(url)
      || (dashURL != nil && url.host()?.lowercased() == "v.redd.it")
    if shouldTryDASH {
      var dashCandidates: [URL] = []
      if let dashURL {
        dashCandidates.append(dashURL)
      }
      if let derived = RedditVideoPlaylistRecovery.dashURL(for: url), !dashCandidates.contains(derived) {
        dashCandidates.append(derived)
      }
      var audioExportFailed = false
      for candidate in dashCandidates {
        let candidateBaseURL = candidate.deletingLastPathComponent()
        if let (data, response) = try? await session.data(from: candidate),
           let http = response as? HTTPURLResponse,
           (200 ... 299).contains(http.statusCode),
           let tracks = bestDASHTracks(fromDASHData: data, baseURL: candidateBaseURL)
        {
          if tracks.expectsAudio, tracks.audioURL == nil {
            audioExportFailed = true
            continue
          }
          if let muxed = await downloadAndMux(tracks: tracks, session: session) {
            return muxed
          }
          if tracks.expectsAudio {
            audioExportFailed = true
          }
        }
      }
      if audioExportFailed {
        return nil
      }
      if let fallbackURL {
        return await downloadDirectMP4(from: fallbackURL, session: session)
      }
      if !RedditVideoPlaylistRecovery.isRedditHLSPlaylist(url) {
        return await downloadDirectMP4(from: url, session: session)
      }
      return nil
    }
    return await downloadDirectMP4(from: url, session: session)
  }

  static func saveVideoToPhotos(
    url: URL,
    dashURL: URL?,
    fallbackURL: URL?,
    session: URLSession = .shared,
  ) async -> Bool {
    guard let fileURL = await exportToTemporaryMP4(url: url, dashURL: dashURL, fallbackURL: fallbackURL, session: session) else {
      return false
    }
    defer { try? FileManager.default.removeItem(at: fileURL) }
    guard !Task.isCancelled else { return false }
    do {
      try await PHPhotoLibrary.shared().performChanges {
        PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: fileURL)
      }
      return true
    } catch {
      return false
    }
  }

  private static func preferredVideoExtension(from remoteURL: URL, response: HTTPURLResponse) -> String {
    let urlExt = remoteURL.pathExtension.lowercased()
    if ["mp4", "mov", "m4v", "webm", "mpeg", "mpg", "avi", "mkv", "flv", "wmv"].contains(urlExt) {
      return urlExt
    }
    let contentType = response.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
    if contentType.contains("quicktime") {
      return "mov"
    }
    if contentType.contains("webm") {
      return "webm"
    }
    if contentType.contains("mpeg") {
      return "mpeg"
    }
    return "mp4"
  }

  private static func downloadDirectMP4(from remoteURL: URL, session: URLSession) async -> URL? {
    guard let (tempURL, response) = try? await session.download(from: remoteURL),
          let http = response as? HTTPURLResponse,
          (200 ... 299).contains(http.statusCode)
    else {
      return nil
    }
    let ext = preferredVideoExtension(from: remoteURL, response: http)
    let destination = FileManager.default.temporaryDirectory
      .appendingPathComponent("helio-video-\(UUID().uuidString).\(ext)")
    do {
      try FileManager.default.moveItem(at: tempURL, to: destination)
      return destination
    } catch {
      try? FileManager.default.removeItem(at: tempURL)
      return nil
    }
  }

  private static func downloadAndMux(tracks: ExportTracks, session: URLSession) async -> URL? {
    guard let videoFile = await downloadDirectMP4(from: tracks.videoURL, session: session) else {
      return nil
    }
    guard let audioRemoteURL = tracks.audioURL else {
      return videoFile
    }
    guard let audioFile = await downloadDirectMP4(from: audioRemoteURL, session: session) else {
      try? FileManager.default.removeItem(at: videoFile)
      return nil
    }
    defer {
      try? FileManager.default.removeItem(at: videoFile)
      try? FileManager.default.removeItem(at: audioFile)
    }

    let composition = AVMutableComposition()
    let videoAsset = AVURLAsset(url: videoFile)
    let audioAsset = AVURLAsset(url: audioFile)
    guard let sourceVideo = try? await videoAsset.loadTracks(withMediaType: .video).first,
          let videoDuration = try? await videoAsset.load(.duration),
          let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
    else {
      return nil
    }
    let range = CMTimeRange(start: .zero, duration: videoDuration)
    do {
      try compVideo.insertTimeRange(range, of: sourceVideo, at: .zero)
      if let transform = try? await sourceVideo.load(.preferredTransform) {
        compVideo.preferredTransform = transform
      }
      guard let sourceAudio = try? await audioAsset.loadTracks(withMediaType: .audio).first,
            let audioDuration = try? await audioAsset.load(.duration),
            let compAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
      else {
        return nil
      }
      let audioRange = CMTimeRange(start: .zero, duration: min(videoDuration, audioDuration))
      try compAudio.insertTimeRange(audioRange, of: sourceAudio, at: .zero)
    } catch {
      return nil
    }

    let outputURL = FileManager.default.temporaryDirectory
      .appendingPathComponent("helio-video-\(UUID().uuidString).mp4")
    guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
      return nil
    }
    do {
      try await exporter.export(to: outputURL, as: .mp4)
      return outputURL
    } catch {
      try? FileManager.default.removeItem(at: outputURL)
      return nil
    }
  }
}
