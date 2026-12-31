import Defaults
import Foundation
import Testing
@testable import HelioKit

@MainActor
struct SubredditFeedSettingsStorageTests {
  private typealias Key = Defaults.Key<SubredditFeedDefSettings>

  private func withKeys(_ count: Int = 1, _ body: ([Key]) throws -> Void) throws {
    let suites = (0 ..< count).map { _ in "helio.feedsettings.\(UUID().uuidString)" }
    defer { suites.forEach { UserDefaults.standard.removePersistentDomain(forName: $0) } }
    try body(suites.map { try Key(Defaults.Keys.SubredditFeedDefSettings.name, default: .init(), suite: #require(UserDefaults(suiteName: $0))) })
  }

  private func stored(_ key: Key) throws -> String {
    try #require(key.suite.string(forKey: key.name))
  }

  private static let forms = [
    #"{}"#,
    #"{"layouts":{"r/apple":"compact","r/a_b9":"canvas","home":"compact","popular":"large","r/popular":"canvas","r/a+b":"compact","r/all-apple":"compact"}}"#,
    #"{"layouts":{"Apple":"large","apple":"compact","r/Apple":"canvas","r/apple":"large","r/apple/":"compact"}}"#,
    #"{"blurNSFWPerSubreddit":{"abcde":true,"ABCDE":false,"a1b2c3d":true,"abcd":true,"abcdefgh":true,"t5_abcde":false}}"#,
    #"{"showHiddenPerSubreddit":{"r/":true,"r//":true,"r/ apple":true,"r/r/pear":true,"r/fig?x":true,"r/t5_abcde":true,"":true," ":true}}"#,
    #"{"subredditSorts":{"home":{"new":{}},"r/home":{"hot":{}},"/r/Plum/":{"new":{}},"r/café":{"new":{}}},"perSubredditSort":true}"#,
    #"{"compactPerSubreddit":{"apple":true,"t5_known":false,"home":true}}"#,
  ]

  @Test func everyStoredFormReadsAsItDecodes() throws {
    try withKeys { keys in
      for form in Self.forms + Self.forms.reversed() {
        keys[0].suite.set(form, forKey: keys[0].name)
        let decoded = try JSONDecoder().decode(SubredditFeedDefSettings.self, from: Data(form.utf8))
        #expect(Defaults[keys[0]] == decoded)
        #expect(Defaults[keys[0]] == decoded)
        #expect(try stored(keys[0]) == form)
      }
    }
  }

  @Test func savingWritesTheSameTextAsBefore() throws {
    try withKeys { keys in
      for form in Self.forms {
        keys[0].suite.set(form, forKey: keys[0].name)
        Defaults[keys[0]].chunkLoadSize = 40
        var expected = try JSONDecoder().decode(SubredditFeedDefSettings.self, from: Data(form.utf8))
        expected.chunkLoadSize = 40
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(try stored(keys[0]) == String(data: encoder.encode(expected), encoding: .utf8))
        #expect(Defaults[keys[0]] == expected)
      }
    }
  }

  @Test func aChangeMadeAnywhereIsReadNext() throws {
    try withKeys { keys in
      let key = keys[0], feed = Feed.subreddit("apple")
      Defaults[key].layouts[feed] = .compact
      let compact = try stored(key)
      #expect(Defaults[key].layouts[feed] == .compact)
      Defaults[key].layouts[feed] = .canvas
      #expect(Defaults[key].layouts[feed] == .canvas)
      key.suite.set(compact, forKey: key.name)
      #expect(Defaults[key].layouts[feed] == .compact)
      key.suite.set("not settings", forKey: key.name)
      #expect(Defaults[key] == SubredditFeedDefSettings())
      key.suite.set(compact, forKey: key.name)
      #expect(Defaults[key].layouts[feed] == .compact)
      key.suite.removeObject(forKey: key.name)
      #expect(Defaults[key] == SubredditFeedDefSettings())
    }
  }

  @Test(.timeLimit(.minutes(5))) func everyOpenScreenHearsAboutAChange() async throws {
    let suite = "helio.feedsettings.\(UUID().uuidString)"
    defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
    let key = try Key(Defaults.Keys.SubredditFeedDefSettings.name, default: .init(), suite: #require(UserDefaults(suiteName: suite)))
    var screens = (0 ..< 2).map { _ in Defaults.updates(key).makeAsyncIterator() }
    for index in screens.indices {
      #expect(await screens[index].next()?.chunkLoadSize == 25)
    }
    Defaults[key].chunkLoadSize = 40
    for index in screens.indices {
      #expect(await screens[index].next()?.chunkLoadSize == 40)
    }
    key.suite.set(#"{"chunkLoadSize":60}"#, forKey: key.name)
    for index in screens.indices {
      #expect(await screens[index].next()?.chunkLoadSize == 60)
    }
    #expect(Defaults[key].chunkLoadSize == 60)
  }

  @Test func separateStoresKeepTheirOwnSettings() throws {
    try withKeys(2) { keys in
      let feed = Feed.subreddit("apple")
      Defaults[keys[0]].layouts[feed] = .compact
      Defaults[keys[1]].layouts[feed] = .canvas
      for _ in 0 ..< 3 {
        #expect(Defaults[keys[0]].layouts[feed] == .compact)
        #expect(Defaults[keys[1]].layouts[feed] == .canvas)
      }
    }
  }

  @Test func readsFromManyTasksNeverMixSettings() async {
    let mixed = await withTaskGroup(of: Bool.self) { group in
      for index in 0 ..< 2000 {
        let size = 1 + index % 5
        group.addTask { @concurrent in
          SubredditFeedDefSettings.bridge.deserialize(#"{"chunkLoadSize":\#(size)}"#)?.chunkLoadSize != size
        }
      }
      return await group.contains(true)
    }
    #expect(!mixed)
  }
}
