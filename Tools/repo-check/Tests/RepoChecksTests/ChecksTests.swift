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
    let resolved = SourceFile("Package.resolved", """
    {"pins":[
      {"identity":"nuke","location":"https://github.com/kean/Nuke.git"},
      {"identity":"nuke","location":"https://github.com/someone/Nuke.git"},
      {"identity":"firebase-ios-sdk","location":"https://github.com/firebase/firebase-ios-sdk"}
    ]}
    """)
    let errors = checkDependencies(resolved: [resolved], pbxproj: "", allowed: ["https://github.com/kean/Nuke"])
    #expect(errors.count == 2)
    #expect(errors.contains { $0.contains("firebase-ios-sdk") })
    #expect(errors.contains { $0.contains("someone/nuke") })
    #expect(checkDependencies(resolved: [], pbxproj: "isa = XCRemoteSwiftPackageReference;", allowed: []).count == 1)
    #expect(checkDependencies(resolved: [SourceFile("Package.resolved", "")], pbxproj: "", allowed: []).count == 1)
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

  func target(_ name: String, phase: String, files: [String]) -> String {
    """
    T1 /* \(name) */ = {
      isa = PBXNativeTarget;
      buildConfigurationList = L1 /* Build configuration list for PBXNativeTarget "\(name)" */;
      buildPhases = (
        P0 /* Frameworks */,
        P\(name.count) /* \(phase) */,
      );
    };
    P\(name.count) /* \(phase) */ = {
      isa = PBX\(phase)BuildPhase;
      files = (
    \(files.map { "    F /* \($0) in \(phase) */," }.joined(separator: "\n"))
      );
    };
    """
  }

  @Test func requiresUITestFilesInTheTarget() {
    let project = target("HelioUITests", phase: "Sources", files: ["SmokeUITests.swift"]) + "\npath = NewUITests.swift;"
    #expect(checkUITestsInProject(testFiles: ["App/HelioUITests/SmokeUITests.swift"], pbxproj: project).isEmpty)
    #expect(checkUITestsInProject(testFiles: ["App/HelioUITests/NewUITests.swift"], pbxproj: project).count == 1)
    #expect(checkUITestsInProject(testFiles: [], pbxproj: "").count == 1)
  }

  @Test func matchesDistFilesToTheExtensionResourcesPhase() {
    let project = target("Helio", phase: "Resources", files: ["Assets.xcassets", "popup.4386a3af.css"])
      + target("helio-everywhere", phase: "Resources", files: ["manifest.json", "_locales", "icon-link.ea5c3354.svg", "gone.deadbeef.js"])
    let errors = checkExtensionDist(distEntries: ["_locales", "icon-link.ea5c3354.svg", "popup.4386a3af.css"], pbxproj: project)
    #expect(errors.count == 3)
    #expect(errors.contains { $0.contains("popup.4386a3af.css") && $0.contains("Resources phase") })
    #expect(errors.contains { $0.contains("gone.deadbeef.js") && $0.contains("isn't committed") })
    #expect(errors.contains { $0.contains("manifest.json") && $0.contains("isn't committed") })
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
    private static let automaticallyChecksKey = "automaticallyCheckForUpdates"
    for name in ["start", "checkForUpdates", "automaticallyChecksForUpdates"] where true {}
    """
    let errors = checkMacUpdater(plugin: plugin, caller: caller, pbxproj: "INFOPLIST_KEY_NSPrincipalClass = HelioMacUpdater;")
    #expect(errors.count == 2)
    #expect(errors.contains { $0.contains("'checkForUpdates'") })
    #expect(errors.contains { $0.contains("'automaticallyCheckForUpdates'") })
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
    let workflow = """
    options="--options runtime"
    codesign --force --deep $options --sign "$identity" "$app"
    codesign --force $options --entitlements .github/mac-release.entitlements --sign "$identity" "$app"
    """
    let photos = "com.apple.security.personal-information.photos-library"
    let service = try plistData(["XPCService": ["JoinExistingSession": true]])
    #expect(try checkReleaseSigning(workflow: workflow, entitlements: plistData([photos: true]), keychainServicePlist: service).isEmpty)
    let deepWithoutRuntime = workflow.replacingOccurrences(of: "--deep $options", with: "--deep")
    #expect(try checkReleaseSigning(workflow: deepWithoutRuntime, entitlements: plistData([photos: true]), keychainServicePlist: service).count == 1)
    #expect(try checkReleaseSigning(workflow: workflow, entitlements: plistData([photos: false]), keychainServicePlist: service).count == 1)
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
    let nested = SourceFile("Tools/perf/README.md", "`Sources/perf/main.swift` and `Shim/Gone.swift`")
    let errors = checkDocPaths(docs: [nested], exists: ["Sources", "Tools/perf/Sources/perf/main.swift", "Tools/perf/Shim"].contains)
    #expect(errors == ["Tools/perf/README.md:1: `Shim/Gone.swift` doesn't exist. Fix or delete the stale reference."])
  }

  @Test func baselineOnlyShrinks() {
    let entry = { (rule: String, file: String, line: Int, text: String) in
      #"{"violation":{"ruleIdentifier":"\#(rule)","location":{"file":"\#(file)","line":\#(line)}},"text":"\#(text)"}"#
    }
    let a = entry("no_print", "A.swift", 3, "print(a)")
    let base = "[\(a),\(entry("no_print", "B.swift", 9, "print(b)"))]"
    #expect(checkBaselineRatchet(base: base, head: "[\(entry("no_print", "A.swift", 7, "  print(a)"))]", baseRef: "origin/main").isEmpty)
    let swapped = checkBaselineRatchet(base: base, head: "[\(a),\(entry("no_print", "C.swift", 1, "print(c)"))]", baseRef: "origin/main")
    #expect(swapped.count == 1)
    #expect(swapped.first?.contains("C.swift") == true)
    let duplicated = checkBaselineRatchet(base: base, head: "[\(a),\(a)]", baseRef: "origin/main")
    #expect(duplicated.count == 1)
  }

  @Test func requiresConventionalSignedOffCommits() {
    let good = Commit(sha: "1234567890", subject: "fix(mac): show tall images whole", signOffs: ["Dev <dev@example.invalid>"])
    let bad = Commit(sha: "abcdef0123", subject: "Fixed stuff", signOffs: [])
    let empty = Commit(sha: "abcdef0124", subject: "fix: x", signOffs: ["Dev"])
    #expect(checkCommits([good]).isEmpty)
    #expect(checkCommits([bad]).count == 2)
    #expect(checkCommits([empty]).count == 1)
  }
}
