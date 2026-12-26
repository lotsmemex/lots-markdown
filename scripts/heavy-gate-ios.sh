#!/bin/bash
# The scheduler owns the disposable simulator. No fallback to a booted device.
set -euo pipefail
[[ $# == 2 && $2 == markdown && ${HEAVY_GATE_IOS_TARGET:-markdown} == markdown ]] || exit 64
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:$PATH"
for tool in cargo rustup xcrun python3; do command -v "$tool" >/dev/null; done
rustup target list --installed | grep -Fxq aarch64-apple-ios-sim
xcrun --sdk iphonesimulator --show-sdk-path >/dev/null
[[ -x apps/ios/build-sim.sh && -s apps/ios/Sources/LotsMarkdown/App.swift && -s apps/render-stub/Cargo.lock ]]
[[ $1 != preflight ]] || exit 0
[[ $1 == run && ${HEAVY_GATE_IOS_TARGET:-} == markdown && ${HEAVY_GATE_IOS_COMMIT:-} == "$(git rev-parse HEAD)" ]] || exit 64
udid=${HEAVY_GATE_SIM_UDID:?missing dedicated simulator}
[[ $udid =~ ^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$ ]] || exit 64
xcrun simctl list devices booted -j | python3 -c 'import json,sys
sys.exit(not any(d["udid"]==sys.argv[1] and d["state"]=="Booted" and d["name"].startswith("Gate-") and "iPhone" in d["deviceTypeIdentifier"] for ds in json.load(sys.stdin)["devices"].values() for d in ds))' "$udid"
unset CARGO_TARGET_DIR
cargo test --locked --manifest-path apps/render-stub/Cargo.toml --lib | tee renderer-test.log
grep -Eq 'test result: ok\. [1-9][0-9]* passed' renderer-test.log
apps/ios/build-sim.sh
app=com.lotsmemex.markdown
xcrun simctl install "$udid" apps/ios/build/LotsMarkdown.app
container=$(xcrun simctl get_app_container "$udid" "$app" data)
[[ $container == /*/Containers/Data/Application/* && -d $container/Documents ]]
fixture="$container/Documents/synthetic.md"
printf '# Synthetic Markdown\n\n**粗体** and `code`\n' > "$fixture"
SIMCTL_CHILD_LM_BENCH=1 xcrun simctl launch --stdout="$PWD/preview.log" "$udid" "$app" "$fixture"
python3 - "$fixture" <<'PY'
import json, pathlib, sys, time
log = pathlib.Path('preview.log')
size = pathlib.Path(sys.argv[1]).stat().st_size
for _ in range(90):
    if log.exists():
        events = []
        for line in log.read_text(errors='replace').splitlines():
            try:
                item = json.loads(line)
            except ValueError:
                continue
            if isinstance(item, dict) and 'event' in item:
                events.append(item)
        if [e['event'] for e in events][:3] == ['first_frame', 'rendered', 'preview_ready'] and events[0]['file_bytes'] == size:
            print('Synthetic document reached WebKit preview')
            break
    time.sleep(1)
else:
    sys.exit('No completed synthetic preview')
PY
