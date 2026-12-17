import Defaults
import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct SettingsBackup: FileDocument {
  static let readableContentTypes = [UTType.json]
  let data: Data

  init(defaults: UserDefaults = .standard, collections: UserCollectionsStore = .shared) throws {
    let keys = Defaults.Keys.resettablePreferences + [Defaults.Keys.ThemesDefSettings]
    var settings = collections.exportEntries()
    for key in keys {
      settings[key.name] = defaults.object(forKey: key.name)
    }
    guard settings["filteredSubreddits"] != nil, settings["likedButNotSubbed"] != nil,
          JSONSerialization.isValidJSONObject(settings) else { throw CocoaError(.fileWriteUnknown) }
    data = try JSONSerialization.data(withJSONObject: ["helioSettingsVersion": 1, "settings": settings], options: [.prettyPrinted, .sortedKeys])
  }

  init(configuration: ReadConfiguration) throws {
    guard let contents = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
    data = contents
  }

  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: data)
  }

  static func restore(_ data: Data, defaults: UserDefaults = .standard, collections: UserCollectionsStore = .shared) throws {
    let invalid = CocoaError(.fileReadCorruptFile)
    guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw invalid }
    let settings: [String: Any]
    if let version = root["helioSettingsVersion"] {
      guard version as? Int == 1, let nested = root["settings"] as? [String: Any] else { throw invalid }
      settings = nested
    } else {
      settings = root
    }

    var validated = [String: Any]()
    func check<Value: Codable & Defaults.Serializable>(_ key: Defaults.Key<Value>) throws -> Value? {
      guard let raw = settings[key.name] else { return nil }
      guard let string = raw as? String else { throw invalid }
      let value = try JSONDecoder().decode(Value.self, from: Data(string.utf8))
      validated[key.name] = string
      return value
    }

    if let posts = try check(.PostLinkDefSettings), !PostLinkDefSettings.mediaHeightRange.contains(posts.maxMediaHeightScreenPercentage) {
      throw invalid
    }
    _ = try check(.VideoDefSettings)
    _ = try check(.AppearanceDefSettings)
    _ = try check(.CommentLinkDefSettings)
    _ = try check(.CommentsSectionDefSettings)
    _ = try check(.PostPageDefSettings)
    _ = try check(.darkBackground)
    _ = try check(.ContentFilterDefSettings)
    _ = try check(.ThemesDefSettings)
    if let feed = try check(.SubredditFeedDefSettings), !(1 ... 100).contains(feed.chunkLoadSize) {
      throw invalid
    }
    if var behavior = try check(.BehaviorDefSettings) {
      let key = Defaults.Keys.BehaviorDefSettings.name
      let current = defaults.string(forKey: key).flatMap { try? JSONDecoder().decode(BehaviorDefSettings.self, from: Data($0.utf8)) }
      behavior.iCloudSyncCredentials = (current ?? BehaviorDefSettings()).iCloudSyncCredentials
      guard let encoded = try String(bytes: JSONEncoder().encode(behavior), encoding: .utf8) else { throw invalid }
      validated[key] = encoded
    }
    let size = Defaults.Keys.contentTextSizeAdjustment.name
    if let raw = settings[size] {
      guard let value = raw as? Int, ContentTextScale.adjustmentRange.contains(value) else { throw invalid }
      validated[size] = value
    }
    let canvas = Defaults.Keys.canvasSubreddits.name
    if let raw = settings[canvas] {
      guard let names = raw as? [String] else { throw invalid }
      validated[canvas] = names
    }

    guard !validated.isEmpty || UserCollectionsStore.containsCollections(settings),
          UserCollectionsStore.validBackupEntries(settings) else { throw invalid }
    guard collections.importEntries(from: settings) else { throw CocoaError(.fileWriteUnknown) }
    for (key, value) in validated {
      defaults.set(value, forKey: key)
    }
  }
}
