#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
mkdir -p .build/modules
for test in SessionMonitor TrafficLightIcon; do
    xcrun --sdk macosx swiftc -swift-version 6 -module-cache-path "$PWD/.build/modules" \
        Sources/SessionMonitor.swift Sources/TrafficLightIcon.swift "Tests/$test/main.swift" \
        -o ".build/test-$test"
    ".build/test-$test"
done
