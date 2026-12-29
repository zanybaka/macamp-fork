#!/bin/bash
# Run from a checkout with a native arm64 Release build in DerivedData.
# The same runner can link against an unmodified v0.23 checkout.
set -euo pipefail
runner="$(cd "$(dirname "$0")" && pwd)"
products=DerivedData/Build/Products/Release
objects=DerivedData/Build/Intermediates.noindex/MacAmp.build/Release/MacAmp.build/Objects-normal/arm64
home="$(mktemp -d -t macamp-perf-home)"
trap 'rm -rf "$home"' EXIT
swiftc -g -O -parse-as-library -Xlinker -e -Xlinker _macampMeasure -target arm64-apple-macos14.0 -I "$products" \
    -I MacAmp/Vendor/GOOM -I MacAmp/Vendor/AVS -I MacAmp/Audio/ObjCBridge \
    -framework Cocoa -framework AVFoundation -framework WebKit -framework Carbon \
    -framework OpenGL -framework SceneKit -lsqlite3 \
    -L build/projectm/install/lib -lprojectM-4 -L build/goom -lgoom -L build/avs -lavs \
    -Xlinker -rpath -Xlinker "$PWD/$products/MacAmp.app/Contents/Frameworks" \
    -Xlinker -filelist -Xlinker "$objects/MacAmp.LinkFileList" "$runner/main.swift" -o "$home/measure"
if [[ "${1:-}" == --time-profiler ]]; then
    xcrun xctrace record --template "Time Profiler" --output "${2:?Provide a new .trace path}" \
        --env CFFIXED_USER_HOME="$home" --env MACAMP_TEST_HOME="$home" \
        --target-stdout - --launch -- "$home/measure" --playback
else
    CFFIXED_USER_HOME="$home" MACAMP_TEST_HOME="$home" "$home/measure" "$@"
fi
