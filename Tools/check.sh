#!/bin/zsh
set -eu
cd "${0:A:h:h}"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
out="$(mktemp -d "${TMPDIR:-/tmp}/boardview.XXXXXXXX")"
sources=("Board View/Library/Catalog.swift" "Board View/Scan/Recognition.swift" "Board View/Scan/Detector.swift")
compiler_args=(-module-cache-path "${TMPDIR:-/tmp}/BoardViewModuleCache")

if [[ $# -eq 0 ]]; then
  xcrun swiftc -swift-version 6 "${compiler_args[@]}" "${sources[@]}" \
    "Board View/Library/Bookmarks.swift" "Board View/Library/HeaderMap.swift" "Board View/Library/PinLayout.swift" "Board View/Library/PinRoles.swift" \
    "Board View/Scan/BoardPose.swift" "Board View/Scan/History.swift" "Board View/Scan/TestSet.swift" \
    "Board View/Build/Kit.swift" "Board View/Build/Project.swift" "Board View/Build/Controller.swift" "Board View/Build/Sketch.swift" \
    "Board View/Build/Wiring.swift" "Board View/Build/Gemini.swift" "Board View/Build/Wokwi.swift" "Board View/Build/Guidance.swift" \
    Tests/build.swift Tests/main.swift -o "$out/tests"
  "$out/tests"
else
  xcrun swiftc "${compiler_args[@]}" "${sources[@]}" "Board View/Scan/TestSet.swift" Tools/Evaluate.swift Tools/CheckPhoto.swift -o "$out/check-photo"
  "$out/check-photo" "$@"
fi
