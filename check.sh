#!/bin/sh
# Builds Deadwax and runs its tests in a simulator. Usage: ./check.sh <simulator id>
cd "$(dirname "$0")" && xcodegen generate --quiet
xcodebuild build-for-testing -project Deadwax.xcodeproj -scheme Deadwax -destination "id=$1" -derivedDataPath build -quiet CODE_SIGNING_ALLOWED=NO > build.log 2>&1
grep -E "error:|warning:" build.log | sort -u | head -30
xcodebuild test-without-building -project Deadwax.xcodeproj -scheme Deadwax -destination "id=$1" -derivedDataPath build CODE_SIGNING_ALLOWED=NO > test.log 2>&1
grep -E "^(✘|✔ Test run|.*Fatal error|\*\* TEST)" test.log | sort -u | head -40
