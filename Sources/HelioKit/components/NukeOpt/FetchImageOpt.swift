import Combine
import Foundation
import Nuke
import NukeUI
import SwiftUI
import Synchronization

@MainActor @Observable
public final class FetchImageOpt: Identifiable, LazyImageStateOpt {
  public private(set) var result: Result<ImageResponse, Error>?

  public private(set) var imageContainer: ImageContainer?

  public private(set) var isLoading = false

  public var transaction = Transaction(animation: nil)

  private var _progress: Progress?

  @Observable
  public final class Progress {
    public internal(set) var completed: Int64 = 0

    public internal(set) var total: Int64 = 0
  }

  public var priority: ImageRequest.Priority? {
    didSet { priority.map { imageTask?.priority = $0 } }
  }

  public var pipeline: ImagePipeline = .shared

  public var processors: [any ImageProcessing] = []

  public var onStart: ((ImageTask) -> Void)?

  public var onCompletion: ((Result<ImageResponse, Error>) -> Void)?

  private var imageTask: ImageTask?
  private var lastResponse: ImageResponse?
  private var cancellable: AnyCancellable?

  public init() {}

  public func load(_ request: ImageRequest?) {
    assert(Thread.isMainThread, "Must be called from the main thread")

    reset()

    guard var request else {
      handle(result: .failure(ImagePipeline.Error.imageRequestMissing))
      return
    }

    if !processors.isEmpty, request.processors.isEmpty {
      request.processors = processors
    }
    if let priority {
      request.priority = priority
    }

    if let image = pipeline.cache[request] {
      if image.isPreview {
        imageContainer = image
      } else {
        let response = ImageResponse(container: image, request: request, cacheType: .memory)
        handle(result: .success(response))
        return
      }
    }

    let url = request.url
    if let url, FailedImageLoads.shared.isBackingOff(url) {
      handle(result: .failure(ImagePipeline.Error.dataMissingInCache))
      return
    }

    isLoading = true

    let task = pipeline.loadImage(
      with: request,
      progress: { [weak self] response, completed, total in
        guard let self else { return }
        if let response {
          withTransaction(self.transaction) {
            self.handle(preview: response)
          }
        } else {
          self._progress?.completed = completed
          self._progress?.total = total
        }
      },
      completion: { [weak self] result in
        if let url {
          switch result {
          case .success: FailedImageLoads.shared.succeeded(url)
          case let .failure(error): FailedImageLoads.shared.failed(url, error: error)
          }
        }
        guard let self else { return }
        withTransaction(self.transaction) {
          self.handle(result: result.mapError { $0 })
        }
      },
    )
    imageTask = task
    onStart?(task)
  }

  private func handle(preview: ImageResponse) {
    self.imageContainer = preview.container
  }

  private func handle(result: Result<ImageResponse, Error>) {
    isLoading = false
    imageTask = nil

    if case let .success(response) = result {
      self.imageContainer = response.container
    }
    self.result = result
    self.onCompletion?(result)
  }

  public func cancel() {
    imageTask?.cancel()
    imageTask = nil

    cancellable = nil
  }

  public func reset() {
    cancel()

    if isLoading {
      isLoading = false
    }
    if imageContainer != nil {
      imageContainer = nil
    }
    if result != nil {
      result = nil
    }
    if _progress != nil {
      _progress = nil
    }
    lastResponse = nil
  }
}

final class FailedImageLoads: Sendable {
  static let shared = FailedImageLoads()

  private struct Entry {
    var failures: Int
    var retryAt: Date
  }

  private static let delays: [TimeInterval] = [15, 60, 300]
  private let entries = Mutex<[URL: Entry]>([:])
  private let now: @Sendable () -> Date

  init(now: @escaping @Sendable () -> Date = Date.init) {
    self.now = now
  }

  func isBackingOff(_ url: URL) -> Bool {
    let now = now()
    return entries.withLock { $0[url].map { now < $0.retryAt } ?? false }
  }

  func failed(_ url: URL, error: Error) {
    if let loading = (error as? ImagePipeline.Error)?.dataLoadingError as? URLError, loading.code == .cancelled {
      return
    }
    let now = now()
    entries.withLock { entries in
      if entries.count > 500 {
        entries = entries.filter { now < $0.value.retryAt }
      }
      let failures = (entries[url]?.failures ?? 0) + 1
      let delay = Self.delays[min(failures, Self.delays.count) - 1]
      entries[url] = Entry(failures: failures, retryAt: now.addingTimeInterval(delay))
    }
  }

  func succeeded(_ url: URL) {
    _ = entries.withLock { $0.removeValue(forKey: url) }
  }
}
