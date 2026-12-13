import Defaults
import Testing
@testable import HelioKit

struct ResetPreferencesTests {
  @Test func resetLeavesWhatTheUserMade() {
    let names = Set(Defaults.Keys.resettablePreferences.map(\.name))
    for kept in [Defaults.Keys.GeneralDefSettings.name, Defaults.Keys.ThemesDefSettings.name, Defaults.Keys.userTags.name, Defaults.Keys.searchHistory.name, Defaults.Keys.postDraftOptions.name, Defaults.Keys.InboxNotificationDefSettings.name, Defaults.Keys.subsSyncedAt.name] {
      #expect(!names.contains(kept), "\(kept)")
    }
    #expect(names.contains(Defaults.Keys.BehaviorDefSettings.name))
    #expect(names.contains(Defaults.Keys.AppearanceDefSettings.name))
  }
}
