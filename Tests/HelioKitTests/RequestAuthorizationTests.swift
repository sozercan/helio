import Alamofire
import Foundation
import Synchronization
import Testing
@testable import HelioKit

struct RequestAuthorizationTests {
  private func account(_ name: String) -> RedditCredential {
    RedditCredential(apiAppID: "placeholder-client-id", accessToken: "placeholder-\(name)-access-token", refreshToken: "placeholder-\(name)-grant", expiration: 3600, lastRefresh: Date())
  }

  @Test func aRetryUsesTheSameAccount() async {
    let first = account("first")
    let headers = Mutex<[String?]>([])
    let api = RedditAPI()
    let result: Result<String, AFError> = await api._doRequest(account: first) { requestHeaders in
      let count = headers.withLock { values in
        values.append(requestHeaders["Authorization"])
        return values.count
      }
      if count == 1 {
        return .failure(.responseValidationFailed(reason: .unacceptableStatusCode(code: 503)))
      }
      return .success("ok")
    }
    #expect((try? result.get()) == "ok")
    let observed1 = headers.withLock { $0 }
    #expect(observed1 == ["Bearer placeholder-first-access-token", "Bearer placeholder-first-access-token"])
  }

  @Test func publicRequestsDoNotSendAnAccount() async {
    let requests = Mutex(0)
    let api = RedditAPI()
    let result: Result<String, AFError> = await api._doRequest(account: nil) { headers in
      #expect(headers["Authorization"] == nil)
      requests.withLock { $0 += 1 }
      return .success("ok")
    }
    #expect((try? result.get()) == "ok")
    let observed5 = requests.withLock { $0 }
    #expect(observed5 == 1)
  }

  private actor Gate {
    private var started = false
    private var continuation: CheckedContinuation<Void, Never>?
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func hold() async {
      if started {
        return
      }
      started = true
      await withCheckedContinuation { continuation in
        self.continuation = continuation
        waiters.forEach { $0.resume() }
        waiters = []
      }
    }

    func waitUntilStarted() async {
      if started {
        return
      }
      await withCheckedContinuation { waiters.append($0) }
    }

    func release() {
      continuation?.resume()
    }
  }

  @Test func cancellationBeforeHeadersPreventsRequestDispatch() async {
    let gate = Gate()
    let credential = account("first")
    let requests = Mutex(0)
    let api = RedditAPI()
    let task = Task {
      await gate.hold()
      let result: Result<String, AFError> = await api._doRequest(account: credential) { _ in
        requests.withLock { $0 += 1 }
        return .success("unexpected")
      }
      return result
    }
    await gate.waitUntilStarted()
    task.cancel()
    await gate.release()
    _ = await task.value
    let observed6 = requests.withLock { $0 }
    #expect(observed6 == 0)
  }

  @Test func cancellationDoesNotRetryACompletedFailure() async {
    let gate = Gate()
    let credential = account("first")
    let requests = Mutex(0)
    let api = RedditAPI()
    let task = Task {
      let result: Result<String, AFError> = await api._doRequest(account: credential) { _ in
        requests.withLock { $0 += 1 }
        await gate.hold()
        return .failure(.responseValidationFailed(reason: .unacceptableStatusCode(code: 503)))
      }
      return result
    }
    await gate.waitUntilStarted()
    task.cancel()
    await gate.release()
    _ = await task.value
    let observed7 = requests.withLock { $0 }
    #expect(observed7 == 1)
  }
}
