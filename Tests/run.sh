#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc Sources/Agent.swift Tests/main.swift -o .build/check
.build/check
swiftc Sources/{Agent,Voice,Paste,TranscriptPanel}.swift Tests/Lifecycle.swift -o .build/lifecycle
.build/lifecycle
swiftc Tests/PasteField.swift -o .build/PasteCheck
.build/PasteCheck --self-test
