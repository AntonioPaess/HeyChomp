#!/bin/bash
set -euo pipefail
repo_root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$repo_root"
sources=()
while IFS= read -r source_file; do sources+=("$source_file"); done < <(rg --files HeyChomp/HeyChomp -g '*.swift' | sort | sed '/\/App\//d')
xcrun swiftc -swift-version 6 -module-cache-path /private/tmp/heychomp-check-module-cache \
  "${sources[@]}" HeyChomp/Tests/PlatformFixtures.swift HeyChomp/Tests/AgentRoomPreview.swift -o /private/tmp/heychomp-room-preview
/private/tmp/heychomp-room-preview "${1:-/private/tmp/heychomp-s5-final/Build/Products/Debug/HeyChomp.app}"
