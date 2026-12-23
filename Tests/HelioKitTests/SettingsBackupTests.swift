import CoreData
import Defaults
import Foundation
import Testing
@testable import HelioKit

@MainActor
struct SettingsBackupTests {
  private func withStore(_ body: (UserDefaults, UserCollectionsStore) throws -> Void) throws {
    let suite = "helio.settings.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    let directory = FileManager.default.temporaryDirectory.appending(path: suite)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: directory)
    }
    try body(defaults, UserCollectionsStore(directory: directory, userDefaults: defaults))
  }

  @Test func roundTripSkipsAccountHistoryAndSessionData() throws {
    try withStore { defaults, collections in
      let dark = Defaults.Key<DarkBackground>(Defaults.Keys.darkBackground.name, default: .dim, suite: defaults)
      let feeds = Defaults.Key<SubredditFeedDefSettings>(Defaults.Keys.SubredditFeedDefSettings.name, default: .init(), suite: defaults)
      let behavior = Defaults.Key<BehaviorDefSettings>(Defaults.Keys.BehaviorDefSettings.name, default: .init(), suite: defaults)
      Defaults[dark] = .pureBlack
      Defaults[feeds].layouts[.subreddit("example")] = .canvas
      Defaults[behavior].haptics = false
      Defaults[behavior].openLinksInDefaultBrowser = true
      defaults.set(Data("sample".utf8), forKey: "Helio.ReadingSessionSnapshots.v1")
      defaults.set(Data("sample".utf8), forKey: "Helio.WindowReadingSessions.v1")
      defaults.set(["private"], forKey: "searchHistory")
      defaults.set("private", forKey: Defaults.Keys.GeneralDefSettings.name)
      #expect(collections.importEntries(from: ["filteredSubreddits": ["example"]]))
      let backup = try SettingsBackup(defaults: defaults, collections: collections)
      let json = try #require(try JSONSerialization.jsonObject(with: backup.data) as? [String: Any])
      let settings = try #require(json["settings"] as? [String: Any])
      #expect(settings["Helio.ReadingSessionSnapshots.v1"] == nil)
      #expect(settings["Helio.WindowReadingSessions.v1"] == nil)
      #expect(settings["searchHistory"] == nil)
      #expect(settings[Defaults.Keys.GeneralDefSettings.name] == nil)
      Defaults[dark] = .dim
      Defaults[feeds] = SubredditFeedDefSettings()
      Defaults[behavior] = BehaviorDefSettings()
      collections.resetAll()
      try SettingsBackup.restore(backup.data, defaults: defaults, collections: collections)
      #expect(Defaults[dark] == .pureBlack)
      #expect(Defaults[feeds].layouts[.subreddit("Example")] == .canvas)
      #expect(!Defaults[behavior].haptics)
      #expect(Defaults[behavior].openLinksInDefaultBrowser)
      #expect(collections.filteredSubreddits == ["example"])
    }
  }

  @Test func anOlderBackupKeepsItsPerSubredditSettings() throws {
    try withStore { defaults, collections in
      let old = #"{"compactPerSubreddit":{"apple":true,"t5_known":false,"t5_unknown":true,"home":true},"blurNSFWPerSubreddit":{"Apple":false},"perSubredditSort":true,"subredditSorts":{"r/home":{"new":{}}}}"#
      let key = Defaults.Key<SubredditFeedDefSettings>(Defaults.Keys.SubredditFeedDefSettings.name, default: .init(), suite: defaults)
      let backup: [String: Any] = ["helioSettingsVersion": 1, "settings": [key.name: old, "canvasSubreddits": ["example", "helioDiscover"]]]
      try SettingsBackup.restore(JSONSerialization.data(withJSONObject: backup), defaults: defaults, collections: collections, subredditNames: { ["t5_known": "Known"] })
      #expect(defaults.object(forKey: "canvasSubreddits") == nil)
      let settings = Defaults[key]
      #expect(settings.layouts[.subreddit("example")] == .canvas)
      #expect(settings.layouts[.subreddit("Apple")] == .compact)
      #expect(settings.layouts[.home] == .compact)
      #expect(settings.blurNSFWPerSubreddit[.subreddit("apple")] == false)
      #expect(settings.initialSort(for: .subreddit("home")) == .new)
      #expect(settings.layouts[.subreddit("known")] == .large)
      #expect(settings.hasSubredditIDs)
      var learned = settings
      learned.replaceSubredditIDs(["t5_unknown": "Found", "t5_apple": "Fruit", "t5_example": "Sample"], overwriting: false)
      #expect(learned.layouts[.subreddit("found")] == .compact)
      #expect(learned.layouts[.subreddit("apple")] == .compact)
      #expect(learned.layouts[.subreddit("fruit")] == .compact)
      #expect(!learned.hasSubredditIDs)
    }
  }

  @Test(arguments: ["t5_placeholder", "a1b2c", "abcde"]) func aBlurChoiceStoredByIDAppliesBeforeItsNameIsKnown(id: String) throws {
    let settings = try JSONDecoder().decode(SubredditFeedDefSettings.self, from: Data(#"{"blurNSFWPerSubreddit":{"\#(id)":true}}"#.utf8))
    var data = PostData.fixture(id: "a")
    data.over_18 = true
    #expect(!settings.blursNSFW(for: data, globalDefault: false))
    data.subreddit_id = id
    #expect(settings.blursNSFW(for: data, globalDefault: false))
    var crosspost = PostData.fixture(id: "b")
    crosspost.crosspost_parent_list = [data]
    #expect(settings.blursNSFW(for: crosspost, globalDefault: false))
  }

  @Test(arguments: [9.99, 10, 110, 110.01, 1e100], [false, true])
  func validatesMediaHeightBeforeApplyingAnyChanges(height: Double, legacy: Bool) throws {
    try withStore { defaults, collections in
      let key = Defaults.Key<PostLinkDefSettings>(Defaults.Keys.PostLinkDefSettings.name, default: .init(), suite: defaults)
      Defaults[key].maxMediaHeightScreenPercentage = .percent(80)
      let posts = PostLinkDefSettings(maxMediaHeightScreenPercentage: .percent(height))
      let encoded = try #require(try String(bytes: JSONEncoder().encode(posts), encoding: .utf8))
      let settings: [String: Any] = [key.name: encoded, "filteredSubreddits": ["example"]]
      let payload: [String: Any] = legacy ? settings : ["helioSettingsVersion": 1, "settings": settings]
      let data = try JSONSerialization.data(withJSONObject: payload)
      if height == 10 || height == 110 {
        try SettingsBackup.restore(data, defaults: defaults, collections: collections)
        #expect(Defaults[key].maxMediaHeightScreenPercentage == (height == 110 ? .original : .percent(height)))
        #expect(collections.filteredSubreddits == ["example"])
      } else {
        #expect(throws: CocoaError(.fileReadCorruptFile)) { try SettingsBackup.restore(data, defaults: defaults, collections: collections) }
        #expect(Defaults[key].maxMediaHeightScreenPercentage == .percent(80))
        #expect(collections.filteredSubreddits.isEmpty)
      }
    }
  }

  @Test func mediaHeightKeepsItsStoredNumber() throws {
    func stored(_ settings: PostLinkDefSettings) throws -> [String: Any] {
      try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(settings)) as? [String: Any])
    }
    func load(_ height: Double) throws -> PostLinkDefSettings {
      var json = try stored(PostLinkDefSettings())
      json["maxMediaHeightScreenPercentage"] = height
      return try JSONDecoder().decode(PostLinkDefSettings.self, from: JSONSerialization.data(withJSONObject: json))
    }
    #expect(try load(110).maxMediaHeightScreenPercentage == .original)
    #expect(try load(70).maxMediaHeightScreenPercentage == .percent(70))
    #expect(try stored(load(110))["maxMediaHeightScreenPercentage"] as? Double == 110)
    #expect(try stored(load(70))["maxMediaHeightScreenPercentage"] as? Double == 70)

    var broken = try load(1e100)
    #expect(broken.maxMediaHeightScreenPercentage.sliderValue == 100)
    broken.maxMediaHeightScreenPercentage.sliderValue = 110
    #expect(broken.maxMediaHeightScreenPercentage == .original)
    #expect(broken.maxMediaHeightScreenPercentage.sliderValue == 110)
  }

  @Test func validatesAllSettingsAndCollectionsBeforeWriting() throws {
    try withStore { defaults, collections in
      let name = Defaults.Keys.contentTextSizeAdjustment.name
      defaults.set(2, forKey: name)
      for malformed: [String: Any] in [
        ["helioSettingsVersion": 2, "settings": [name: 1]],
        ["filteredSubreddits": ["example"], name: 6],
        ["VideoDefSettings": "{}", name: 1],
        ["filteredSubreddits": ["example"], "likedButNotSubbed": ["bad"], name: 1],
        ["arbitrary": "value"],
      ] {
        let data = try JSONSerialization.data(withJSONObject: malformed)
        #expect(throws: (any Error).self) { try SettingsBackup.restore(data, defaults: defaults, collections: collections) }
        #expect(defaults.integer(forKey: name) == 2)
        #expect(collections.filteredSubreddits.isEmpty)
      }
      let legacy: [String: Any] = [name: 1, "Defaults_filteredSubreddits": ["legacy"], "arbitrary": "ignore"]
      try SettingsBackup.restore(JSONSerialization.data(withJSONObject: legacy), defaults: defaults, collections: collections)
      #expect(defaults.integer(forKey: name) == 1)
      #expect(collections.filteredSubreddits == ["legacy"])
      #expect(defaults.object(forKey: "arbitrary") == nil)
    }
  }
}

