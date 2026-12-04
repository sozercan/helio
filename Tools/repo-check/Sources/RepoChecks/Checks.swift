import Foundation

public let sparklePublicKey = "5Ys5Cl90cw7hnmE1jvCj5qNZGDHyJ4ikhS5d3JyS+OU="

public struct SourceFile {
  public let path: String
  public let text: String

  public init(_ path: String, _ text: String) {
    self.path = path
    self.text = text
  }
}

public struct Commit {
  public let sha: String
  public let subject: String
  public let body: String

  public init(sha: String, subject: String, body: String) {
    self.sha = sha
    self.subject = subject
    self.body = body
  }
}

final class RegexCache: @unchecked Sendable {
  static let shared = RegexCache()
  private let lock = NSLock()
  private var compiled: [String: NSRegularExpression] = [:]

  func regex(_ pattern: String, _ options: NSRegularExpression.Options) -> NSRegularExpression? {
    let key = "\(options.rawValue):\(pattern)"
    lock.lock()
    defer { lock.unlock() }
    if let cached = compiled[key] {
      return cached
    }
    let made = try? NSRegularExpression(pattern: pattern, options: options)
    compiled[key] = made
    return made
  }
}

func matches(_ pattern: String, in text: String, options: NSRegularExpression.Options = []) -> [[String]] {
  guard let regex = RegexCache.shared.regex(pattern, options) else { return [] }
  let ns = text as NSString
  return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { match in
    (0 ..< match.numberOfRanges).map { index in
      let range = match.range(at: index)
      return range.location == NSNotFound ? "" : ns.substring(with: range)
    }
  }
}

func firstMatch(_ pattern: String, in text: String, options: NSRegularExpression.Options = []) -> [String]? {
  matches(pattern, in: text, options: options).first
}

func lines(_ text: String) -> [(number: Int, line: String)] {
  text.components(separatedBy: "\n").enumerated().map { ($0.offset + 1, $0.element) }
}

func pbxprojReferences(_ name: String, in project: String) -> Bool {
  project.contains("path = \(name);") || project.contains("path = \"\(name)\";")
}

