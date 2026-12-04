#!/bin/bash
set +x
set -euo pipefail
if [[ "${GITHUB_EVENT_NAME:-}" != push || "${GITHUB_REF:-}" != refs/tags/v* ]]; then
    echo '::error::Update signing is allowed only in the tag-triggered release workflow.' >&2
    exit 1
fi
if [[ -z "${SPARKLE_PRIVATE_KEY:-}" ]]; then
    echo '::error::SPARKLE_PRIVATE_KEY is absent. The owner must provision the repository secret after reviewing the workflow. Nothing was signed.' >&2
    exit 1
fi
root=$(cd "$(dirname "$0")/.." && pwd)
tool="$root/.build/artifacts/sparkle/Sparkle/bin/generate_appcast"
test -x "$tool"
# A fresh input directory prevents stale archives or sidecar release notes entering the feed.
mkdir "$root/build/update-input"
cp "$root/build/Luneta.dmg" "$root/build/update-input/Luneta.dmg"
printf '%s' "$SPARKLE_PRIVATE_KEY" |
    env -u SPARKLE_PRIVATE_KEY "$tool" --ed-key-file - --maximum-deltas 0 \
    --download-url-prefix "https://github.com/tiago-peixoto/luneta/releases/download/$GITHUB_REF_NAME/" \
    -o "$root/build/appcast.xml" "$root/build/update-input"
cmp "$root/build/Luneta.dmg" "$root/build/update-input/Luneta.dmg"
