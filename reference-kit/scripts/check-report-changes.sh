#!/usr/bin/env bash
# Validates Crystal Reports changes in a pull request.
# Usage: check-report-changes.sh <base-sha> <head-sha> <pr-author>
set -euo pipefail

base="$1"
head="$2"
author="$3"
merge_base="$(git merge-base "$base" "$head")"
failures=0

fail() {
  echo "::error file=$1::$2"
  failures=$((failures + 1))
}

changed="$(mktemp)"
lock_errors="$(mktemp)"
trap 'rm -f "$changed" "$lock_errors"' EXIT

locks="$(git lfs locks --json 2> "$lock_errors")" || { cat "$lock_errors" >&2; exit 1; }
if [[ -s "$lock_errors" ]]; then
  cat "$lock_errors" >&2
  echo "::error::Could not reliably read Git LFS locks."
  exit 1
fi
jq -e 'type == "array"' <<< "$locks" > /dev/null
git diff --no-renames --name-status -z "$merge_base" "$head" > "$changed"

while IFS= read -r -d '' status && IFS= read -r -d '' path; do
  lower="$(printf '%s' "$path" | tr '[:upper:]' '[:lower:]')"

  if [[ "$lower" == *.rpt.def.txt ]]; then
    report="${path%.def.txt}"
    if git cat-file -e "$head:$report" 2>/dev/null; then
      # Changes to the report itself are validated below.
      git diff --quiet "$merge_base" "$head" -- "$report" || continue
      if [[ "$status" == "D" ]]; then
        fail "$path" "Review file was removed but the report still exists."
      elif (( $(git cat-file -s "$head:$report") < 1024 )); then
        oid="$(git cat-file blob "$head:$report" | tr -d '\0' | sed -n 's/^oid sha256://p')"
        recorded="$(git cat-file blob "$head:$path" | sed -n 's/^Source\.SHA256: //p' | tr -d '\r')"
        if [[ -n "$oid" && "$recorded" != "$oid" ]]; then
          fail "$path" "Review file is out of date. Regenerate it from the current report."
        fi
      fi
    elif [[ "$status" != "D" ]]; then
      fail "$path" "Review file has no matching report."
    fi
    continue
  fi

  [[ "$lower" == *.rpt ]] || continue

  owner="$(jq -r --arg p "$path" '.[] | select(.path == $p) | .owner.name' <<< "$locks")"
  if [[ -z "$owner" ]]; then
    # A brand-new report has no earlier version to overwrite.
    if [[ "$status" != "A" ]]; then
      fail "$path" "No lock is held. Lock this report and keep the lock until the pull request is merged."
    fi
  elif [[ "${owner,,}" != "${author,,}" ]]; then
    fail "$path" "Locked by $owner, but this pull request was opened by $author."
  fi

  definition="$path.def.txt"
  if [[ "$status" == "D" ]]; then
    if git cat-file -e "$head:$definition" 2>/dev/null; then
      fail "$definition" "Remove the review file together with the report."
    fi
    continue
  fi

  size="$(git cat-file -s "$head:$path")"
  pointer=""
  if (( size < 1024 )); then
    pointer="$(git cat-file blob "$head:$path" | tr -d '\0')"
  fi
  if [[ "$pointer" != "version https://git-lfs.github.com/spec/v1"* ]]; then
    fail "$path" "Not stored in Git LFS. Run 'git lfs install' and re-add the file."
    continue
  fi
  oid="$(printf '%s\n' "$pointer" | sed -n 's/^oid sha256://p')"

  if ! git cat-file -e "$head:$definition" 2>/dev/null; then
    fail "$path" "Missing review file $definition."
    continue
  fi
  recorded="$(git cat-file blob "$head:$definition" | sed -n 's/^Source\.SHA256: //p' | tr -d '\r')"
  if [[ "$recorded" != "$oid" ]]; then
    fail "$definition" "Review file is out of date. Regenerate it from the current report."
  fi
done < "$changed"

if (( failures > 0 )); then
  echo "$failures report check(s) failed."
  exit 1
fi
echo "All report checks passed."
