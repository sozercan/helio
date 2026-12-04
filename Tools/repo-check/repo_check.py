#!/usr/bin/env python3
"""Repository invariants that SwiftLint and the compiler can't see.

Each check prints what is wrong and how to fix it. Run with no arguments for every
check, or name checks to run a subset. `commits` and `baseline-ratchet` compare
against a base ref (HELIO_BASE_REF, default origin/main) and skip when it's missing.
"""

import json
import os
import plistlib
import re
import subprocess
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
PBXPROJ = ROOT / "App/Helio.xcodeproj/project.pbxproj"
BASE_REF = os.environ.get("HELIO_BASE_REF", "origin/main")

SPARKLE_PUBLIC_KEY = "5Ys5Cl90cw7hnmE1jvCj5qNZGDHyJ4ikhS5d3JyS+OU="


def git(*args, check=True):
  result = subprocess.run(["git", "-C", str(ROOT), *args], capture_output=True, text=True)
  if check and result.returncode != 0:
    raise RuntimeError(result.stderr.strip())
  return result.stdout


def tracked(*pathspecs):
  return [ROOT / p for p in git("ls-files", "-z", "--", *pathspecs).split("\0") if p]


def read_list(name):
  lines = (HERE / name).read_text().splitlines()
  return {line.split("#", 1)[0].strip() for line in lines} - {""}


def base_available():
  return subprocess.run(["git", "-C", str(ROOT), "rev-parse", "--verify", "--quiet", BASE_REF], capture_output=True).returncode == 0


def check_dependencies():
  allowed = read_list("allowed-dependencies.txt")
  errors = []
  for resolved in ["Package.resolved", "App/Helio.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"]:
    pins = {pin["identity"] for pin in json.loads((ROOT / resolved).read_text())["pins"]}
    for identity in sorted(pins - allowed):
      errors.append(f"{resolved}: dependency '{identity}' isn't in Tools/repo-check/allowed-dependencies.txt. The app talks only to Reddit and the content a post points to: no analytics, crash reporting, ad or backend SDKs. If it's none of those, add it to the list.")
  if "XCRemoteSwiftPackageReference" in PBXPROJ.read_text():
    errors.append("App/Helio.xcodeproj declares a remote Swift package. Add dependencies in Package.swift instead.")
  return errors


URL_HOST = re.compile(r"https?://([A-Za-z0-9.-]+)")


def check_hosts():
  allowed = read_list("allowed-hosts.txt")
  errors = []
  for path in tracked("Sources/*.swift"):
    for number, line in enumerate(path.read_text().splitlines(), 1):
      for host in URL_HOST.findall(line):
        host = host.lower().rstrip(".")
        if host.startswith("gql") and host.endswith("reddit.com"):
          errors.append(f"{path.relative_to(ROOT)}:{number}: Reddit's private GraphQL API ({host}) is off limits; use the OAuth REST API at oauth.reddit.com.")
        elif host not in allowed:
          errors.append(f"{path.relative_to(ROOT)}:{number}: host '{host}' isn't in Tools/repo-check/allowed-hosts.txt. The app's own services are Reddit's OAuth and API endpoints only; content hosts are fine when they serve what the user is viewing. Add it to the list if it is one of those.")
  return errors


def check_ui_tests_in_project():
  project = PBXPROJ.read_text()
  return [
    f"{path.relative_to(ROOT)} isn't in App/Helio.xcodeproj. App/HelioUITests isn't a synced folder: add the file to the HelioUITests target."
    for path in tracked("App/HelioUITests/*.swift")
    if f"path = {path.name};" not in project and f'path = "{path.name}";' not in project
  ]


