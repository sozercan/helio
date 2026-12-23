import Defaults

struct BehaviorDefSettings: Equatable, Hashable, Codable, Defaults.Serializable {
  var openLinksInDefaultBrowser: Bool = false
  var openYoutubeApp: Bool = false
  var enableSwipeAnywhere: Bool = false
  var preferenceDefaultFeed: Feed?
  var doLiveText: Bool = true
  var restoreReadingSession: Bool = false
  var haptics: Bool = true

  enum CodingKeys: String, CodingKey {
    case openLinksInDefaultBrowser
    case openYoutubeApp
    case enableSwipeAnywhere
    case preferenceDefaultFeed
    case doLiveText
    case restoreReadingSession
    case haptics
  }

  init(
    openLinksInDefaultBrowser: Bool = false,
    openYoutubeApp: Bool = false,
    enableSwipeAnywhere: Bool = false,
    preferenceDefaultFeed: Feed? = nil,
    doLiveText: Bool = true,
    restoreReadingSession: Bool = false,
    haptics: Bool = true,
  ) {
    self.openLinksInDefaultBrowser = openLinksInDefaultBrowser
    self.openYoutubeApp = openYoutubeApp
    self.enableSwipeAnywhere = enableSwipeAnywhere
    self.preferenceDefaultFeed = preferenceDefaultFeed
    self.doLiveText = doLiveText
    self.restoreReadingSession = restoreReadingSession
    self.haptics = haptics
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    openLinksInDefaultBrowser = try container.decodeIfPresent(Bool.self, forKey: .openLinksInDefaultBrowser) ?? false
    openYoutubeApp = try container.decodeIfPresent(Bool.self, forKey: .openYoutubeApp) ?? false
    enableSwipeAnywhere = try container.decodeIfPresent(Bool.self, forKey: .enableSwipeAnywhere) ?? false
    let launchFeed = try container.decodeIfPresent(String.self, forKey: .preferenceDefaultFeed) ?? "subList"
    preferenceDefaultFeed = launchFeed == "subList" ? nil : Feed(key: launchFeed) ?? Feed(named: launchFeed)
    doLiveText = try container.decodeIfPresent(Bool.self, forKey: .doLiveText) ?? true
    restoreReadingSession = try container.decodeIfPresent(Bool.self, forKey: .restoreReadingSession) ?? false
    haptics = try container.decodeIfPresent(Bool.self, forKey: .haptics) ?? true
  }
}