@MainActor
struct DraftAndCacheTests {
  @Test(arguments: [NSInMemoryStoreType, NSSQLiteStoreType])
  func cacheCleanupPreservesUserData(storeType: String) throws {
    let names = ["PostDraft", "ReplyDraft", "SeenPost", "CollapsedComment", "CachedFilter", "CachedSub", "CachedMulti"]
    let model = NSManagedObjectModel()
    model.entities = names.map { name in
      let entity = NSEntityDescription()
      entity.name = name
      entity.managedObjectClassName = NSStringFromClass(NSManagedObject.self)
      let value = NSAttributeDescription()
      value.name = "marker"
      value.attributeType = .stringAttributeType
      entity.properties = [value]
      return entity
    }
    let container = NSPersistentContainer(name: "Test", managedObjectModel: model)
    let url = storeType == NSSQLiteStoreType ? URL(fileURLWithPath: "/dev/null") : nil
    try container.persistentStoreCoordinator.addPersistentStore(ofType: storeType, configurationName: nil, at: url)
    let context = container.viewContext
    for name in names {
      NSEntityDescription.insertNewObject(forEntityName: name, into: context).setValue("test", forKey: "marker")
    }
    try context.save()
    clearCachedEntities(container: container)
    let remaining = try names.filter {
      try context.count(for: NSFetchRequest<NSFetchRequestResult>(entityName: $0)) > 0
    }
    #expect(remaining == ["PostDraft", "ReplyDraft", "SeenPost", "CollapsedComment"])
  }

