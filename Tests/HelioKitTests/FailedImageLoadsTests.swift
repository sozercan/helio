import Foundation
import Nuke
import Synchronization
import Testing
@testable import HelioKit

struct FailedImageLoadsTests {
  private let url = URL(string: "https://i.example.com/missing.jpg")!

  @Test func waitsLongerAfterEachFailureAndClearsOnSuccess() {
    let clock = Mutex(Date(timeIntervalSince1970: 1000))
    let loads = FailedImageLoads(now: { clock.withLock { $0 } })
    #expect(!loads.isBackingOff(url))
    loads.failed(url, error: ImagePipeline.Error.dataIsEmpty)
    #expect(loads.isBackingOff(url))
    clock.withLock { $0 += 16 }
    #expect(!loads.isBackingOff(url))
    loads.failed(url, error: ImagePipeline.Error.dataIsEmpty)
    clock.withLock { $0 += 30 }
    #expect(loads.isBackingOff(url))
    clock.withLock { $0 += 31 }
    #expect(!loads.isBackingOff(url))
    loads.failed(url, error: ImagePipeline.Error.dataIsEmpty)
    loads.succeeded(url)
    #expect(!loads.isBackingOff(url))
  }

  @Test func ignoresCancelledLoads() {
    let loads = FailedImageLoads()
    loads.failed(url, error: ImagePipeline.Error.dataLoadingFailed(error: URLError(.cancelled)))
    #expect(!loads.isBackingOff(url))
  }
}
