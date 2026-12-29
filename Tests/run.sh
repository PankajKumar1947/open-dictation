#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
scripts/tinyasr.sh lib "$(uname -m)"
triple="$(uname -m)-apple-darwin"
case "$(uname -m)" in arm64|aarch64) triple="aarch64-apple-darwin" ;; esac
lib=".build/vendor/tinyasr/lib/$triple/libtinyasr.a"
swiftc Sources/Agent.swift Tests/main.swift -o .build/check
.build/check
swiftc Sources/{Agent,Voice,Paste,TranscriptPanel,TinyASR}.swift Tests/Lifecycle.swift \
  -I Vendor/tinyasr/include "$lib" -o .build/lifecycle
.build/lifecycle
swiftc Sources/TinyASR.swift Tests/TinyASRCheck.swift -I Vendor/tinyasr/include "$lib" -o .build/TinyASRCheck
rm -rf .build/test-models && mkdir -p .build/test-models
OPENDICTATION_MODELS="$PWD/.build/test-models" .build/TinyASRCheck
swiftc Tests/PasteField.swift -o .build/PasteCheck
.build/PasteCheck --self-test
