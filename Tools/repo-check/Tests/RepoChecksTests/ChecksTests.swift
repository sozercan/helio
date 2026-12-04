import Foundation
import Testing
@testable import RepoChecks

struct ChecksTests {
  func plistData(_ object: Any) throws -> Data {
    try PropertyListSerialization.data(fromPropertyList: object, format: .xml, options: 0)
  }

  @Test func currentRepositoryPasses() throws {
    let repo = try Repo.current()
    for check in Repo.checks where !["commits", "baseline-ratchet"].contains(check.name) {
      #expect(check.run(repo) == [], "\(check.name)")
    }
  }

  @Test func rejectsUnlistedDependenciesAndProjectPackages() {
    let resolved = SourceFile("Package.resolved", #"{"pins":[{"identity":"nuke"},{"identity":"firebase-ios-sdk"}]}"#)
    let errors = checkDependencies(resolved: [resolved], pbxproj: "", allowed: ["nuke"])
    #expect(errors.count == 1)
    #expect(errors.first?.contains("firebase-ios-sdk") == true)
    #expect(checkDependencies(resolved: [], pbxproj: "isa = XCRemoteSwiftPackageReference;", allowed: []).count == 1)
  }

  @Test func rejectsRedditGraphQLAndUnknownHosts() {
    let source = SourceFile("Sources/A.swift", """
    let a = "https://oauth.reddit.com/api/v1/me"
    let b = "https://gql.reddit.com/"
    let c = "https://api.mixpanel.com/track"
    """)
    let errors = checkHosts(sources: [source], allowed: ["oauth.reddit.com"])
    #expect(errors.count == 2)
    #expect(errors.contains { $0.contains(":2:") && $0.contains("GraphQL") })
    #expect(errors.contains { $0.contains(":3:") && $0.contains("api.mixpanel.com") })
  }

  @Test func requiresUITestFilesInTheProject() {
    let project = "path = SmokeUITests.swift;"
    #expect(checkUITestsInProject(testFiles: ["App/HelioUITests/SmokeUITests.swift"], pbxproj: project).isEmpty)
    #expect(checkUITestsInProject(testFiles: ["App/HelioUITests/NewUITests.swift"], pbxproj: project).count == 1)
  }

  @Test func matchesDistFilesToTheExtensionResourcesPhase() {
    let project = """
    isa = PBXResourcesBuildPhase;
    files = (
      A /* Assets.xcassets in Resources */,
      B /* popup.4386a3af.css in Resources */,
    );
    };
    isa = PBXResourcesBuildPhase;
    files = (
      C /* manifest.json in Resources */,
      D /* icon-link.ea5c3354.svg in Resources */,
      E /* gone.deadbeef.js in Resources */,
    );
    };
    """
    let errors = checkExtensionDist(distEntries: ["manifest.json", "icon-link.ea5c3354.svg", "popup.4386a3af.css"], pbxproj: project)
    #expect(errors.count == 2)
    #expect(errors.contains { $0.contains("popup.4386a3af.css") && $0.contains("Resources phase") })
    #expect(errors.contains { $0.contains("gone.deadbeef.js") && $0.contains("isn't committed") })
    #expect(checkExtensionDist(distEntries: [], pbxproj: "").count == 1)
  }

  @Test func keepsMacUpdaterSelectorsInSync() {
    let plugin = """
    @objc(HelioMacUpdater)
    @objc public func start() -> Bool
    @objc public func observeCanCheckForUpdates(_ handler: @escaping (Bool) -> Void)
    @objc public var automaticallyChecksForUpdates: Bool
    """
    let caller = """
    NSSelectorFromString("start")
    NSSelectorFromString("observeCanCheckForUpdates:")
    for name in ["start", "checkForUpdates", "automaticallyChecksForUpdates"] where true {}
    """
    let errors = checkMacUpdater(plugin: plugin, caller: caller, pbxproj: "INFOPLIST_KEY_NSPrincipalClass = HelioMacUpdater;")
    #expect(errors.count == 1)
    #expect(errors.first?.contains("'checkForUpdates'") == true)
    #expect(checkMacUpdater(plugin: plugin, caller: "", pbxproj: "").count == 1)
  }

  @Test func pinsTheSparklePublicKey() throws {
    #expect(try checkSparkleKey(infoPlist: plistData(["SUPublicEDKey": sparklePublicKey])).isEmpty)
    #expect(try checkSparkleKey(infoPlist: plistData(["SUPublicEDKey": "AAAA"])).count == 1)
    #expect(checkSparkleKey(infoPlist: Data()).count == 1)
  }

  @Test func requiresDeclaredAssetsToExist() {
    let source = #"ImageResource(name: "loader", bundle: .main); ColorResource(name: "listBG", bundle: .main)"#
    #expect(checkAppAssets(source: source, catalogSets: ["loader", "listBG"]).isEmpty)
    let errors = checkAppAssets(source: source, catalogSets: ["loader"])
    #expect(errors.count == 1)
    #expect(errors.first?.contains("'listBG'") == true)
  }

  @Test func guardsReleaseSigning() throws {
    let workflow = #"options="--options runtime" ... --entitlements .github/mac-release.entitlements"#
    let photos = "com.apple.security.personal-information.photos-library"
    let service = try plistData(["XPCService": ["JoinExistingSession": true]])
    #expect(try checkReleaseSigning(workflow: workflow, entitlements: plistData([photos: true]), keychainServicePlist: service).isEmpty)
    #expect(try checkReleaseSigning(workflow: "options=\"\"", entitlements: plistData([photos: true, "keychain-access-groups": ["x"]]), keychainServicePlist: Data()).count == 3)
  }

  @Test func matchesTheBackgroundTaskIdentifier() throws {
    let info = try plistData(["BGTaskSchedulerPermittedIdentifiers": ["$(PRODUCT_BUNDLE_IDENTIFIER).inbox-refresh"]])
    let source = #""\(Bundle.main.bundleIdentifier ?? "com.example.helio").inbox-refresh""#
    #expect(checkBackgroundTasks(infoPlist: info, notifierSource: source).isEmpty)
    #expect(checkBackgroundTasks(infoPlist: info, notifierSource: source.replacingOccurrences(of: "inbox-refresh", with: "inbox-check")).count == 1)
  }

  @Test func flagsSecretsButNotPlaceholders() {
    let jwt = ["eyJhbGciOiJIUzI1NiJ9", "eyJzdWIiOiIxMjM0NTY3ODkwIn0", "dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U"].joined(separator: ".")
    let cookie = "reddit_session=" + String(repeating: "a1b2c3", count: 5)
    let file = SourceFile("Tests/T.swift", """
    let a = "reddit_session=placeholder-original-session"
    let b = "\(jwt)"
    let c = "00000000-0000-0000-0000-000000000001"
    let d = "\(cookie)"
    """)
    let errors = checkSecrets(files: [file])
    #expect(errors.count == 2)
    #expect(errors.contains { $0.contains(":2:") && $0.contains("JWT") })
    #expect(errors.contains { $0.contains(":4:") && $0.contains("session cookie") })
  }

  @Test func flagsStaleRepositoryPathsOnly() {
    let doc = SourceFile("AGENTS.md", "See `Sources/HelioKit/Gone.swift`, `Sources/HelioKit/Here.swift`, `r/home`, `sozercan/helio` and `Tools/*.md`.")
    let existing: Set = ["Sources", "Sources/HelioKit/Here.swift", "Tools"]
    #expect(checkDocPaths(docs: [doc], exists: existing.contains) == ["AGENTS.md:1: `Sources/HelioKit/Gone.swift` doesn't exist. Fix or delete the stale reference."])
    let nested = SourceFile("Tools/perf/README.md", "`Sources/perf/main.swift`")
    #expect(checkDocPaths(docs: [nested], exists: ["Sources", "Tools/perf/Sources/perf/main.swift"].contains).isEmpty)
  }

  @Test func baselineOnlyShrinks() {
    let entry = { (rule: String) in #"{"violation":{"ruleIdentifier":"\#(rule)"}}"# }
    let base = "[\(entry("no_print")),\(entry("no_print"))]"
    #expect(checkBaselineRatchet(base: base, head: "[\(entry("no_print"))]", baseRef: "origin/main").isEmpty)
    let grown = checkBaselineRatchet(base: base, head: "[\(entry("no_print")),\(entry("no_comments"))]", baseRef: "origin/main")
    #expect(grown.count == 1)
    #expect(grown.first?.contains("'no_comments'") == true)
  }

  @Test func requiresConventionalSignedOffCommits() {
    let good = Commit(sha: "1234567890", subject: "fix(mac): show tall images whole", body: "Why.\n\nSigned-off-by: Dev <dev@example.invalid>")
    let bad = Commit(sha: "abcdef0123", subject: "Fixed stuff", body: "")
    #expect(checkCommits([good]).isEmpty)
    #expect(checkCommits([bad]).count == 2)
  }
}