  @Test func sqliteFindsPostDraftsAcrossSubredditCapitalizationWithinTheirScope() throws {
    let entity = NSEntityDescription()
    entity.name = "PostDraft"
    entity.managedObjectClassName = NSStringFromClass(NSManagedObject.self)
    let name = NSAttributeDescription()
    name.name = "subredditName"
    name.attributeType = .stringAttributeType
    entity.properties = [name]
    let model = NSManagedObjectModel()
    model.entities = [entity]
    let container = NSPersistentContainer(name: "Test", managedObjectModel: model)
    try container.persistentStoreCoordinator.addPersistentStore(ofType: NSSQLiteStoreType, configurationName: nil, at: URL(fileURLWithPath: "/dev/null"))
    let context = container.viewContext
    var credential = RedditCredential(apiAppID: "example", refreshToken: "placeholder", userName: "example")
    let author = try #require(ScreenAccount(credential))
    credential = credential.withID(UUID())
    let other = try #require(ScreenAccount(credential))
    let keys = author.draftKeys(for: "ExampleSub")
    for key in keys + other.draftKeys(for: "ExampleSub") + ["ExampleSub"] {
      NSManagedObject(entity: entity, insertInto: context).setValue(key, forKey: "subredditName")
    }
    try context.save()
    context.reset()
    let request = NSFetchRequest<NSManagedObject>(entityName: "PostDraft")
    func matches(legacy: Bool) throws -> Set<String> {
      request.predicate = SubmitPostSheet.draftPredicate(for: "examplesub", account: author, legacy: legacy)
      return try Set(context.fetch(request).compactMap { $0.value(forKey: "subredditName") as? String })
    }
    #expect(try matches(legacy: false) == Set(keys))
    #expect(try matches(legacy: true) == ["ExampleSub"])
  }

  @Test func draftKeysSeparateAccountsAndSurviveProfileLoading() throws {
    var first = RedditCredential(apiAppID: "example", refreshToken: "placeholder")
    let anonymous = try #require(ScreenAccount(first))
    first.user = .init(name: "example")
    let author = try #require(ScreenAccount(first))
    var other = first
    other = other.withID(UUID())
    let otherAccount = try #require(ScreenAccount(other))
    var replaced = first
    replaced.user = .init(name: "another")
    replaced.replaceGrant("different-placeholder")
    let replacement = try #require(ScreenAccount(replaced))
    for destination in ["example", "t3_example", "t1_example", "edit:t1_example"] {
      let keys = Set(author.draftKeys(for: destination))
      #expect(!keys.contains(destination))
      #expect(!keys.isDisjoint(with: anonymous.draftKeys(for: destination)))
      #expect(keys.isDisjoint(with: otherAccount.draftKeys(for: destination)))
      #expect(keys.isDisjoint(with: replacement.draftKeys(for: destination)))
    }
    #expect(ScreenAccount(nil) == nil)
  }
}
