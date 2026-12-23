#!/usr/bin/env bash
set -euo pipefail

while [ $# -gt 0 ]; do
  case "$1" in
    --cask) cask_file="$2" ;;
    --version) version="$2" ;;
    --sha256) sha256="$2" ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
  shift 2
done
: "${cask_file:?--cask is required}" "${version:?--version is required}" "${sha256:?--sha256 is required}"

[[ "$version" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || { echo "Not a version: $version" >&2; exit 1; }
[[ "$sha256" =~ ^[0-9a-f]{64}$ ]] || { echo "Not a SHA-256: $sha256" >&2; exit 1; }

current=$(sed -n 's/^  version "\(.*\)"$/\1/p' "$cask_file" 2>/dev/null || true)
if [ "$(printf '%s\n' "$current" "$version" | sort -V | tail -1)" != "$version" ]; then
  echo "The cask stays on $current, which is newer than $version"
  exit 0
fi

cat > "$cask_file" <<EOT
cask "helio-reddit" do
  version "$version"
  sha256 "$sha256"

  url "https://github.com/sozercan/helio/releases/download/v#{version}/Helio-#{version}-mac.zip"
  name "Helio"
  desc "Privacy-focused Reddit client"
  homepage "https://github.com/sozercan/helio"

  auto_updates true
  conflicts_with cask: "helio"
  depends_on macos: :tahoe

  app "Helio.app"

  postflight_steps do
    run "/usr/bin/xattr", args: ["-cr", "{{appdir}}/Helio.app"], sudo: false
  end

  zap trash: [
    "~/Library/Application Support/Helio",
    "~/Library/Caches/com.sertacozercan.helio",
    "~/Library/HTTPStorages/com.sertacozercan.helio",
    "~/Library/Preferences/com.sertacozercan.helio.plist",
    "~/Library/Saved Application State/com.sertacozercan.helio~iosmac.savedState",
    "~/Library/WebKit/com.sertacozercan.helio",
  ]
end
EOT
