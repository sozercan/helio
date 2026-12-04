import Foundation

public struct Repo {
  public let root: URL
  public let baseRef: String

  public init(root: URL, baseRef: String) {
    self.root = root
    self.baseRef = baseRef
  }

  public static func current() throws -> Repo {
    let top = try run(["git", "rev-parse", "--show-toplevel"], in: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)).output
    let base = ProcessInfo.processInfo.environment["HELIO_BASE_REF"] ?? "origin/main"
    return Repo(root: URL(fileURLWithPath: top.trimmingCharacters(in: .whitespacesAndNewlines)), baseRef: base)
  }

  static func run(_ arguments: [String], in directory: URL) throws -> (status: Int32, output: String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = arguments
    process.currentDirectoryURL = directory
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: data, as: UTF8.self))
  }

  func git(_ arguments: String...) -> (status: Int32, output: String) {
    git(arguments)
  }

  func tracked(_ pathspecs: String...) -> [String] {
    git(["ls-files", "-z", "--"] + pathspecs).output.components(separatedBy: "\0").filter { !$0.isEmpty }
  }

  func git(_ arguments: [String]) -> (status: Int32, output: String) {
    (try? Repo.run(["git"] + arguments, in: root)) ?? (1, "")
  }

  func text(_ path: String) -> String {
    (try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)) ?? ""
  }

  func data(_ path: String) -> Data {
    (try? Data(contentsOf: root.appendingPathComponent(path))) ?? Data()
  }

  func files(_ paths: [String]) -> [SourceFile] {
    paths.map { SourceFile($0, text($0)) }
  }

  func exists(_ path: String) -> Bool {
    FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path)
  }

  var hasBase: Bool {
    git("rev-parse", "--verify", "--quiet", baseRef).status == 0
  }

  static let pbxproj = "App/Helio.xcodeproj/project.pbxproj"
  static let skipped: Set<String> = ["png", "jpg", "pdf", "json", "lottie", "mp4", "car"]

  public static let checks: [(name: String, run: (Repo) -> [String])] = [
    ("dependencies", { repo in
      checkDependencies(
        resolved: repo.files(["Package.resolved", "App/Helio.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"]),
        pbxproj: repo.text(pbxproj),
        allowed: parseList(repo.text("Tools/repo-check/allowed-dependencies.txt")),
      )
    }),
    ("hosts", { repo in
      checkHosts(sources: repo.files(repo.tracked("Sources/*.swift")), allowed: parseList(repo.text("Tools/repo-check/allowed-hosts.txt")))
    }),
    ("ui-tests", { repo in
      checkUITestsInProject(testFiles: repo.tracked("App/HelioUITests/*.swift"), pbxproj: repo.text(pbxproj))
    }),
    ("extension-dist", { repo in
      let entries = Set(repo.tracked("App/helio-everywhere/dist").map { $0.components(separatedBy: "/")[3] })
      return checkExtensionDist(distEntries: entries.sorted(), pbxproj: repo.text(pbxproj))
    }),
    ("mac-updater", { repo in
      checkMacUpdater(plugin: repo.text("Sources/HelioMacUpdater/HelioMacUpdater.swift"), caller: repo.text("Sources/HelioKit/globals/MacUpdater.swift"), pbxproj: repo.text(pbxproj))
    }),
    ("sparkle-key", { repo in
      checkSparkleKey(infoPlist: repo.data("App/Helio/Info.plist"))
    }),
    ("app-assets", { repo in
      let catalog = repo.root.appendingPathComponent("App/Helio/Assets.xcassets")
      let sets = (FileManager.default.enumerator(atPath: catalog.path)?.allObjects as? [String] ?? [])
        .map { ($0 as NSString).lastPathComponent }
        .filter { ["imageset", "colorset", "symbolset"].contains(($0 as NSString).pathExtension) }
        .map { ($0 as NSString).deletingPathExtension }
      return checkAppAssets(source: repo.text("Sources/HelioKit/globals/AppAssets.swift"), catalogSets: Set(sets))
    }),
    ("release-signing", { repo in
      checkReleaseSigning(workflow: repo.text(".github/workflows/release.yml"), entitlements: repo.data(".github/mac-release.entitlements"), keychainServicePlist: repo.data("App/HelioKeychainService/Info.plist"))
    }),
    ("background-tasks", { repo in
      checkBackgroundTasks(infoPlist: repo.data("App/Helio/Info.plist"), notifierSource: repo.text("Sources/HelioKit/models/Notifications/InboxNotifier.swift"))
    }),
    ("secrets", { repo in
      let paths = repo.tracked("Sources", "Tests", "Tools", "App/Helio", "App/HelioUITests", "App/helio-everywhere/src", ".github", "*.md")
        .filter { !skipped.contains(($0 as NSString).pathExtension.lowercased()) }
      return checkSecrets(files: repo.files(paths))
    }),
    ("doc-paths", { repo in
      let docs = (["AGENTS.md"] + repo.tracked("docs/*.md", "Tools/*.md", ".agents/skills/*/SKILL.md"))
        .filter { !$0.contains("autoreview") && repo.exists($0) }
      return checkDocPaths(docs: repo.files(docs), exists: repo.exists)
    }),
    ("baseline-ratchet", { repo in
      guard repo.hasBase else { return [] }
      let base = repo.git("show", "\(repo.baseRef):.swiftlint.baseline.json")
      guard base.status == 0 else { return [] }
      return checkBaselineRatchet(base: base.output, head: repo.text(".swiftlint.baseline.json"), baseRef: repo.baseRef)
    }),
    ("commits", { repo in
      guard repo.hasBase else { return [] }
      let log = repo.git("log", "--no-merges", "--format=%H%x00%s%x00%b%x01", "\(repo.baseRef)..HEAD").output
      let commits = log.components(separatedBy: "\u{1}").compactMap { entry -> Commit? in
        let fields = entry.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\0")
        return fields.count == 3 ? Commit(sha: fields[0], subject: fields[1], body: fields[2]) : nil
      }
      return checkCommits(commits)
    }),
  ]
}
