#!/bin/bash

# The stream-deck step on macOS, in a fake ProfilesV3 with stubs for pkill, pgrep, and open: the
# profile archives, which build-profile.sh must rebuild byte for byte, and which installed profiles
# the step deletes. It deletes only real profile folders in ProfilesV3 for the deck that are extra
# or stale, never another model's, and only once Stream Deck has quit and the Main profile is in
# place.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

command -v jq &> /dev/null || skip "jq isn't installed"
{ command -v zip && command -v unzip; } &> /dev/null || skip "zip or unzip isn't installed"
load_script stream-deck/install.sh
as_os macos
src="$REPO_DIR/stream-deck/$PLUGIN"

stub pkill
stub pgrep 'exit 1'
stub open
stub sleep
assert_exit 0 main

# The committed profiles must match a fresh build-profile.sh run byte for byte
assert_exit 0 bash "$REPO_DIR/stream-deck/build-profile.sh" "$SANDBOX/built"
for page in $(layout_pages); do
    title="$(profile_title "$page")"
    cmp -s "$src/profiles/$title.streamDeckProfile" "$SANDBOX/built/$title.streamDeckProfile" ||
        fail "the $title profile is out of date; run stream-deck/build-profile.sh"
done

profiles="$HOME/Library/Application Support/com.elgato.StreamDeck/ProfilesV3"
mkdir -p "$profiles"

# As Stream Deck installs a page's profile: in a folder of its own naming, with the fields it adds,
# and here with page folders in lowercase
fake_install() {
    local title dest="$profiles/$2" tmp folder
    title="$(profile_title "$1")"
    tmp="$(mktemp -d)"
    unzip -q "$src/profiles/$title.streamDeckProfile" -d "$tmp"
    mv "$tmp"/*.sdProfile "$dest"
    for folder in "$dest"/Profiles/*; do
        mv "$folder" "$folder.tmp"
        mv "$folder.tmp" "$(dirname "$folder")/$(basename "$folder" | tr '[:upper:]' '[:lower:]')"
    done
    jq --arg name "profiles/$title" '. + {InstalledByPluginUUID: "com.gpahal.dotfiles", PreconfiguredName: $name,
        ReadOnly: true} | .Device.UUID = "@(1)[4057/128/TEST]"' "$dest/manifest.json" > "$tmp/manifest.json"
    mv "$tmp/manifest.json" "$dest/manifest.json"
    rm -rf "$tmp"
}

# fake_profile <folder> <model> <name> <position>...: another profile, of Elgato's actions
fake_profile() {
    local dir="$1" model="$2" name="$3" page=0f1e2d3c-4b5a-4968-8776-5d4c3b2a1f0e actions="{}" key
    shift 3
    mkdir -p "$dir/Profiles/0F1E2D3C-4B5A-4968-8776-5D4C3B2A1F0E"
    for key in "$@"; do
        actions="$(jq -c --arg k "$key" '. + {($k): {UUID: "com.elgato.streamdeck.system.hotkey"}}' <<< "$actions")"
    done
    jq -n --arg model "$model" --arg name "$name" --arg page "$page" \
        '{Device: {Model: $model, UUID: "x"}, Name: $name, Pages: {Current: $page, Pages: [$page]}, Version: "3.0"}' \
        > "$dir/manifest.json"
    jq -n --argjson actions "$actions" '{Controllers: [{Actions: $actions, Type: "Keypad"}]}' \
        > "$dir/Profiles/0F1E2D3C-4B5A-4968-8776-5D4C3B2A1F0E/manifest.json"
}

fake_install main A1.sdProfile
fake_install system B2.sdProfile
fake_profile "$profiles/C3.sdProfile" 20GBA9901 "Default Profile" 0,2 1,2 4,0
fake_profile "$profiles/D4.sdProfile" 20GAT9901 "XL Profile" 0,0
# Not profile folders in ProfilesV3, so never deleted
fake_profile "$profiles/Backup" 20GBA9901 Backup 0,0
fake_profile "$SANDBOX/outside.sdProfile" 20GBA9901 Outside 0,0
ln -s "$SANDBOX/outside.sdProfile" "$profiles/Link.sdProfile"
mkdir -p "$profiles/E5.sdProfile"
echo "not json" > "$profiles/E5.sdProfile/manifest.json"

# Other profiles for the deck go; the rest stay
assert_exit 0 main
[ ! -e "$profiles/C3.sdProfile" ] || fail "the extra profile wasn't deleted"
for kept in A1.sdProfile B2.sdProfile D4.sdProfile Backup E5.sdProfile Link.sdProfile; do
    [ -e "$profiles/$kept" ] || fail "$kept was deleted"
done
[ -f "$SANDBOX/outside.sdProfile/manifest.json" ] || fail "a profile outside ProfilesV3 was deleted"

# A copy whose keys differ from layout.json is reinstalled
jq '.Controllers[0].Actions["1,0"].UUID = "com.gpahal.dotfiles.files"' \
    "$profiles/B2.sdProfile/Profiles/$(profile_uuid page/system)/manifest.json" > "$SANDBOX/page.json"
mv "$SANDBOX/page.json" "$profiles/B2.sdProfile/Profiles/$(profile_uuid page/system)/manifest.json"
assert_exit 0 main
[ ! -e "$profiles/B2.sdProfile" ] && [ -e "$profiles/A1.sdProfile" ] || fail "the wrong profiles were deleted"

# Without the Main profile, Stream Deck would replace a deleted default profile, so it waits
rm -r "$profiles/A1.sdProfile"
fake_profile "$profiles/C3.sdProfile" 20GBA9901 "Default Profile" 0,2
assert_exit 0 main
[ -e "$profiles/C3.sdProfile" ] || fail "the default profile was deleted before the Main profile was installed"

# A changed archive reinstalls the plugin's profile, and the default profile waits for it
fake_install main A1.sdProfile
echo "stale" >> "$PLUGIN_DIR/profiles/Main.streamDeckProfile"
assert_exit 0 main
[ ! -e "$profiles/A1.sdProfile" ] || fail "the Main profile wasn't reinstalled"
[ -e "$profiles/C3.sdProfile" ] || fail "the default profile was deleted while the Main profile was reinstalled"

# A Stream Deck that won't quit keeps its profiles
fake_install main A1.sdProfile
stub pgrep
assert_exit 1 main
[ -e "$profiles/C3.sdProfile" ] || fail "a profile was deleted while Stream Deck still ran"
stub pgrep 'exit 1'
# pkill failing, rather than finding nothing, says nothing about whether Stream Deck runs
stub pkill 'exit 2'
assert_exit 1 main
[ -e "$profiles/C3.sdProfile" ] || fail "a profile was deleted though pkill failed"
test_done
