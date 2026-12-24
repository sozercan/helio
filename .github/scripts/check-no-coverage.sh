#!/usr/bin/env bash
set -euo pipefail

app="$1"
[ -d "$app" ] || { echo "::error::no app at $app"; exit 1; }

checked=0
instrumented=()
while IFS= read -r -d '' file; do
  [[ "$(file -b "$file")" == *Mach-O* ]] || continue
  checked=$((checked + 1))
  if ! commands=$(otool -arch all -l "$file"); then
    echo "::error::can't read ${file#"$app"/}"
    exit 1
  fi
  if [[ "$commands" == *__llvm_prf_cnts* ]]; then
    instrumented+=("${file#"$app"/}")
  fi
done < <(find "$app" -type f -print0)

if [ "$checked" -eq 0 ]; then
  echo "::error::no binaries in $app"
  exit 1
fi
if [ "${#instrumented[@]}" -gt 0 ]; then
  echo "::error::built with code coverage: ${instrumented[*]}. Check that the Helio scheme has no test plan or coverage setting (docs/adr/0008)."
  exit 1
fi
echo "no code coverage in $checked binaries"
