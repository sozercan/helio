import Foundation
import RepoChecks

let requested = Array(CommandLine.arguments.dropFirst())
let available = Repo.checks.map(\.name)
let unknown = requested.filter { !available.contains($0) }
guard unknown.isEmpty else {
  print("unknown checks: \(unknown.joined(separator: ", ")); available: \(available.joined(separator: ", "))")
  exit(2)
}

let repo: Repo
do {
  repo = try Repo.current()
} catch {
  print("repo-check: \(error)")
  exit(2)
}

var failed = 0
for check in Repo.checks where requested.isEmpty || requested.contains(check.name) {
  for error in check.run(repo) {
    print("[\(check.name)] \(error)")
    failed += 1
  }
}

print(failed == 0 ? "repo-check: ok" : "repo-check: \(failed) problem(s)")
exit(failed == 0 ? 0 : 1)
