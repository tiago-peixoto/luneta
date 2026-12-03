#!/bin/sh
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
output=${1:?Pass an absolute scratch directory outside the repository}
case "$output" in
    /*) ;;
    *) echo "The scratch directory must be an absolute path." >&2; exit 1 ;;
esac
mkdir -p "$output"
output=$(cd "$output" && pwd -P)
case "$output/" in
    "$root/"*) echo "Keep rendered frames outside the repository." >&2; exit 1 ;;
esac
command -v ffmpeg >/dev/null
LUNETA_MEDIA_OUTPUT="$output" swift test --package-path "$root" --filter WebsiteMediaTests
ffmpeg -hide_banner -loglevel error -y -framerate 10 -i "$output/frame-%03d.png" \
    -frames:v 90 -c:v libx264 -preset slow -crf 18 -pix_fmt yuv420p -an \
    -movflags +faststart "$output/workflow.mp4"
cp "$output/still.png" "$output/clip-poster.png" "$output/workflow.mp4" "$root/docs/media/"
