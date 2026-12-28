#!/bin/bash

# scripts/upgrade-repo.sh's choice of a CI tool's release: none inside the cooldown, no prerelease,
# no downgrade, versions compared as numbers, and no version moved without every checksum.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

command -v jq &> /dev/null || skip "jq isn't installed"

load_script scripts/upgrade-repo.sh
set_root "$SANDBOX/repo"
mkdir -p "${CHECK_YML%/*}"

sha() { printf "%064d" "$1"; }
# release <tag> <days old> <prerelease> <digest>
release() {
    jq -n --arg tag "$1" --argjson days "$2" --argjson pre "$3" --arg digest "$4" '{tag_name: $tag,
        draft: false, prerelease: $pre, published_at: (now - $days * 86400 | floor | todateiso8601),
        assets: [{name: "tool-\($tag)-linux", digest: "sha256:\($digest)"}, {name: "other", digest: null}]}'
}
{ release v1.11.0 2 false "$(sha 4)"; release v1.12.0 30 true "$(sha 5)"; release v1.9.0 40 false "$(sha 2)"
    release v1.10.0 20 false "$(sha 3)"; } | jq -s . > "$SANDBOX/releases"
stub curl 'while [ "$1" != -o ]; do shift; done; cp "$SANDBOX/releases" "$2"'

# expect <pinned version> <status> <version after> <sha after> [asset]
expect() {
    printf '  TOOL_VERSION: %s\n  TOOL_SHA256: %s\n' "$1" "$(sha 1)" > "$CHECK_YML"
    assert_exit "$2" upgrade_ci_tool o/tool TOOL_VERSION "TOOL_SHA256=${5:-tool-@-linux}"
    assert_eq "  TOOL_VERSION: $3
  TOOL_SHA256: $4" "$(cat "$CHECK_YML")" "the pins after $1"
}
expect v1.9.0 0 v1.10.0 "$(sha 3)"
expect v1.11.0 0 v1.11.0 "$(sha 1)"
expect v1.9.0 1 v1.9.0 "$(sha 1)" other
expect v1.9.0 1 v1.9.0 "$(sha 1)" missing
test_done
