#!/bin/bash
# Renders the README images and the social preview from the app's real views.
#
# Each scene opens on screen for a few seconds, and only its own windows are
# composited into the image, so Liquid Glass renders exactly as it does in the
# app and nothing else on screen can appear in it. The terminal running this
# script needs Screen Recording permission. Keep the screen awake while the
# scenes render, and leave the Mac alone: the run stops without touching the
# output if another app takes focus, no Retina display is available, or
# Reduce Transparency is on.
#
# Scenes are saved as WebP, which needs cwebp (`brew install webp`).
#
# Usage: ./scripts/render_readme_images.sh [output-directory]
# Set AIUSAGE_SHOWCASE_ONLY=hero-dark,hero-light to render only some scenes.
set -euo pipefail

if ! command -v cwebp >/dev/null; then
    printf 'cwebp is required to save the scenes. Install it with: brew install webp\n' >&2
    exit 1
fi

root="$(cd "$(dirname "$0")/.." && pwd)"
output="${1:-$root/docs/images}"
work="$(mktemp -d "${TMPDIR:-/tmp}/aiusage-showcase.XXXXXX")"
test_pid=""
cleanup() {
    if [[ -n "$test_pid" ]]; then
        kill "$test_pid" 2>/dev/null || true
    fi
    rm -rf "$work"
}
trap cleanup EXIT

/usr/bin/swiftc -O "$root/scripts/capture_windows.swift" -o "$work/capture_windows"

TEST_RUNNER_AIUSAGE_SHOWCASE_DIR="$work" \
TEST_RUNNER_AIUSAGE_SHOWCASE_ONLY="${AIUSAGE_SHOWCASE_ONLY:-}" \
    xcodebuild test \
    -project "$root/AIUsage.xcodeproj" \
    -scheme AIUsage \
    -destination 'platform=macOS,arch=arm64' \
    -only-testing:AIUsageTests/ReadmeShowcaseTests \
    -testLanguage en \
    -testRegion US \
    >"$work/xcodebuild.log" 2>&1 &
test_pid=$!

while kill -0 "$test_pid" 2>/dev/null; do
    for ready in "$work"/*.ready; do
        [[ -e "$ready" ]] || continue
        name="$(basename "$ready" .ready)"
        { read -r rect; read -r -a windows; } <"$ready"
        rm -f "$ready"
        # Keep captures out of the output until every scene has rendered, so
        # a failed run never replaces the existing images.
        "$work/capture_windows" "$work/$name.png" "$rect" "${windows[@]}"
        touch "$work/$name.done"
        printf 'Captured %s\n' "$name"
    done
    sleep 0.2
done

test_status=0
wait "$test_pid" || test_status=$?
test_pid=""
if (( test_status != 0 )); then
    tail -n 40 "$work/xcodebuild.log" >&2
    if [[ -f "$work/showcase.log" ]]; then
        cat "$work/showcase.log" >&2
    fi
    printf '\nNo images were written to %s.\n' "$output" >&2
    exit 1
fi

# Round the scene corners so each image sits on the page like a window.
round_corners() {
    /usr/bin/swift - "$@" <<'SWIFT'
import AppKit

let radius: CGFloat = 28
for path in CommandLine.arguments.dropFirst() {
    let url = URL(fileURLWithPath: path)
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
              data: nil,
              width: image.width,
              height: image.height,
              bitsPerComponent: 8,
              bytesPerRow: 0,
              space: space,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          ) else {
        FileHandle.standardError.write(Data("Could not read \(path)\n".utf8))
        exit(1)
    }
    let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    context.addPath(CGPath(
        roundedRect: rect,
        cornerWidth: radius,
        cornerHeight: radius,
        transform: nil
    ))
    context.clip()
    context.draw(image, in: rect)
    guard let rounded = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(
              url as CFURL,
              "public.png" as CFString,
              1,
              nil
          ) else {
        exit(1)
    }
    CGImageDestinationAddImage(destination, rounded, nil)
    guard CGImageDestinationFinalize(destination) else { exit(1) }
}
SWIFT
}

ready_outputs=()
if [[ -f "$work/download-button.png" ]]; then
    ready_outputs+=("$work/download-button.png")
fi

scenes=()
for scene in hero providers menubar settings; do
    for look in dark light; do
        [[ -f "$work/$scene-$look.png" && -e "$work/$scene-$look.done" ]] &&
            scenes+=("$work/$scene-$look.png")
    done
done
if (( ${#scenes[@]} > 0 )); then
    round_corners "${scenes[@]}"
    # Lossy WebP at this quality is indistinguishable from the PNG at a tenth
    # of the size, so the README opens quickly.
    for scene in "${scenes[@]}"; do
        cwebp -quiet -q 92 -alpha_q 100 -sharp_yuv -m 6 "$scene" -o "${scene%.png}.webp"
        rm "$scene"
        ready_outputs+=("${scene%.png}.webp")
    done
fi

# GitHub wants a 1280x640 social preview under 1 MB.
if [[ -f "$work/social-preview.png" && -e "$work/social-preview.done" ]]; then
    /usr/bin/sips -z 640 1280 -s format jpeg -s formatOptions 90 \
        "$work/social-preview.png" --out "$work/social-preview.jpg" >/dev/null
    rm "$work/social-preview.png"
    ready_outputs+=("$work/social-preview.jpg")
fi

if (( ${#ready_outputs[@]} > 0 )); then
    mkdir -p "$output"
    for image in "${ready_outputs[@]}"; do
        mv "$image" "$output/"
        printf 'Rendered %s\n' "$(basename "$image")"
    done
fi

if [[ -f "$work/showcase.log" ]]; then
    cat "$work/showcase.log"
fi