public func parseList(_ text: String) -> Set<String> {
  Set(text.components(separatedBy: "\n").map { $0.components(separatedBy: "#")[0].trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
}

public func checkDependencies(resolved: [SourceFile], pbxproj: String, allowed: Set<String>) -> [String] {
  var errors: [String] = []
  for file in resolved {
    let object = (try? JSONSerialization.jsonObject(with: Data(file.text.utf8))) as? [String: Any]
    let pins = (object?["pins"] as? [[String: Any]] ?? []).compactMap { $0["identity"] as? String }
    for identity in Set(pins).subtracting(allowed).sorted() {
      errors.append("\(file.path): dependency '\(identity)' isn't in Tools/repo-check/allowed-dependencies.txt. The app talks only to Reddit and the content a post points to: no analytics, crash reporting, ad or backend SDKs. If it's none of those, add it to the list.")
    }
  }
  if pbxproj.contains("XCRemoteSwiftPackageReference") {
    errors.append("App/Helio.xcodeproj declares a remote Swift package. Add dependencies in Package.swift instead.")
  }
  return errors
}

public func checkHosts(sources: [SourceFile], allowed: Set<String>) -> [String] {
  var errors: [String] = []
  for file in sources {
    for (number, line) in lines(file.text) {
      for match in matches("https?://([A-Za-z0-9.-]+)", in: line) {
        var host = match[1].lowercased()
        while host.hasSuffix(".") {
          host.removeLast()
        }
        if host.hasPrefix("gql"), host.hasSuffix("reddit.com") {
          errors.append("\(file.path):\(number): Reddit's private GraphQL API (\(host)) is off limits; use the OAuth REST API at oauth.reddit.com.")
        } else if !allowed.contains(host) {
          errors.append("\(file.path):\(number): host '\(host)' isn't in Tools/repo-check/allowed-hosts.txt. The app's own services are Reddit's OAuth and API endpoints only; content hosts are fine when they serve what the user is viewing. Add it to the list if it is one of those.")
        }
      }
    }
  }
  return errors
}

public func checkUITestsInProject(testFiles: [String], pbxproj: String) -> [String] {
  testFiles.filter { !pbxprojReferences(($0 as NSString).lastPathComponent, in: pbxproj) }.map {
    "\($0) isn't in App/Helio.xcodeproj. App/HelioUITests isn't a synced folder: add the file to the HelioUITests target."
  }
}

func extensionResources(_ pbxproj: String) -> Set<String>? {
  let phases = matches(#"isa = PBXResourcesBuildPhase;[^}]*?files = \(([^)]*)\);"#, in: pbxproj).map { $0[1] }
  guard let phase = phases.first(where: { $0.contains("/* manifest.json in Resources */") }) else { return nil }
  return Set(matches(#"/\* (.+?) in Resources \*/"#, in: phase).map { $0[1] })
}

public func checkExtensionDist(distEntries: [String], pbxproj: String) -> [String] {
  guard let resources = extensionResources(pbxproj) else {
    return ["App/Helio.xcodeproj has no Resources phase with manifest.json, so the Safari extension's resources can't be checked."]
  }
  let names = Set(distEntries)
  var errors = names.subtracting(resources).sorted().map {
    "App/helio-everywhere/dist/\($0) isn't in the extension's Resources phase. Add it to the extension target in App/Helio.xcodeproj, or delete it if the build no longer produces it."
  }
  errors += resources.filter { firstMatch(#"\.[0-9a-f]{8}\.[a-z]+$"#, in: $0) != nil }.subtracting(names).sorted().map {
    "The extension's Resources phase lists dist/\($0), which isn't committed. Update the file reference to the name `npm run build` produces."
  }
  return errors
}

public func checkMacUpdater(plugin: String, caller: String, pbxproj: String) -> [String] {
  let exposed = Set(matches(#"@objc\s+(?:public\s+)?(?:func|var)\s+(\w+)\s*(\(\s*_)?"#, in: plugin).map { $0[2].isEmpty ? $0[1] : $0[1] + ":" })
  var called = Set(matches(#"NSSelectorFromString\("([^"]+)"\)"#, in: caller).map { $0[1] })
  if let list = firstMatch(#"for name in \[([^\]]*)\]"#, in: caller) {
    called.formUnion(matches(#""(\w+:?)""#, in: list[1]).map { $0[1] })
  }
  var errors = called.subtracting(exposed).sorted().map {
    "MacUpdater calls '\($0)', which HelioMacUpdater doesn't expose with @objc. Keep the plugin's @objc names and MacUpdater in sync."
  }
  if !plugin.contains("@objc(HelioMacUpdater)") || !pbxproj.contains("INFOPLIST_KEY_NSPrincipalClass = HelioMacUpdater;") {
    errors.append("The updater plugin's principal class must stay @objc(HelioMacUpdater), matching INFOPLIST_KEY_NSPrincipalClass in App/Helio.xcodeproj.")
  }
  return errors
}

func plist(_ data: Data) -> [String: Any] {
  (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] ?? [:]
}

public func checkSparkleKey(infoPlist: Data) -> [String] {
  plist(infoPlist)["SUPublicEDKey"] as? String == sparklePublicKey ? [] : [
    "App/Helio/Info.plist: SUPublicEDKey changed or is missing. Installed Mac builds trust only updates signed with the key they shipped with; never change or drop it.",
  ]
}

public func checkAppAssets(source: String, catalogSets: Set<String>) -> [String] {
  Set(matches(#"(?:Image|Color)Resource\(name: "([^"]+)""#, in: source).map { $0[1] }).subtracting(catalogSets).sorted().map {
    "Sources/HelioKit/globals/AppAssets.swift declares '\($0)', which isn't in App/Helio/Assets.xcassets."
  }
}

public func checkReleaseSigning(workflow: String, entitlements: Data, keychainServicePlist: Data) -> [String] {
  var errors: [String] = []
  if !workflow.contains(#"options="--options runtime""#) || !workflow.contains("--entitlements .github/mac-release.entitlements") {
    errors.append(".github/workflows/release.yml must sign the Mac app with the hardened runtime and .github/mac-release.entitlements when the certificate is present (docs/adr/0006).")
  }
  if Set(plist(entitlements).keys) != ["com.apple.security.personal-information.photos-library"] {
    errors.append(".github/mac-release.entitlements must hold only the Photos entitlement; anything else needs a provisioning profile the free certificate can't provide (docs/adr/0006).")
  }
  if (plist(keychainServicePlist)["XPCService"] as? [String: Any])?["JoinExistingSession"] as? Bool != true {
    errors.append("App/HelioKeychainService/Info.plist needs XPCService.JoinExistingSession = true, or the service can't reach the login keychain (docs/adr/0006).")
  }
  return errors
}

public func checkBackgroundTasks(infoPlist: Data, notifierSource: String) -> [String] {
  let permitted = plist(infoPlist)["BGTaskSchedulerPermittedIdentifiers"] as? [String] ?? []
  guard let suffix = firstMatch(#"bundleIdentifier[^"]*"[^"]*"\)\)?(\.[\w-]+)""#, in: notifierSource)?[1],
        permitted.contains("$(PRODUCT_BUNDLE_IDENTIFIER)\(suffix)")
  else {
    return ["InboxNotifier.taskIdentifier must match an entry in BGTaskSchedulerPermittedIdentifiers in App/Helio/Info.plist, or inbox checks never run."]
  }
  return []
}

let secretPatterns: [(pattern: String, what: String)] = [
  (#"reddit_session["'=: ]+[A-Za-z0-9%._-]{20,}"#, "a Reddit session cookie"),
  (#"token_v2["'=: ]+[A-Za-z0-9%._-]{20,}"#, "a Reddit token_v2 cookie"),
  (#"\beyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"#, "a JWT bearer token"),
  (#"\b\d{6,}-[A-Za-z0-9_-]{25,}\b"#, "a Reddit refresh token"),
]

let placeholder = #"placeholder|fixture|example|dummy|fake|redacted|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-"#

public func checkSecrets(files: [SourceFile]) -> [String] {
  var errors: [String] = []
  for file in files {
    for (number, line) in lines(file.text) {
      for (pattern, what) in secretPatterns {
        for match in matches(pattern, in: line) where firstMatch(placeholder, in: match[0], options: .caseInsensitive) == nil {
          errors.append("\(file.path):\(number): looks like \(what). Use an obvious placeholder; real Reddit credentials never go in the repo.")
        }
      }
    }
  }
  return errors
}

public func checkDocPaths(docs: [SourceFile], exists: (String) -> Bool) -> [String] {
  var errors: [String] = []
  for doc in docs {
    for (number, line) in lines(doc.text) {
      for match in matches(#"`((?:\.?[A-Za-z0-9_-]+/)+[A-Za-z0-9_.+-]*[A-Za-z0-9_])/?`"#, in: line) {
        let ref = match[1]
        guard let top = ref.components(separatedBy: "/").first, exists(top), !ref.contains("*"), !ref.contains("<") else { continue }
        let sibling = ((doc.path as NSString).deletingLastPathComponent as NSString).appendingPathComponent(ref)
        if !exists(ref), !exists(sibling) {
          errors.append("\(doc.path):\(number): `\(ref)` doesn't exist. Fix or delete the stale reference.")
        }
      }
    }
  }
  return errors
}

func ruleCounts(_ baseline: String) -> [String: Int] {
  let entries = (try? JSONSerialization.jsonObject(with: Data(baseline.utf8))) as? [[String: Any]] ?? []
  return entries.reduce(into: [:]) { counts, entry in
    if let rule = (entry["violation"] as? [String: Any])?["ruleIdentifier"] as? String {
      counts[rule, default: 0] += 1
    }
  }
}

public func checkBaselineRatchet(base: String, head: String, baseRef: String) -> [String] {
  let before = ruleCounts(base)
  return ruleCounts(head).sorted { $0.key < $1.key }.compactMap { rule, count in
    let gained = count - before[rule, default: 0]
    return gained > 0 ? ".swiftlint.baseline.json gained \(gained) '\(rule)' entries over \(baseRef). The baseline only shrinks: fix the new violations instead of recording them." : nil
  }
}

public func checkCommits(_ commits: [Commit]) -> [String] {
  let conventional = #"^(feat|fix|perf|refactor|docs|test|build|ci|chore|style|revert)(\([\w./-]+\))?!?: \S"#
  return commits.flatMap { commit -> [String] in
    var errors: [String] = []
    let label = "\(commit.sha.prefix(8)) '\(commit.subject)'"
    if firstMatch(conventional, in: commit.subject) == nil {
      errors.append("\(label): use a Conventional Commit subject, such as 'fix: show tall images whole'.")
    }
    if !commit.body.contains("Signed-off-by:") {
      errors.append("\(label): missing sign-off; commit with `git commit -s`.")
    }
    return errors
  }
}
