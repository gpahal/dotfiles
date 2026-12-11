#!/bin/bash

# The Mic key's mic.js: its parsers of SwitchAudioSource and pw-dump output, and its mute on each
# OS, which must silence the input in use, or refuse, rather than leave a live mic shown as muted.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

command -v node &> /dev/null || skip "node isn't installed"
PLUGIN_SRC="$REPO_DIR/stream-deck/com.gpahal.dotfiles.sdPlugin"

# Runs $1 with m (mic.js), logs, runs (each fake command's file and args), and stateFile, where the
# macOS mute keeps volumes
mic_js() {
    node -e "(async () => {
const m = require(process.argv[1] + '/mic.js');
const logs = [];
const log = (message) => logs.push(message);
const runs = [];
const stateFile = process.argv[2] + '/state/mic-volumes.json';
$1
})().catch((e) => { console.error(e); process.exit(1); });" "$PLUGIN_SRC" "$SANDBOX"
}

# SwitchAudioSource's inputs less apps' virtual ones
switch_audio='{"name": "MacBook Pro Microphone", "type": "input", "id": "81", "uid": "BuiltInMicrophoneDevice"}
{"name": "ZoomAudioDevice", "type": "input", "id": "60", "uid": "zoom.us.zoomaudiodevice.001"}
{"name": "Shure MV7", "type": "input", "id": "90", "uid": "AppleUSBAudioEngine:Shure Inc:Shure MV7:1"}
{"name": "Microsoft Teams Audio", "type": "input", "id": "61", "uid": "MSLoopbackDriverDevice_UID"}
'
out="$(SA="$switch_audio" mic_js 'const inputs = m.parseSwitchAudio(process.env.SA);
console.log(inputs.map((d) => `${d.label}=${d.id}`).join(" "));
console.log(m.nextInput(inputs, "81").id, m.nextInput(inputs, "90").id, m.nextInput(inputs, "60").id, m.nextInput([inputs[0]], "81"));')"
assert_eq "LAPTOP=81 SHURE MV7=90
90 81 81 null" "$out" "the macOS inputs, and the next of each"

# PipeWire's sources less virtual ones and those whose jack is unplugged, with the default's mute
pw_dump='[
 {"id": 58, "type": "PipeWire:Interface:Device", "info": {"params": {"EnumRoute": [
   {"direction": "Input", "available": "no", "devices": [13]},
   {"direction": "Input", "available": "yes", "devices": [14]},
   {"direction": "Output", "available": "no", "devices": [11]}]}}},
 {"id": 45, "type": "PipeWire:Interface:Node", "info": {"props": {"media.class": "Audio/Source",
   "node.name": "alsa_input.usb-Generic_USB_Audio-00.HiFi__Line__source", "node.description": "USB Audio Line Input",
   "device.id": 58, "card.profile.device": 13}}},
 {"id": 44, "type": "PipeWire:Interface:Node", "info": {"props": {"media.class": "Audio/Source",
   "node.name": "alsa_input.usb-Generic_USB_Audio-00.HiFi__Mic__source", "node.description": "USB Audio Microphone",
   "device.id": 58, "card.profile.device": 14}, "params": {"Props": [{"mute": false}]}}},
 {"id": 50, "type": "PipeWire:Interface:Node", "info": {"props": {"media.class": "Audio/Source",
   "node.name": "alsa_input.usb-Shure_MV7-00.mono-fallback", "node.description": "Shure MV7 Mono"},
   "params": {"Props": [{"volume": 1}, {"mute": true}]}}},
 {"id": 51, "type": "PipeWire:Interface:Node", "info": {"props": {"media.class": "Audio/Source",
   "node.name": "effect_input.rnnoise", "node.description": "Noise Canceling Source", "node.virtual": true}}},
 {"id": 41, "type": "PipeWire:Interface:Metadata", "props": {"metadata.name": "default"}, "metadata": [
   {"subject": 0, "key": "default.audio.source", "type": "Spa:String:JSON", "value": {"name": "alsa_input.usb-Shure_MV7-00.mono-fallback"}}]}
]'
out="$(PW="$pw_dump" mic_js 'const { devices, current, muted } = m.parsePwDump(process.env.PW);
console.log(devices.map((d) => `${d.label}=${d.id}`).join(" "), current, muted);')"
assert_eq "MIC=44 SHURE MV7=50 50 true" "$out" "the Ubuntu sources, the one in use, and its mute"

# macOS mutes by setting the input's volume to 0, keeping the volume it had to unmute to
out="$(SA="$switch_audio" mic_js 'let volume = 60;
const runCommand = async (file, args) => {
  if (file.endsWith("osascript")) {
    if (args[1].startsWith("set volume")) { volume = Number(args[1].split(" ").pop()); return { stdout: "" }; }
    return { stdout: `${volume}\n` };
  }
  if (args[0] === "-a") return { stdout: process.env.SA };
  if (args[0] === "-c") return { stdout: process.env.SA.split("\n").find((l) => l.includes(`"90"`)) };
};
const mic = m.createMic({ log, platform: "darwin", runCommand, exists: () => true, stateFile });
console.log((await mic.read()).muted);
console.log(await mic.toggleMute(), volume, (await mic.read()).muted, require("fs").readFileSync(stateFile, "utf8").trim());
console.log(await mic.toggleMute(), volume, (await mic.read()).muted);')"
assert_eq 'false
true 0 true {"Shure MV7":60}
true 60 false' "$out" "muting on macOS"

# Ubuntu mutes the source in use with wpctl
out="$(PW="$pw_dump" mic_js 'const runCommand = async (file, args) => {
  runs.push([file.split("/").pop(), ...args].join(" "));
  return { stdout: file.endsWith("pw-dump") ? process.env.PW : "" };
};
const mic = m.createMic({ log, platform: "linux", runCommand, exists: () => true, stateFile });
console.log(await mic.toggleMute(), runs.filter((r) => r.startsWith("wpctl")).join("|"));')"
assert_eq "true wpctl set-mute 50 toggle" "$out" "muting on Ubuntu"

# A Mac input with no volume can't be muted, so the mute fails and sets nothing
out="$(SA="$switch_audio" mic_js 'const runCommand = async (file, args) => {
  runs.push(args.join(" "));
  if (file.endsWith("osascript")) return { stdout: "missing value\n" };
  return { stdout: args[0] === "-c" ? process.env.SA.split("\n")[0] : process.env.SA };
};
const mic = m.createMic({ log, platform: "darwin", runCommand, exists: () => true, stateFile });
console.log(await mic.toggleMute(), runs.some((r) => r.startsWith("-e set")));')"
assert_eq "false false" "$out" "a mic without a volume"

test_done