def check_extension_dist():
  project = PBXPROJ.read_text()
  dist = ROOT / "App/helio-everywhere/dist"
  errors = []
  names = sorted({p.relative_to(dist).parts[0] for p in tracked("App/helio-everywhere/dist")})
  for name in names:
    if f"path = {name};" not in project and f'path = "{name}";' not in project:
      errors.append(f"App/helio-everywhere/dist/{name} isn't in the extension's Resources phase. Add it to App/Helio.xcodeproj, or delete it if the build no longer produces it.")
  referenced = set(re.findall(r'path = "?([^";]+\.[0-9a-f]{8}\.[a-z]+)"?;', project))
  for name in sorted(referenced - set(names)):
    errors.append(f"App/Helio.xcodeproj references dist/{name}, which isn't committed. Update the file reference to the name `npm run build` produces.")
  return errors


def check_mac_updater_selectors():
  plugin = (ROOT / "Sources/HelioMacUpdater/HelioMacUpdater.swift").read_text()
  caller = (ROOT / "Sources/HelioKit/globals/MacUpdater.swift").read_text()
  exposed = {f"{m.group(1)}:" if m.group(2) else m.group(1) for m in re.finditer(r"@objc\s+(?:public\s+)?(?:func|var)\s+(\w+)\s*(\(\s*_)?", plugin)}
  errors = [
    f"MacUpdater calls '{name}', which HelioMacUpdater doesn't expose with @objc. Keep the plugin's @objc names and MacUpdater in sync."
    for name in sorted(set(re.findall(r'NSSelectorFromString\("([^"]+)"\)', caller)) | set(re.findall(r'"(\w+:?)"', caller.split("for name in [", 1)[-1].split("]", 1)[0])))
    if name not in exposed
  ]
  if "@objc(HelioMacUpdater)" not in plugin or "INFOPLIST_KEY_NSPrincipalClass = HelioMacUpdater;" not in PBXPROJ.read_text():
    errors.append("The updater plugin's principal class must stay @objc(HelioMacUpdater), matching INFOPLIST_KEY_NSPrincipalClass in App/Helio.xcodeproj.")
  return errors


def check_sparkle_key():
  info = plistlib.loads((ROOT / "App/Helio/Info.plist").read_bytes())
  if info.get("SUPublicEDKey") != SPARKLE_PUBLIC_KEY:
    return ["App/Helio/Info.plist: SUPublicEDKey changed or is missing. Installed Mac builds trust only updates signed with the key they shipped with; never change or drop it."]
  return []


def check_app_assets():
  source = (ROOT / "Sources/HelioKit/globals/AppAssets.swift").read_text()
  catalog = ROOT / "App/Helio/Assets.xcassets"
  sets = {p.stem for p in catalog.rglob("*") if p.suffix in {".imageset", ".colorset", ".symbolset"}}
  return [
    f"Sources/HelioKit/globals/AppAssets.swift declares '{name}', which isn't in App/Helio/Assets.xcassets."
    for name in sorted(set(re.findall(r'(?:Image|Color)Resource\(name: "([^"]+)"', source)))
    if name not in sets
  ]


SECRET_PATTERNS = [
  (re.compile(r"reddit_session[\"'=: ]+[A-Za-z0-9%._-]{20,}"), "a Reddit session cookie"),
  (re.compile(r"token_v2[\"'=: ]+[A-Za-z0-9%._-]{20,}"), "a Reddit token_v2 cookie"),
  (re.compile(r"\beyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"), "a JWT bearer token"),
  (re.compile(r"\b\d{6,}-[A-Za-z0-9_-]{25,}\b"), "a Reddit refresh token"),
]


PLACEHOLDER = re.compile(r"placeholder|fixture|example|dummy|fake|redacted|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-", re.IGNORECASE)


