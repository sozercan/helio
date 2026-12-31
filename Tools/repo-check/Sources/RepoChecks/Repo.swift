import Foundation

public enum RepoError: Error, CustomStringConvertible {
  case notInRepository

  public var description: String {
    "repo-check must run inside the Helio Git checkout, and `git rev-parse --show-toplevel` failed here."
  }
}

public struct Repo {
  public let root: URL
  public let baseRef: String
  public let baseRequired: Bool

  public init(root: URL, baseRef: String, baseRequired: Bool) {
    self.root = root
    self.baseRef = baseRef
    self.baseRequired = baseRequired
  }

  public static func current() throws -> Repo {
    let lookup = try run(["git", "rev-parse", "--show-toplevel"], in: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
    let top = lookup.output.trimmingCharacters(in: .whitespacesAndNewlines)
    guard lookup.status == 0, !top.isEmpty else {
      throw RepoError.notInRepository
    }
    let configured = ProcessInfo.processInfo.environment["HELIO_BASE_REF"] ?? ""
    let isSet = !configured.isEmpty && configured.contains { $0 != "0" }
    return Repo(root: URL(fileURLWithPath: top), baseRef: isSet ? configured : "origin/main", baseRequired: isSet)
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
    git("rev-parse", "--verify", "--quiet", "\(baseRef)^{commit}").status == 0
  }

  func withBase(_ check: () -> [String]) -> [String] {
    if hasBase {
      return check()
    }
    return baseRequired ? ["HELIO_BASE_REF '\(baseRef)' isn't a commit in this checkout, so the baseline and commit checks can't run. Fetch it, or unset HELIO_BASE_REF to skip them locally."] : []
  }

  static let pbxproj = "App/Helio.xcodeproj/project.pbxproj"
  static let skipped: Set<String> = ["png", "jpg", "pdf", "lottie", "mp4", "mov", "car"]

  public static let checks: [(name: String, run: (Repo) -> [String])] = [
    ("dependencies", { repo in
      checkDependencies(
        resolved: repo.files(["Package.resolved", "App/Helio.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"]),
        manifest: repo.tracked("Package.swift", "Package@*.swift", "Core/Package.swift", "Core/Package@*.swift").map(repo.text).joined(separator: "\n"),
        pbxproj: repo.text(pbxproj),
        allowed: parseList(repo.text("Tools/repo-check/allowed-dependencies.txt")),
      )
    }),
    ("hosts", { repo in
      checkHosts(sources: repo.files(repo.tracked("Sources/*.swift", "Core/Sources/*.swift")), allowed: parseList(repo.text("Tools/repo-check/allowed-hosts.txt")))
    }),
    ("ui-tests", { repo in
      checkUITestsInProject(testFiles: repo.tracked("App/HelioUITests/*.swift"), pbxproj: repo.text(pbxproj))
    }),
    ("extension-dist", { repo in
      let entries = Set(repo.tracked("App/helio-everywhere/dist").map { $0.components(separatedBy: "/")[3] })
      return checkExtensionDist(distEntries: entries.sorted(), pbxproj: repo.text(pbxproj))
    }),
    ("mac-updater", { repo in
      checkMacUpdater(plugin: repo.text("Sources/HelioMacUpdater/HelioMacUpdater.swift"), pbxproj: repo.text(pbxproj))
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
      let paths = repo.tracked("Sources", "Tests", "Core", "Tools", "App", ".github", "*.md")
        .filter { !skipped.contains(($0 as NSString).pathExtension.lowercased()) }
      return checkSecrets(files: repo.files(paths))
    }),
    ("history-secrets", { repo in
      repo.withBase {
        let log = repo.git("-c", "diff.suppressBlankEmpty=false", "log", "-p", "--no-color", "--no-ext-diff", "--no-textconv", "--diff-merges=remerge", "--format=%x01%H%n%B%x02", "\(repo.baseRef)..HEAD")
        return log.status == 0 ? checkHistorySecrets(log: log.output) : ["git log -p \(repo.baseRef)..HEAD failed, so incoming commits weren't scanned for secrets."]
      }
    }),
    ("doc-paths", { repo in
      let docs = (["AGENTS.md", "README.md", "CONTRIBUTING.md"] + repo.tracked("docs/*.md", "Tools/*.md")).filter(repo.exists)
      return checkDocPaths(docs: repo.files(docs), exists: repo.exists)
    }),
    ("baseline-ratchet", { repo in
      repo.withBase {
        let path = ".swiftlint.baseline.json"
        let inBase = repo.git("cat-file", "-e", "\(repo.baseRef):\(path)").status == 0
        let base = inBase ? repo.git("show", "\(repo.baseRef):\(path)") : (status: 0, output: "[]")
        guard base.status == 0 else { return ["Couldn't read \(path) at \(repo.baseRef), so the baseline ratchet didn't run."] }
        return checkBaselineRatchet(base: base.output, head: repo.exists(path) ? repo.text(path) : "[]", baseRef: repo.baseRef)
      }
    }),
    ("commits", { repo in
      repo.withBase {
        let format = "--format=%H%x00%s%x00%(trailers:key=Signed-off-by,valueonly,separator=%x02)%x01"
        let log = repo.git("log", "--no-merges", format, "\(repo.baseRef)..HEAD")
        guard log.status == 0 else { return ["git log \(repo.baseRef)..HEAD failed, so commit messages weren't checked."] }
        let commits = log.output.components(separatedBy: "\u{1}").compactMap { entry -> Commit? in
          let fields = entry.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\0")
          guard fields.count == 3 else { return nil }
          return Commit(sha: fields[0], subject: fields[1], signOffs: fields[2].components(separatedBy: "\u{2}").filter { !$0.isEmpty })
        }
        return checkCommits(commits)
      }
    }),
  ]
}
