import Foundation
import Nuke
import Synchronization
import Testing
import UIKit
@testable import HelioKit

struct OriginalImageDataCachingTests {
  private let url = URL(string: "https://preview.redd.it/photo.jpg?width=1080&s=placeholder")!

  @Test func findsADownloadAtAnotherSizeAfterARelaunch() async throws {
    let disk = try Disk()
    defer { disk.delete() }
    let large = try await disk.launch().image(for: sized(200))
    #expect(large.cgImage?.width == 200)
    disk.cache.flush()

    let relaunched = disk.launch()
    for width in [200, 60, 390] {
      let image = try await relaunched.image(for: sized(width))
      #expect(image.cgImage?.width == width)
    }
    #expect(try await relaunched.image(for: ImageRequest(url: url)).cgImage?.width == 400)
    #expect(disk.loader.requests == [url])
    #expect(try disk.files() == [disk.loader.body])
  }

  @Test func differentSizesDownloadOnceAndStayApartInMemory() async throws {
    let disk = try Disk()
    defer { disk.delete() }
    let pipeline = disk.launch()
    async let small = pipeline.image(for: sized(60))
    async let large = pipeline.image(for: sized(200))
    #expect(try await [small, large].map(\.cgImage?.width) == [60, 200])
    #expect(disk.loader.requests == [url])
    #expect(pipeline.cache[sized(60)]?.image.cgImage?.width == 60)
    #expect(pipeline.cache[sized(200)]?.image.cgImage?.width == 200)
    #expect(pipeline.cache[ImageRequest(url: url)] == nil)
  }

  @Test(arguments: [ImagePipeline.DataCachePolicy.storeOriginalData, .automatic, .storeAll, .storeEncodedImages])
  func neverSavesASmallerCopyAsTheOriginal(policy: ImagePipeline.DataCachePolicy) async throws {
    let disk = try Disk()
    defer { disk.delete() }
    let pipeline = disk.launch(policy: policy)
    disk.cache.storeData(disk.loader.body, for: url.absoluteString)
    var request = sized(60)
    request.processors = []
    let small = try await pipeline.image(for: request)
    pipeline.cache.storeCachedImage(ImageContainer(image: small), for: request)
    disk.cache.flush()
    #expect(try disk.files() == [disk.loader.body])

    pipeline.cache.removeAll()
    disk.cache.flush()
    _ = try await pipeline.image(for: request)
    disk.cache.flush()
    #expect(try disk.files() == (policy == .storeEncodedImages ? [] : [disk.loader.body]))
  }

  @Test(arguments: ["photo.jpg", "photo.png"], ["cut in half", "last byte missing", "only two bytes", "empty", "web page"])
  func downloadsADamagedPhotoAgain(name: String, damage: String) async throws {
    let disk = try Disk(png: name.hasSuffix("png"))
    defer { disk.delete() }
    let damaged = switch damage {
    case "cut in half": disk.loader.body.prefix(disk.loader.body.count / 2)
    case "last byte missing": disk.loader.body.dropLast()
    case "only two bytes": disk.loader.body.prefix(2)
    case "empty": Data()
    default: Data("<html></html>".utf8)
    }
    disk.cache.storeData(damaged, for: url.absoluteString)
    disk.cache.flush()

    let pipeline = disk.launch()
    var lookup = sized(200)
    lookup.processors = []
    #expect(pipeline.cache.containsData(for: lookup) == (pipeline.cache.cachedData(for: lookup) != nil))
    #expect(pipeline.cache.containsData(for: lookup) == ["empty", "web page"].contains(damage))

    #expect(try await pipeline.image(for: sized(200)).cgImage?.width == 200)
    #expect(pipeline.cache.containsData(for: lookup))
    #expect(disk.loader.requests == [url])
    disk.cache.flush()
    #expect(try disk.files() == [disk.loader.body])
    _ = try await disk.launch().image(for: sized(200))
    #expect(disk.loader.requests == [url])
  }

  @Test func keepsSignedAddressesAndCustomIDsApart() async throws {
    let disk = try Disk()
    defer { disk.delete() }
    let other = try #require(URL(string: "https://preview.redd.it/photo.jpg?width=1080&s=other"))
    let first = disk.launch()
    _ = try await first.image(for: sized(60))
    _ = try await first.image(for: sized(60, of: other))
    #expect(disk.loader.requests == [url, other])

    var named = sized(60)
    named.userInfo[.imageIdKey] = "photo"
    _ = try await disk.launch().image(for: named)
    var renamed = sized(200, of: other)
    renamed.userInfo[.imageIdKey] = "photo"
    _ = try await disk.launch().image(for: renamed)
    #expect(disk.loader.requests == [url, other, url])
  }