def check_secrets():
  errors = []
  for path in tracked("Sources", "Tests", "Tools", "App/Helio", "App/HelioUITests", "App/helio-everywhere/src", ".github", "*.md"):
    if path.suffix in {".png", ".jpg", ".pdf", ".json", ".lottie", ".mp4", ".car"} or path.is_dir():
      continue
    try:
      text = path.read_text()
    except (UnicodeDecodeError, FileNotFoundError):
      continue
    for pattern, what in SECRET_PATTERNS:
      for match in pattern.finditer(text):
        if PLACEHOLDER.search(match.group(0)):
          continue
        number = text.count("\n", 0, match.start()) + 1
        errors.append(f"{path.relative_to(ROOT)}:{number}: looks like {what}. Use an obvious placeholder; real Reddit credentials never go in the repo.")
  return errors


DOC_PATH = re.compile(r"`((?:\.?[A-Za-z0-9_-]+/)+[A-Za-z0-9_.+-]*[A-Za-z0-9_])/?`")


def check_doc_paths():
  docs = [ROOT / "AGENTS.md", *tracked("docs/*.md", "Tools/*.md"), *tracked(".agents/skills/*/SKILL.md")]
  errors = []
  for doc in docs:
    if not doc.exists() or "autoreview" in doc.parts:
      continue
    for number, line in enumerate(doc.read_text().splitlines(), 1):
      for ref in DOC_PATH.findall(line):
        if not (ROOT / ref.split("/", 1)[0]).exists() or "*" in ref or "<" in ref:
          continue
        if not (ROOT / ref).exists() and not (doc.parent / ref).exists():
          errors.append(f"{doc.relative_to(ROOT)}:{number}: `{ref}` doesn't exist. Fix or delete the stale reference.")
  return errors


def check_baseline_ratchet():
  if not base_available():
    return []
  base = git("show", f"{BASE_REF}:.swiftlint.baseline.json", check=False)
  if not base:
    return []
  count = lambda entries: Counter(entry["violation"]["ruleIdentifier"] for entry in entries)
  before, after = count(json.loads(base)), count(json.loads((ROOT / ".swiftlint.baseline.json").read_text()))
  return [
    f".swiftlint.baseline.json gained {after[rule] - before[rule]} '{rule}' entries over {BASE_REF}. The baseline only shrinks: fix the new violations instead of recording them."
    for rule in sorted(after)
    if after[rule] > before[rule]
  ]


CONVENTIONAL = re.compile(r"^(feat|fix|perf|refactor|docs|test|build|ci|chore|style|revert)(\([\w./-]+\))?!?: \S")


def check_commits():
  if not base_available():
    return []
  errors = []
  for entry in git("log", "--format=%H%x00%s%x00%b%x01", f"{BASE_REF}..HEAD", "--no-merges").split("\x01"):
    if not entry.strip():
      continue
    sha, subject, body = entry.strip().split("\x00", 2)
    if not CONVENTIONAL.match(subject):
      errors.append(f"{sha[:8]} '{subject}': use a Conventional Commit subject, such as 'fix: show tall images whole'.")
    if "Signed-off-by:" not in body:
      errors.append(f"{sha[:8]} '{subject}': missing sign-off; commit with `git commit -s`.")
  return errors


CHECKS = {
  "dependencies": check_dependencies,
  "hosts": check_hosts,
  "ui-tests": check_ui_tests_in_project,
  "extension-dist": check_extension_dist,
  "mac-updater": check_mac_updater_selectors,
  "sparkle-key": check_sparkle_key,
  "app-assets": check_app_assets,
  "secrets": check_secrets,
  "doc-paths": check_doc_paths,
  "baseline-ratchet": check_baseline_ratchet,
  "commits": check_commits,
}


def main(names):
  unknown = [name for name in names if name not in CHECKS]
  if unknown:
    print(f"unknown checks: {', '.join(unknown)}; available: {', '.join(CHECKS)}")
    return 2
  failed = 0
  for name in names or CHECKS:
    for error in CHECKS[name]():
      print(f"[{name}] {error}")
      failed += 1
  if failed:
    print(f"repo-check: {failed} problem(s)")
    return 1
  print("repo-check: ok")
  return 0


if __name__ == "__main__":
  sys.exit(main(sys.argv[1:]))
