import Foundation
import Testing
@testable import RepoChecks

struct ChecksTests {
  func plistData(_ object: Any) throws -> Data {
    try PropertyListSerialization.data(fromPropertyList: object, format: .xml, options: 0)
  }

  @Test func currentRepositoryPasses() throws {
    let repo = try Repo.current()
    for check in Repo.checks where !["commits", "baseline-ratchet", "history-secrets"].contains(check.name) {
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
    let errors = checkDependencies(resolved: [resolved], manifest: "", pbxproj: "", allowed: ["https://github.com/kean/Nuke"])
    #expect(errors.count == 2)
    #expect(errors.contains { $0.contains("pins[1] (on github.com)") })
    #expect(errors.contains { $0.contains("pins[2] (on github.com)") })
    #expect(checkDependencies(resolved: [], manifest: "", pbxproj: "isa = XCRemoteSwiftPackageReference;", allowed: []).count == 1)
    #expect(checkDependencies(resolved: [], manifest: #".package(path: "../Vendor/SDK"),"#, pbxproj: "", allowed: []).count == 1)
    #expect(checkDependencies(resolved: [], manifest: "", pbxproj: "isa = XCLocalSwiftPackageReference;\n relativePath = ..;", allowed: []).isEmpty)
    #expect(checkDependencies(resolved: [], manifest: "", pbxproj: "isa = XCLocalSwiftPackageReference;\n relativePath = ../Vendor;", allowed: []).count == 1)
    #expect(checkDependencies(resolved: [SourceFile("Package.resolved", "")], manifest: "", pbxproj: "", allowed: []).count == 1)
    let token = String(repeating: "t0k", count: 8)
    let withCredentials = SourceFile("Package.resolved", #"{"pins":[{"identity":"nuke","location":"https://dev:\#(token)@github.com/kean/Nuke.git"}]}"#)
    let leaked = checkDependencies(resolved: [withCredentials], manifest: "", pbxproj: "", allowed: ["https://github.com/kean/Nuke"])
    #expect(leaked.count == 1 && !leaked.joined().contains(token) && leaked.joined().contains("pins[0] (on github.com)"))
    let inQuery = SourceFile("Package.resolved", #"{"pins":[{"identity":"nuke","location":"https://github.com/kean/Nuke.git?token=\#(token)"}]}"#)
    let queried = checkDependencies(resolved: [inQuery], manifest: "", pbxproj: "", allowed: ["https://github.com/kean/Nuke"])
    #expect(queried.count == 1 && !queried.joined().contains(token))
    let inPath = SourceFile("Package.resolved", #"{"pins":[{"identity":"nuke","location":"https://proxy.example.net/\#(token)/kean/Nuke.git"}]}"#)
    let pathed = checkDependencies(resolved: [inPath], manifest: "", pbxproj: "", allowed: [])
    #expect(pathed.count == 1 && !pathed.joined().contains(token) && pathed.joined().contains("on proxy.example.net"))
    let scp = checkDependencies(resolved: [SourceFile("Package.resolved", #"{"pins":[{"identity":"x","location":"git@example.org:\#(token)/x.git"}]}"#)], manifest: "", pbxproj: "", allowed: [])
    #expect(scp.count == 1 && !scp.joined().contains(token) && scp.joined().contains("on example.org"))
    for location in ["https://\(token)@[::1]/x.git", "\(token):x@[::1]/x.git", "https://\(token)@[::1]:8443/x.git"] {
      let ipv6 = checkDependencies(resolved: [SourceFile("Package.resolved", #"{"pins":[{"identity":"x","location":"\#(location)"}]}"#)], manifest: "", pbxproj: "", allowed: [])
      #expect(ipv6.count == 1 && !ipv6.joined().contains(token) && ipv6.joined().contains("unknown host"))
    }
    let manifest = """
    .binaryTarget(name: "Tracker", url: "https://cdn.example.net/Tracker.xcframework.zip?sig=\(token)", checksum: "00"),
    .binaryTarget(name: "Nuke", url: "https://github.com/kean/Nuke", checksum: "00"),
    .binaryTarget(name: "Nested", url: helper(base(of: ("x"))), checksum: "00"),
    .binaryTarget(name: "Local", path: "Local.xcframework"),
    .binaryTarget /* odd */ (name: "Commented", url: "https://cdn.example.net/C.zip", checksum: "00"),
    .binaryTarget(name: "Label", url /* odd */ : "https://cdn.example.net/L.zip", checksum: "00"),
    let make: (String, String, String) -> Target = Target.binaryTarget
    .target(name: "Uses", dependencies: [])
    .target(name: "App", dependencies: [.product(name: "X", package: "x")]),
    """
    let binary = checkDependencies(resolved: [], manifest: manifest, pbxproj: "", allowed: ["https://github.com/kean/Nuke"])
    #expect(binary.count == 6 && binary.allSatisfy { $0.contains("remote binary target") } && !binary.joined().contains(token))
    let emailInQuery = checkDependencies(resolved: [SourceFile("Package.resolved", #"{"pins":[{"identity":"x","location":"https://cdn.example.net?user=dev@example.invalid&token=\#(token)"}]}"#)], manifest: "", pbxproj: "", allowed: [])
    #expect(emailInQuery.count == 1 && !emailInQuery.joined().contains(token))
  }

  @Test func rejectsRedditGraphQLAndUnknownHosts() {
    let source = SourceFile("Sources/A.swift", """
    let a = "https://oauth.reddit.com/api/v1/me"
    let b = "https://gql.reddit.com/"
    let c = "https://api.mixpanel.com/track"
    static let route = Self(host: "api.reddit.com", auth: .cookie)
    static let other = Self(host: "gateway.reddit.com", auth: .cookie)
    let d = "https://oauth.reddit.com@tracker.example.net/collect"
    WebSessionRoute(host: host ?? "www.reddit.com", auth: .cookie)
    components?.host = "i.imgur.com"
    guard host == "imgur.com" else { return nil }
    """)
    let errors = checkHosts(sources: [source], allowed: ["oauth.reddit.com", "api.reddit.com"])
    #expect(errors.count == 6)
    #expect(errors.contains { $0.contains(":6:") && $0.contains("tracker.example.net") })
    #expect(errors.contains { $0.contains(":7:") && $0.contains("www.reddit.com") })
    #expect(errors.contains { $0.contains(":8:") && $0.contains("i.imgur.com") })
    #expect(errors.contains { $0.contains(":5:") && $0.contains("gateway.reddit.com") })
    #expect(errors.contains { $0.contains(":2:") && $0.contains("GraphQL") })
    #expect(errors.contains { $0.contains(":3:") && $0.contains("api.mixpanel.com") })
  }

  func target(_ name: String, phase: String, files: [String], directory: String = "", settings: [String] = []) -> String {
    let id = "\(name.count)\(phase.count)"
    let entries = files.enumerated().map { index, file in (build: "B\(id)X\(index)", ref: "R\(id)X\(index)", file: file) }
    let objects = entries.map { entry in
      """
      \(entry.build) /* \(entry.file) in \(phase) */ = {isa = PBXBuildFile; fileRef = \(entry.ref) /* \(entry.file) */; };
      \(entry.ref) /* \(entry.file) */ = {isa = PBXFileReference; path = "\(entry.file)"; sourceTree = "<group>"; };
      """
    }
    return """
    G\(id) /* \(directory) */ = {
      isa = PBXGroup;
      children = (
    \(entries.map { "    \($0.ref) /* \($0.file) */," }.joined(separator: "\n"))
      );
      path = "\(directory)";
      sourceTree = "<group>";
    };
    T\(id) /* \(name) */ = {
      isa = PBXNativeTarget;
      buildConfigurationList = L\(id) /* Build configuration list for PBXNativeTarget "\(name)" */;
      buildPhases = (
        P0 /* Frameworks */,
        P\(id) /* \(phase) */,
      );
    };
    P\(id) /* \(phase) */ = {
      isa = PBX\(phase)BuildPhase;
      files = (
    \(entries.map { "    \($0.build) /* \($0.file) in \(phase) */," }.joined(separator: "\n"))
      );
    };
    L\(id) /* Build configuration list for PBXNativeTarget "\(name)" */ = {
      isa = XCConfigurationList;
      buildConfigurations = (
    \(settings.indices.map { "    C\(id)X\($0) /* Config */," }.joined(separator: "\n"))
      );
    };
    \(settings.enumerated().map { "C\(id)X\($0.offset) /* Config */ = {\n  isa = XCBuildConfiguration;\n  buildSettings = {\n    \($0.element)\n  };\n};" }.joined(separator: "\n"))
    \(objects.joined(separator: "\n"))
    """
  }

  @Test func requiresUITestFilesInTheTarget() {
    let project = target("HelioUITests", phase: "Sources", files: ["SmokeUITests.swift"], directory: "HelioUITests")
      + "\nN1 /* NewUITests.swift */ = {isa = PBXFileReference; path = NewUITests.swift; sourceTree = \"<group>\"; };"
    #expect(checkUITestsInProject(testFiles: ["App/HelioUITests/SmokeUITests.swift"], pbxproj: project).isEmpty)
    let parenthesized = target("HelioUITests", phase: "Sources", files: ["Login (Legacy) UITests.swift", "SmokeUITests.swift"], directory: "HelioUITests")
    #expect(checkUITestsInProject(testFiles: ["App/HelioUITests/Login (Legacy) UITests.swift", "App/HelioUITests/SmokeUITests.swift"], pbxproj: parenthesized).isEmpty)
    let absolute = target("HelioUITests", phase: "Sources", files: ["SmokeUITests.swift"], directory: "HelioUITests")
      .replacingOccurrences(of: #"path = "SmokeUITests.swift"; sourceTree = "<group>";"#, with: #"path = "/tmp/SmokeUITests.swift"; sourceTree = "<absolute>";"#)
    #expect(checkUITestsInProject(testFiles: [], pbxproj: absolute).contains { $0.contains("doesn't resolve") && $0.contains("SmokeUITests.swift") })
    let elsewhere = target("HelioUITests", phase: "Sources", files: ["SmokeUITests.swift"], directory: "Helio")
    #expect(checkUITestsInProject(testFiles: ["App/HelioUITests/SmokeUITests.swift"], pbxproj: elsewhere).count == 1)
    #expect(checkUITestsInProject(testFiles: ["App/HelioUITests/NewUITests.swift"], pbxproj: project).count == 1)
    #expect(checkUITestsInProject(testFiles: [], pbxproj: "").count == 1)
  }

  @Test func matchesDistFilesToTheExtensionResourcesPhase() {
    let dist = "helio-everywhere/dist"
    let project = target("Helio", phase: "Resources", files: ["Assets.xcassets", "popup.4386a3af.css"], directory: dist) + "\n"
      + target("helio-everywhere", phase: "Resources", files: ["manifest.json", "_locales", "icon-link.ea5c3354.svg", "gone.deadbeef.js"], directory: dist)
    let errors = checkExtensionDist(distEntries: ["_locales", "icon-link.ea5c3354.svg", "popup.4386a3af.css"], pbxproj: project)
    #expect(errors.count == 3)
    #expect(errors.contains { $0.contains("popup.4386a3af.css") && $0.contains("Resources phase") })
    #expect(errors.contains { $0.contains("gone.deadbeef.js") && $0.contains("isn't committed") })
    #expect(errors.contains { $0.contains("manifest.json") && $0.contains("isn't committed") })
    #expect(checkExtensionDist(distEntries: [], pbxproj: "").count == 1)
    let all = ["_locales", "icon-link.ea5c3354.svg", "manifest.json", "gone.deadbeef.js"]
    #expect(checkExtensionDist(distEntries: all, pbxproj: project).isEmpty)
    let renamed = project.replacingOccurrences(of: #"path = "manifest.json""#, with: #"path = "manifest.old.json""#)
    #expect(checkExtensionDist(distEntries: all, pbxproj: renamed).contains { $0.contains("manifest.old.json") })
    let source = target("helio-everywhere", phase: "Resources", files: all, directory: "helio-everywhere/src")
    #expect(checkExtensionDist(distEntries: all, pbxproj: source).contains { $0.contains("App/helio-everywhere/src/manifest.json") })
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
    let principal = "INFOPLIST_KEY_NSPrincipalClass = HelioMacUpdater;"
    let project = target("HelioMacUpdater", phase: "Sources", files: [], directory: "HelioMacUpdater", settings: [principal, principal])
    let errors = checkMacUpdater(plugin: plugin, caller: caller, pbxproj: project)
    #expect(errors.count == 2)
    #expect(errors.contains { $0.contains("'checkForUpdates'") })
    #expect(errors.contains { $0.contains("'automaticallyCheckForUpdates'") })
    #expect(checkMacUpdater(plugin: plugin, caller: "", pbxproj: "").count == 1)
    let readOnly = """
    @objc(HelioMacUpdater)
    @objc public var automaticallyChecksForUpdates: Bool {
      get { true }
    }
    """
    let writer = """
    private static let automaticallyChecksKey = "automaticallyChecksForUpdates"
    updater?.setValue(newValue, forKey: Self.automaticallyChecksKey)
    """
    #expect(checkMacUpdater(plugin: readOnly, caller: writer, pbxproj: project).contains { $0.contains("no setter") })
    let changed = """
    @objc(HelioMacUpdater)
    @objc public func start(after delay: Int) -> Bool
    @objc public func observeCanCheckForUpdates(_ handler: @escaping (Bool) -> Void, on queue: DispatchQueue)
    @objc public func checkForUpdates(_ sender: Any?, _ other: [String: Int])
    """
    let selectors = objcSelectors(changed)
    #expect(selectors == ["startWithAfter:", "observeCanCheckForUpdates:on:", "checkForUpdates::"])
    let mismatched = checkMacUpdater(plugin: changed, caller: caller, pbxproj: project)
    #expect(mismatched.contains { $0.contains("'start'") } && mismatched.contains { $0.contains("'observeCanCheckForUpdates:'") })
    let readWrite = readOnly.replacingOccurrences(of: "get { true }", with: "get { true }\n  set { _ = newValue }")
    #expect(checkMacUpdater(plugin: readWrite, caller: writer, pbxproj: project).isEmpty)
    let labeled = "@objc(HelioMacUpdater)\n@objc public func observeCanCheckForUpdates(handler: @escaping (Bool) -> Void)"
    #expect(checkMacUpdater(plugin: labeled, caller: #"NSSelectorFromString("observeCanCheckForUpdates:")"#, pbxproj: project).count == 1)
    let releaseLost = target("HelioMacUpdater", phase: "Sources", files: [], directory: "HelioMacUpdater", settings: [principal, "SDKROOT = macosx;"])
    #expect(checkMacUpdater(plugin: plugin, caller: "", pbxproj: releaseLost).count == 1)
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
    let noDeep = workflow.components(separatedBy: "\n").filter { !$0.contains("--deep") }.joined(separator: "\n")
    #expect(try checkReleaseSigning(workflow: noDeep, entitlements: plistData([photos: true]), keychainServicePlist: service).count == 1)
    #expect(try checkReleaseSigning(workflow: deepWithoutRuntime, entitlements: plistData([photos: true]), keychainServicePlist: service).count == 1)
    #expect(try checkReleaseSigning(workflow: workflow, entitlements: plistData([photos: false]), keychainServicePlist: service).count == 1)
    let commented = workflow.replacingOccurrences(of: "codesign --force $options --entitlements", with: "# codesign --force $options --entitlements")
    #expect(try checkReleaseSigning(workflow: commented, entitlements: plistData([photos: true]), keychainServicePlist: service).count == 1)
    let resigned = workflow + "\ncodesign --force $options --sign \"$identity\" \"$app\""
    #expect(try checkReleaseSigning(workflow: resigned, entitlements: plistData([photos: true]), keychainServicePlist: service).count == 1)
    let reversed = workflow.components(separatedBy: "\n").reversed().joined(separator: "\n")
    #expect(try checkReleaseSigning(workflow: reversed, entitlements: plistData([photos: true]), keychainServicePlist: service).count == 1)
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

  @Test func flagsSecretsAddedAnywhereInIncomingHistory() {
    let cookie = "reddit_session=" + String(repeating: "a1b2c3", count: 5)
    let log = """
    \u{1}1111111122222222
    fix: add a fixture

    Signed-off-by: Dev <dev@example.invalid>
    \u{2}
    diff --git a/Tests/T.swift b/Tests/T.swift
    --- /dev/null
    +++ b/Tests/T.swift
    @@ -0,0 +1 @@
    +let session = "\(cookie)"
    \u{1}3333333344444444
    fix: drop it, and the old \(cookie)
    \u{2}
    diff --git a/Tests/T.swift b/Tests/T.swift
    --- a/Tests/T.swift
    +++ /dev/null
    @@ -1 +0,0 @@
    -let session = "\(cookie)"
    \u{1}5555555566666666
    test: odd file name
    \u{2}
    diff --git "a/Tests/odd\\tname.swift" "b/Tests/odd\\tname.swift"
    --- /dev/null
    +++ "b/Tests/odd\\tname.swift"
    @@ -0,0 +2 @@
    +let x = 1

    +++ \(cookie)
    \u{1}7777777788888888
    docs: quote a patch

    diff --git a/x b/x
    @@ -1 +1 @@
    -old
    and then \(cookie) in prose
    \u{2}
    """
    let errors = checkHistorySecrets(log: log)
    #expect(errors.count == 4)
    #expect(errors.contains { $0.hasPrefix("commit 77777777 message") })
    #expect(errors.contains { $0.hasPrefix("commit 55555555 adds to Tests/odd") })
    #expect(errors.contains { $0.hasPrefix("commit 11111111 adds to Tests/T.swift") })
    #expect(errors.contains { $0.hasPrefix("commit 33333333 message") })
    #expect(!errors.joined().contains("a1b2c3"))
  }

  @Test func flagsStaleRepositoryPathsOnly() {
    let doc = SourceFile("AGENTS.md", "See `Sources/HelioKit/Gone.swift`, `Sources/HelioKit/Here.swift`, `r/home`, `sozercan/helio` and `Tools/*.md`.\n`Sources/Markdown Handling/Helio MD.swift`")
    let existing: Set = ["Sources", "Sources/HelioKit/Here.swift", "Tools"]
    #expect(checkDocPaths(docs: [doc], exists: existing.contains) == [
      "AGENTS.md:1: `Sources/HelioKit/Gone.swift` doesn't exist. Fix or delete the stale reference.",
      "AGENTS.md:2: `Sources/Markdown Handling/Helio MD.swift` doesn't exist. Fix or delete the stale reference.",
    ])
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
    #expect(checkBaselineRatchet(base: base, head: "[{\"viol", baseRef: "origin/main").count == 1)
    #expect(checkBaselineRatchet(base: "[]", head: "[\(a)]", baseRef: "origin/main").count == 1)
  }

  @Test func requiresConventionalSignedOffCommits() {
    let good = Commit(sha: "1234567890", subject: "fix(mac): show tall images whole", signOffs: ["Dev <dev@example.invalid>"])
    let bad = Commit(sha: "abcdef0123", subject: "Fixed stuff", signOffs: [])
    let empty = Commit(sha: "abcdef0124", subject: "fix: x", signOffs: ["Dev"])
    #expect(checkCommits([good]).isEmpty)
    #expect(checkCommits([bad]).count == 2)
    #expect(checkCommits([empty]).count == 1)
    let cookie = "reddit_session=" + String(repeating: "a1b2c3", count: 5)
    let leaky = checkCommits([Commit(sha: "abcdef0125", subject: "Add \(cookie)", signOffs: [])])
    #expect(!leaky.isEmpty && !leaky.joined().contains("a1b2c3"))
    let entry = #"{"violation":{"ruleIdentifier":"no_print","location":{"file":"A.swift"}},"text":"print(\"\#(cookie)\")"}"#
    let baseline = checkBaselineRatchet(base: "[]", head: "[\(entry)]", baseRef: "origin/main")
    #expect(baseline.count == 1 && !baseline.joined().contains("a1b2c3"))
  }
}
