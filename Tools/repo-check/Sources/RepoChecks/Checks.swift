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
  public let signOffs: [String]

  public init(sha: String, subject: String, signOffs: [String]) {
    self.sha = sha
    self.subject = subject
    self.signOffs = signOffs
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

func pbxObject(_ id: String, in pbxproj: String) -> String? {
  firstMatch(#"(?s)\b\#(id) (?:/\* [^\n]*? \*/ )?= \{(.*?)\};"#, in: pbxproj)?[1]
}

func pbxTarget(_ name: String, in pbxproj: String) -> String? {
  guard let id = firstMatch(#"(\w+) /\* \#(name) \*/ = \{\s*isa = PBXNativeTarget;"#, in: pbxproj)?[1] else { return nil }
  return pbxObject(id, in: pbxproj)
}

func targetPhaseFiles(_ target: String, phase: String, in pbxproj: String) -> Set<String>? {
  guard let object = pbxTarget(target, in: pbxproj),
        let phases = firstMatch(#"buildPhases = \(([^)]*)\)"#, in: object)?[1],
        let id = firstMatch(#"(\w+) /\* \#(phase) \*/"#, in: phases)?[1],
        let files = pbxObject(id, in: pbxproj).flatMap({ firstMatch(#"files = \(([^)]*)\)"#, in: $0)?[1] })
  else { return nil }
  return Set(matches(#"(\w+) /\*"#, in: files).compactMap { entry -> String? in
    guard let ref = pbxObject(entry[1], in: pbxproj).flatMap({ firstMatch(#"fileRef = (\w+)"#, in: $0)?[1] }),
          let path = pbxObject(ref, in: pbxproj).flatMap({ firstMatch(#"\bpath = ("[^"]*"|[^;]+);"#, in: $0)?[1] })
    else { return nil }
    return (path.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) as NSString).lastPathComponent
  })
}

func targetBuildSettings(_ target: String, in pbxproj: String) -> [String] {
  guard let list = pbxTarget(target, in: pbxproj).flatMap({ firstMatch(#"buildConfigurationList = (\w+)"#, in: $0)?[1] }),
        let configurations = pbxObject(list, in: pbxproj).flatMap({ firstMatch(#"buildConfigurations = \(([^)]*)\)"#, in: $0)?[1] })
  else { return [] }
  return matches(#"(\w+) /\*"#, in: configurations).compactMap { pbxObject($0[1], in: pbxproj) }
}

func normalizedLocation(_ url: String) -> String {
  var location = url.lowercased()
  while location.hasSuffix("/") {
    location.removeLast()
  }
  return location.hasSuffix(".git") ? String(location.dropLast(4)) : location
}

public func parseList(_ text: String) -> Set<String> {
  Set(text.components(separatedBy: "\n").map { $0.components(separatedBy: "#")[0].trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
}

public func checkDependencies(resolved: [SourceFile], pbxproj: String, allowed: Set<String>) -> [String] {
  var errors: [String] = []
  let allowedLocations = Set(allowed.map(normalizedLocation))
  for file in resolved {
    let object = (try? JSONSerialization.jsonObject(with: Data(file.text.utf8))) as? [String: Any]
    guard let pins = object?["pins"] as? [[String: Any]] else {
      errors.append("\(file.path) is missing or isn't a Package.resolved file; resolve packages and commit it.")
      continue
    }
    let locations = pins.map { ($0["location"] as? String).map(normalizedLocation) ?? "(no location)" }
    for location in Set(locations).subtracting(allowedLocations).sorted() {
      errors.append("\(file.path): dependency \(location) isn't in Tools/repo-check/allowed-dependencies.txt. The app talks only to Reddit and the content a post points to: no analytics, crash reporting, ad or backend SDKs. If it's none of those, add its URL to the list.")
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
      for match in matches(#"https?://([A-Za-z0-9.-]+)|\bhost:\s*"([A-Za-z0-9.-]+\.[A-Za-z]+)""#, in: line) {
        var host = (match[1].isEmpty ? match[2] : match[1]).lowercased()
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
  guard let sources = targetPhaseFiles("HelioUITests", phase: "Sources", in: pbxproj) else {
    return ["App/Helio.xcodeproj has no HelioUITests target with a Sources phase, so the UI tests can't be checked."]
  }
  return testFiles.filter { !sources.contains(($0 as NSString).lastPathComponent) }.map {
    "\($0) isn't in the HelioUITests target's Sources. App/HelioUITests isn't a synced folder: add the file to the target."
  }
}

public func checkExtensionDist(distEntries: [String], pbxproj: String) -> [String] {
  guard let resources = targetPhaseFiles("helio-everywhere", phase: "Resources", in: pbxproj) else {
    return ["App/Helio.xcodeproj has no helio-everywhere target with a Resources phase, so the Safari extension's resources can't be checked."]
  }
  let names = Set(distEntries)
  var errors = names.subtracting(resources).sorted().map {
    "App/helio-everywhere/dist/\($0) isn't in the extension's Resources phase. Add it to the helio-everywhere target in App/Helio.xcodeproj, or delete it if the build no longer produces it."
  }
  errors += resources.subtracting(names).sorted().map {
    "The extension's Resources phase lists dist/\($0), which isn't committed. Commit what `npm run build` produces, or update the reference to its new name."
  }
  return errors
}

public func checkMacUpdater(plugin: String, caller: String, pbxproj: String) -> [String] {
  let exposed = Set(matches(#"@objc\s+(?:public\s+)?(?:func|var)\s+(\w+)\s*(\(\s*_)?"#, in: plugin).map { $0[2].isEmpty ? $0[1] : $0[1] + ":" })
  var called = Set(matches(#"NSSelectorFromString\("([^"]+)"\)"#, in: caller).map { $0[1] })
  called.formUnion(matches(#"Key\s*=\s*"(\w+)""#, in: caller).map { $0[1] })
  if let list = firstMatch(#"for name in \[([^\]]*)\]"#, in: caller) {
    called.formUnion(matches(#""(\w+:?)""#, in: list[1]).map { $0[1] })
  }
  var errors = called.subtracting(exposed).sorted().map {
    "MacUpdater calls '\($0)', which HelioMacUpdater doesn't expose with @objc. Keep the plugin's @objc names and MacUpdater in sync."
  }
  let settings = targetBuildSettings("HelioMacUpdater", in: pbxproj)
  if !plugin.contains("@objc(HelioMacUpdater)") || settings.isEmpty || !settings.allSatisfy({ $0.contains("INFOPLIST_KEY_NSPrincipalClass = HelioMacUpdater;") }) {
    errors.append("The updater plugin's principal class must stay @objc(HelioMacUpdater), matching INFOPLIST_KEY_NSPrincipalClass in every HelioMacUpdater build configuration in App/Helio.xcodeproj.")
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
  let signing = lines(workflow).map(\.line).filter { $0.contains("codesign --force") }
  if !workflow.contains(#"options="--options runtime""#) || !signing.allSatisfy({ $0.contains("$options") })
    || !signing.contains(where: { $0.contains("--deep") }) || !signing.contains(where: { $0.contains("--entitlements .github/mac-release.entitlements") })
  {
    errors.append(".github/workflows/release.yml must sign the embedded services (codesign --deep) and then the app with the release entitlements, with the hardened runtime ($options) on every codesign, and .github/mac-release.entitlements when the certificate is present (docs/adr/0006).")
  }
  let granted = plist(entitlements)
  if Set(granted.keys) != ["com.apple.security.personal-information.photos-library"] || granted.values.first as? Bool != true {
    errors.append(".github/mac-release.entitlements must hold only the Photos entitlement, set to true; anything else needs a provisioning profile the free certificate can't provide (docs/adr/0006).")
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

func redacted(_ text: String) -> String {
  secretPatterns.reduce(text) { text, secret in
    RegexCache.shared.regex(secret.pattern, []).map {
      $0.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: "[redacted]")
    } ?? text
  }
}

func secrets(in line: String) -> [String] {
  secretPatterns.flatMap { pattern, what in
    matches(pattern, in: line).filter { firstMatch(placeholder, in: $0[0], options: .caseInsensitive) == nil }.map { _ in what }
  }
}

public func checkSecrets(files: [SourceFile]) -> [String] {
  files.flatMap { file in
    lines(file.text).flatMap { number, line in
      secrets(in: line).map { "\(file.path):\(number): looks like \($0). Use an obvious placeholder; real Reddit credentials never go in the repo." }
    }
  }
}

/// `log` is `git log -p --diff-merges=remerge --format=%x01%H%n%B`: each commit's message, then its diff.
public func checkHistorySecrets(log: String) -> [String] {
  log.components(separatedBy: "\u{1}").filter { !$0.isEmpty }.flatMap { entry -> [String] in
    let entryLines = entry.components(separatedBy: "\n")
    let sha = String(entryLines[0].prefix(8))
    var place = "message"
    var inDiff = false
    var inHunk = false
    var found: [String] = []
    for line in entryLines.dropFirst() {
      if line.hasPrefix("diff --git ") || line.hasPrefix("diff --cc ") || line.hasPrefix("diff --combined ") {
        (inDiff, inHunk, place) = (true, false, "adds to a file")
        continue
      }
      if inDiff, !inHunk {
        if line.hasPrefix("+++ ") {
          var name = String(line.dropFirst(4))
          if name.hasPrefix("\""), name.hasSuffix("\"") {
            name = String(name.dropFirst().dropLast())
          }
          place = "adds to \(name.hasPrefix("b/") ? String(name.dropFirst(2)) : name)"
        }
        inHunk = line.hasPrefix("@@")
        continue
      }
      if inDiff, !(line.isEmpty || line.hasPrefix("+") || line.hasPrefix("-") || line.hasPrefix(" ") || line.hasPrefix("@@") || line.hasPrefix("\\")) {
        inHunk = false
        continue
      }
      let text = inDiff ? (line.hasPrefix("+") ? String(line.dropFirst()) : "") : line
      found += secrets(in: text).map { "commit \(sha) \(place): looks like \($0). Rewrite the commit so the value isn't in history, and rotate the credential." }
    }
    return found
  }
}

public func checkDocPaths(docs: [SourceFile], exists: (String) -> Bool) -> [String] {
  var errors: [String] = []
  for doc in docs {
    for (number, line) in lines(doc.text) {
      for match in matches(#"`((?:\.?[A-Za-z0-9_-][A-Za-z0-9_ -]*/)+[A-Za-z0-9_. +-]*[A-Za-z0-9_])/?`"#, in: line) {
        let ref = match[1]
        let directory = (doc.path as NSString).deletingLastPathComponent
        let sibling = (directory as NSString).appendingPathComponent(ref)
        guard let top = ref.components(separatedBy: "/").first, !ref.contains("*"), !ref.contains("<"),
              exists(top) || exists((directory as NSString).appendingPathComponent(top))
        else { continue }
        if !exists(ref), !exists(sibling) {
          errors.append("\(doc.path):\(number): `\(ref)` doesn't exist. Fix or delete the stale reference.")
        }
      }
    }
  }
  return errors
}

struct BaselineEntry: Hashable, Comparable {
  let rule: String
  let file: String
  let text: String

  static func < (lhs: BaselineEntry, rhs: BaselineEntry) -> Bool {
    (lhs.rule, lhs.file, lhs.text) < (rhs.rule, rhs.file, rhs.text)
  }
}

func baselineEntries(_ baseline: String) -> [BaselineEntry: Int] {
  let entries = (try? JSONSerialization.jsonObject(with: Data(baseline.utf8))) as? [[String: Any]] ?? []
  return entries.reduce(into: [:]) { counts, entry in
    let violation = entry["violation"] as? [String: Any]
    guard let rule = violation?["ruleIdentifier"] as? String else { return }
    let file = (violation?["location"] as? [String: Any])?["file"] as? String ?? ""
    counts[BaselineEntry(rule: rule, file: file, text: (entry["text"] as? String ?? "").trimmingCharacters(in: .whitespaces)), default: 0] += 1
  }
}

public func checkBaselineRatchet(base: String, head: String, baseRef: String) -> [String] {
  let before = baselineEntries(base)
  return baselineEntries(head).sorted { $0.key < $1.key }.compactMap { entry, count in
    count > before[entry, default: 0] ? ".swiftlint.baseline.json gained a '\(entry.rule)' entry in \(entry.file) over \(baseRef): `\(redacted(entry.text))`. The baseline only shrinks: fix the new violation instead of recording it." : nil
  }
}

public func checkCommits(_ commits: [Commit]) -> [String] {
  let conventional = #"^(feat|fix|perf|refactor|docs|test|build|ci|chore|style|revert)(\([\w./-]+\))?!?: \S"#
  return commits.flatMap { commit -> [String] in
    var errors: [String] = []
    let label = "\(commit.sha.prefix(8)) '\(redacted(commit.subject))'"
    if firstMatch(conventional, in: commit.subject) == nil {
      errors.append("\(label): use a Conventional Commit subject, such as 'fix: show tall images whole'.")
    }
    if !commit.signOffs.contains(where: { firstMatch(#"^\S.* <[^@\s<>]+@[^@\s<>]+>$"#, in: $0.trimmingCharacters(in: .whitespaces)) != nil }) {
      errors.append("\(label): missing sign-off; commit with `git commit -s`.")
    }
    return errors
  }
}