  @Test func respectsRequestsThatSkipTheDisk() async throws {
    let disk = try Disk()
    defer { disk.delete() }
    var unsaved = sized(60)
    unsaved.options = .disableDiskCacheWrites
    _ = try await disk.launch().image(for: unsaved)
    disk.cache.flush()
    #expect(try disk.files().isEmpty)

    _ = try await disk.launch().image(for: sized(60))
    var fresh = sized(60)
    fresh.options = .disableDiskCacheReads
    _ = try await disk.launch().image(for: fresh)
    #expect(disk.loader.requests.count == 3)
  }

  @Test func clearingDropsAPhotoThatIsStillWaitingToBeSaved() async throws {
    let disk = try Disk()
    defer { disk.delete() }
    let pipeline = disk.launch()
    _ = try await pipeline.image(for: sized(200))
    #expect(disk.cache.containsData(for: url.absoluteString))

    pipeline.clearCaches()
    #expect(try disk.files().isEmpty)
    disk.cache.flush()
    #expect(try disk.files().isEmpty)

    _ = try await pipeline.image(for: sized(200))
    #expect(disk.loader.requests == [url, url])
  }

  @MainActor @Test func aFullscreenPhotoIsReadFromDiskAgainInsteadOfStayingInMemory() async throws {
    let disk = try Disk()
    defer { disk.delete() }
    let pipeline = disk.launch()
    let feedPhoto = sized(200)
    _ = try await pipeline.image(for: feedPhoto)

    let fullscreen = URLImage(url: url, keepsInMemory: false).originalRequest
    for _ in 1 ... 2 {
      #expect(try await pipeline.image(for: fullscreen).cgImage?.width == 400)
      #expect(pipeline.cache[fullscreen] == nil)
    }
    #expect(pipeline.cache[feedPhoto] != nil)
    #expect(disk.loader.requests == [url])
  }

  @MainActor @Test func otherImagesStayInMemory() async throws {
    let disk = try Disk()
    defer { disk.delete() }
    let pipeline = disk.launch()
    let request = URLImage(url: url).originalRequest
    _ = try await pipeline.image(for: request)
    #expect(pipeline.cache[request] != nil)
  }

  private func sized(_ width: Int, of url: URL? = nil) -> ImageRequest {
    let size = CGSize(width: width, height: 1_000_000)
    return ImageRequest(
      url: url ?? self.url,
      processors: [ImageProcessors.Resize(width: CGFloat(width), unit: .pixels, upscale: true)],
      userInfo: [.thumbnailKey: ImageRequest.ThumbnailOptions(size: size, unit: .pixels, contentMode: .aspectFit)],
    )
  }
}

private struct Disk {
  let cache: DataCache
  let loader: PhotoLoader

  init(png: Bool = false) throws {
    cache = try DataCache(name: "originals-\(UUID().uuidString)")
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 300), format: format)
    let draw: (UIGraphicsImageRendererContext) -> Void = { context in
      UIColor.orange.setFill()
      context.fill(CGRect(x: 0, y: 0, width: 200, height: 300))
    }
    loader = PhotoLoader(body: png ? renderer.pngData(actions: draw) : renderer.jpegData(withCompressionQuality: 0.8, actions: draw))
  }

  func launch(policy: ImagePipeline.DataCachePolicy = .storeOriginalData) -> ImagePipeline {
    ImagePipeline(delegate: OriginalImageDataCaching()) {
      $0.dataLoader = loader
      $0.dataCache = cache
      $0.dataCachePolicy = policy
      $0.imageCache = ImageCache()
    }
  }

  func files() throws -> [Data] {
    try FileManager.default.contentsOfDirectory(at: cache.path, includingPropertiesForKeys: nil, options: .skipsHiddenFiles).map { try Data(contentsOf: $0) }
  }

  func delete() {
    cache.flush()
    try? FileManager.default.removeItem(at: cache.path)
  }
}

private final class PhotoLoader: DataLoading {
  let body: Data
  private let requested = Mutex<[URL]>([])

  var requests: [URL] {
    requested.withLock(\.self)
  }

  init(body: Data) {
    self.body = body
  }

  func loadData(with request: URLRequest, didReceiveData: @escaping (Data, URLResponse) -> Void, completion: @escaping (Error?) -> Void) -> any Cancellable {
    if let url = request.url {
      requested.withLock { $0.append(url) }
      didReceiveData(body, URLResponse(url: url, mimeType: nil, expectedContentLength: body.count, textEncodingName: nil))
    }
    completion(nil)
    return Loaded()
  }

  private final class Loaded: Cancellable {
    func cancel() {}
  }
}
