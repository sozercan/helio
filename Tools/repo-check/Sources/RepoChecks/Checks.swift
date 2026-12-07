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
  firstMatch(#"(?s)\b\#(id) (?:/\* (?:[^*\n]|\*(?!/))* \*/ )?= \{(.*?)\};"#, in: pbxproj)?[1]
}

/// The body of a `key = ( … );` list; comments may contain parentheses.
func pbxList(_ key: String, in object: String) -> String? {
  firstMatch(#"\b\#(key) = \(((?:/\*(?:[^*]|\*(?!/))*\*/|"[^"]*"|[^)])*)\);"#, in: object)?[1]
}

func pbxTarget(_ name: String, in pbxproj: String) -> String? {
  guard let id = firstMatch(#"(\w+) /\* \#(name) \*/ = \{\s*isa = PBXNativeTarget;"#, in: pbxproj)?[1] else { return nil }
  return pbxObject(id, in: pbxproj)
}

/// Repository paths of a target phase's files, plus the names of entries that don't resolve inside the project.
func targetPhaseFiles(_ target: String, phase: String, in pbxproj: String) -> (paths: Set<String>, unresolved: [String])? {
  guard let object = pbxTarget(target, in: pbxproj),
        let phases = pbxList("buildPhases", in: object),
        let id = firstMatch(#"(\w+) /\* \#(phase) \*/"#, in: phases)?[1],
        let files = pbxObject(id, in: pbxproj).flatMap({ pbxList("files", in: $0) })
  else { return nil }
  let parents = pbxGroupParents(pbxproj)
  var paths: Set<String> = []
  var unresolved: [String] = []
  for entry in matches(#"(\w+) /\* ((?:[^*]|\*(?!/))*?) \*/"#, in: files) {
    if let path = pbxObject(entry[1], in: pbxproj).flatMap({ firstMatch(#"fileRef = (\w+)"#, in: $0)?[1] }).flatMap({ pbxRepoPath($0, parents: parents, in: pbxproj) }) {
      paths.insert(path)
    } else {
      unresolved.append(entry[2])
    }
  }
  return (paths, unresolved.sorted())
}

func unresolvedEntries(_ names: [String], target: String) -> [String] {
  names.map { "App/Helio.xcodeproj: '\($0)' in the \(target) target doesn't resolve to a file in the repository (an absolute or build-relative reference?). Reference it relative to its group." }
}

func pbxValue(_ key: String, in object: String) -> String? {
  firstMatch(#"\b\#(key) = ("[^"]*"|[^;]+);"#, in: object)?[1].trimmingCharacters(in: CharacterSet(charactersIn: "\""))
}

func pbxGroupParents(_ pbxproj: String) -> [String: String] {
  var parents: [String: String] = [:]
  for group in matches(#"(?s)(\w+) (?:/\* (?:[^*\n]|\*(?!/))* \*/ )?= \{\s*isa = (?:PBXGroup|PBXVariantGroup);(.*?)\};"#, in: pbxproj) {
    for child in matches(#"(\w+) /\*"#, in: pbxList("children", in: group[2]) ?? "") {
      parents[child[1]] = group[1]
    }
  }
  return parents
}

/// The repository path of a file reference, following its groups up to the project directory (App/).
func pbxRepoPath(_ ref: String, parents: [String: String], in pbxproj: String) -> String? {
  var components: [String] = []
  var current: String? = ref
  while let id = current, let object = pbxObject(id, in: pbxproj) {
    if let path = pbxValue("path", in: object) {
      components.insert(path, at: 0)
    }
    let tree = pbxValue("sourceTree", in: object) ?? "<group>"
    if tree == "SOURCE_ROOT" {
      break
    }
    guard tree == "<group>" else { return nil }
    current = parents[id]
  }
  var resolved: [String] = []
  for component in (["App"] + components).flatMap({ $0.components(separatedBy: "/") }) where !component.isEmpty && component != "." {
    if component == "..", !resolved.isEmpty {
      resolved.removeLast()
    } else {
      resolved.append(component)
    }
  }
  return resolved.joined(separator: "/")
}

func targetBuildSettings(_ target: String, in pbxproj: String) -> [String] {
  guard let list = pbxTarget(target, in: pbxproj).flatMap({ firstMatch(#"buildConfigurationList = (\w+)"#, in: $0)?[1] }),
        let configurations = pbxObject(list, in: pbxproj).flatMap({ pbxList("buildConfigurations", in: $0) })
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

/// The host of a package location, the only part of it safe to print: credentials can sit in userinfo, the path or the query.
func locationHost(_ location: String) -> String {
  matches(#"^(?:[a-z][a-z0-9+.-]*://)?+(?:[^/@?#]*@)?+([a-z0-9.-]+)(?=[:/?#]|$)"#, in: location).first?[1] ?? "unknown host"
}

/// The raw manifest text from each mention of `binaryTarget`, comments included, up to the next one or the next target declaration.
func binaryTargetDeclarations(_ manifest: String) -> [String] {
  let source = manifest
  let ns = source as NSString
  let starts = (RegexCache.shared.regex(#"\bbinaryTarget\b"#, [])?.matches(in: source, range: NSRange(location: 0, length: ns.length)) ?? []).map(\.range.location)
  let bounds = (RegexCache.shared.regex(#"\bbinaryTarget\b|\.(?:target|executableTarget|testTarget|plugin|macro|systemLibrary)\s*\("#, [])?.matches(in: source, range: NSRange(location: 0, length: ns.length)) ?? []).map(\.range.location)
  return starts.map { start in
    let end = bounds.first { $0 > start } ?? ns.length
    return ns.substring(with: NSRange(location: start, length: end - start))
  }
}

public func checkDependencies(resolved: [SourceFile], manifest: String, pbxproj: String, allowed: Set<String>) -> [String] {
  var errors: [String] = []
  let allowedLocations = Set(allowed.map(normalizedLocation))
  for target in binaryTargetDeclarations(manifest) where firstMatch(#"\burl\b"#, in: target) != nil || firstMatch(#"\bpath\s*:"#, in: target) == nil {
    errors.append("A package manifest (Package.swift or Package@swift-*.swift) declares, or may declare, a remote binary target; only the local `path:` form is allowed. Binary artifacts download outside Package.resolved and can't be reviewed like source, so the app doesn't use them: depend on a source package instead, or change Tools/repo-check deliberately if one is unavoidable.")
  }
  for file in resolved {
    let object = (try? JSONSerialization.jsonObject(with: Data(file.text.utf8))) as? [String: Any]
    guard let pins = object?["pins"] as? [[String: Any]] else {
      errors.append("\(file.path) is missing or isn't a Package.resolved file; resolve packages and commit it.")
      continue
    }
    var reported: Set<String> = []
    for (index, pin) in pins.enumerated() {
      let location = (pin["location"] as? String).map(normalizedLocation) ?? "(no location)"
      guard !allowedLocations.contains(location), reported.insert(location).inserted else {
        continue
      }
      errors.append("\(file.path): the dependency at pins[\(index)] (on \(locationHost(location))) isn't in Tools/repo-check/allowed-dependencies.txt. The app talks only to Reddit and the content a post points to: no analytics, crash reporting, ad or backend SDKs. If it's none of those, add its URL to the list.")
    }
  }
  if firstMatch(#"\.package\s*\(\s*(?:name:\s*"[^"]*"\s*,\s*)?path:"#, in: manifest) != nil
    || matches(#"isa = XCLocalSwiftPackageReference;\s*relativePath = ("[^"]*"|[^;]+);"#, in: pbxproj).contains(where: { $0[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"")) != ".." })
  {
    errors.append("The app depends on a local package other than the repository root. Its manifest isn't checked for dependencies or remote binary targets, so fold it into Package.swift or add it as a reviewed remote package.")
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
      for match in matches(#"https?://(?:[^\s/@"]*@)?([A-Za-z0-9.-]+)|\bhost\s*(?::|=|\?\?)\s*"([A-Za-z0-9.-]+\.[A-Za-z]+)""#, in: line) {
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
  guard let (sources, unresolved) = targetPhaseFiles("HelioUITests", phase: "Sources", in: pbxproj) else {
    return ["App/Helio.xcodeproj has no HelioUITests target with a Sources phase, so the UI tests can't be checked."]
  }
  return unresolvedEntries(unresolved, target: "HelioUITests") + testFiles.filter { !sources.contains($0) }.map {
    "\($0) isn't in the HelioUITests target's Sources. App/HelioUITests isn't a synced folder: add the file to the target."
  }
}

public func checkExtensionDist(distEntries: [String], pbxproj: String) -> [String] {
  guard let (resources, unresolved) = targetPhaseFiles("helio-everywhere", phase: "Resources", in: pbxproj) else {
    return ["App/Helio.xcodeproj has no helio-everywhere target with a Resources phase, so the Safari extension's resources can't be checked."]
  }
  let committed = Set(distEntries.map { "App/helio-everywhere/dist/\($0)" })
  var errors = unresolvedEntries(unresolved, target: "helio-everywhere") + committed.subtracting(resources).sorted().map {
    "\($0) isn't in the extension's Resources phase. Add it to the helio-everywhere target in App/Helio.xcodeproj, or delete it if the build no longer produces it."
  }
  errors += resources.subtracting(committed).sorted().map {
    "The extension's Resources phase lists \($0), which isn't committed in App/helio-everywhere/dist. Bundle what `npm run build` produces there, not src/, and update references to renamed files."
  }
  return errors
}

/// The Objective-C selectors of the `@objc` methods and properties in `source`, derived from every argument label the way Swift exposes them.
func objcSelectors(_ source: String) -> Set<String> {
  let ns = source as NSString
  let declarations = RegexCache.shared.regex(#"@objc\s+(?:public\s+)?(func|var)\s+(\w+)\s*"#, [])?.matches(in: source, range: NSRange(location: 0, length: ns.length)) ?? []
  return Set(declarations.compactMap { match -> String? in
    let name = ns.substring(with: match.range(at: 2))
    guard ns.substring(with: match.range(at: 1)) == "func" else { return name }
    var index = match.range.location + match.range.length
    guard index < ns.length, ns.character(at: index) == 0x28 else { return nil }
    var depth = 0
    var parameters: [String] = []
    var current = ""
    while index < ns.length {
      let character = ns.substring(with: NSRange(location: index, length: 1))
      index += 1
      switch character {
      case "(", "[", "<":
        depth += 1
        if depth == 1 {
          continue
        }
      case ")", "]", ">" where !(character == ">" && current.hasSuffix("-")):
        depth -= 1
        if depth == 0 {
          break
        }
      case "," where depth == 1:
        parameters.append(current)
        current = ""
        continue
      default:
        break
      }
      if depth == 0 {
        break
      }
      current += character
    }
    parameters.append(current)
    let labels = parameters.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.map {
      String($0.prefix { !$0.isWhitespace && $0 != ":" })
    }
    guard let first = labels.first else { return name }
    let head = first == "_" ? name + ":" : name + "With" + first.prefix(1).uppercased() + first.dropFirst() + ":"
    return head + labels.dropFirst().map { ($0 == "_" ? "" : $0) + ":" }.joined()
  })
}

public func checkMacUpdater(plugin: String, caller: String, pbxproj: String) -> [String] {
  let exposed = objcSelectors(plugin)
  var called = Set(matches(#"NSSelectorFromString\("([^"]+)"\)"#, in: caller).map { $0[1] })
  called.formUnion(matches(#"Key\s*=\s*"(\w+)""#, in: caller).map { $0[1] })
  if let list = firstMatch(#"for name in \[([^\]]*)\]"#, in: caller) {
    called.formUnion(matches(#""(\w+:?)""#, in: list[1]).map { $0[1] })
  }
  var errors = called.subtracting(exposed).sorted().map {
    "MacUpdater calls '\($0)', which HelioMacUpdater doesn't expose with @objc. Keep the plugin's @objc names and MacUpdater in sync."
  }
  for key in Set(matches(#"Key\s*=\s*"(\w+)""#, in: caller).map { $0[1] }).sorted() where caller.contains("setValue(") {
    guard let declaration = firstMatch(#"(?s)@objc\s+(?:public\s+)?var\s+\#(key)\b([^\n]*)(.*?)(?=@objc|\z)"#, in: plugin) else { continue }
    let computed = declaration[1].contains("{")
    if computed, firstMatch(#"\bset\b"#, in: declaration[2]) == nil {
      errors.append("MacUpdater writes '\(key)' with setValue(forKey:), but HelioMacUpdater's property has no setter, so toggling it raises an exception. Give it a set block.")
    }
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
  let active = lines(workflow).map { $0.line.trimmingCharacters(in: .whitespaces) }.filter { !$0.hasPrefix("#") }
  let signing = active.filter { $0.contains("codesign --force") }
  let deep = signing.firstIndex { $0.contains("--deep") && !$0.contains("--entitlements") }
  let app = signing.lastIndex { !$0.contains("--deep") && $0.contains("--entitlements .github/mac-release.entitlements") }
  if !active.contains(where: { $0.contains(#"options="--options runtime""#) }) || !signing.allSatisfy({ $0.contains("$options") })
    || deep == nil || app == nil || deep! > app! || app != signing.indices.last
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

/// `log` is `git log -p --diff-merges=remerge --format=%x01%H%n%B%x02`: each commit's message, then its diff.
public func checkHistorySecrets(log: String) -> [String] {
  log.components(separatedBy: "\u{1}").filter { !$0.isEmpty }.flatMap { entry -> [String] in
    let parts = entry.components(separatedBy: "\u{2}")
    let messageLines = parts[0].components(separatedBy: "\n")
    let sha = String(messageLines[0].prefix(8))
    let report = { (place: String, kind: String) in "commit \(sha) \(place): looks like \(kind). Rewrite the commit so the value isn't in history, and rotate the credential." }
    var found = messageLines.dropFirst().flatMap { secrets(in: $0).map { report("message", $0) } }
    var place = "adds to a file"
    var inHunk = false
    for line in parts.dropFirst().joined(separator: "\u{2}").components(separatedBy: "\n") {
      if line.hasPrefix("diff --git ") || line.hasPrefix("diff --cc ") || line.hasPrefix("diff --combined ") {
        (inHunk, place) = (false, "adds to a file")
      } else if !inHunk {
        if line.hasPrefix("+++ ") {
          var name = String(line.dropFirst(4))
          if name.hasPrefix("\""), name.hasSuffix("\"") {
            name = String(name.dropFirst().dropLast())
          }
          place = "adds to \(name.hasPrefix("b/") ? String(name.dropFirst(2)) : name)"
        }
        inHunk = line.hasPrefix("@@")
      } else if !(line.isEmpty || line.hasPrefix("+") || line.hasPrefix("-") || line.hasPrefix(" ") || line.hasPrefix("@@") || line.hasPrefix("\\")) {
        inHunk = false
      } else if line.hasPrefix("+") {
        found += secrets(in: String(line.dropFirst())).map { report(place, $0) }
      }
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

func baselineEntries(_ baseline: String) -> [BaselineEntry: Int]? {
  guard let entries = (try? JSONSerialization.jsonObject(with: Data(baseline.utf8))) as? [[String: Any]] else { return nil }
  return entries.reduce(into: [:]) { counts, entry in
    let violation = entry["violation"] as? [String: Any]
    guard let rule = violation?["ruleIdentifier"] as? String else { return }
    let file = (violation?["location"] as? [String: Any])?["file"] as? String ?? ""
    counts[BaselineEntry(rule: rule, file: file, text: (entry["text"] as? String ?? "").trimmingCharacters(in: .whitespaces)), default: 0] += 1
  }
}

public func checkBaselineRatchet(base: String, head: String, baseRef: String) -> [String] {
  guard let before = baselineEntries(base) else {
    return [".swiftlint.baseline.json at \(baseRef) isn't a valid baseline, so the ratchet can't compare against it."]
  }
  guard let after = baselineEntries(head) else {
    return [".swiftlint.baseline.json isn't valid JSON baseline output. Regenerate it with `swiftlint lint --write-baseline .swiftlint.baseline.json`, or fix the merge that broke it."]
  }
  return after.sorted { $0.key < $1.key }.compactMap { entry, count in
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
