#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
xcodebuild -version
command -v xcodegen >/dev/null || { echo "Install XcodeGen first"; exit 1; }
id="${LENS_ID:-org.example.StudyLensText.haptic}"
if ! [[ "$id" =~ ^[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)+$ ]]; then exit 1; fi
mkdir -p build
swiftc App/Practice.swift App/QuestionFilter.swift App/ChoiceLayout.swift App/AnswerService.swift App/TextReview.swift App/StudyTactilePlan.swift Tests/main.swift -o build/check
build/check
xcodegen generate
xcodebuild -project StudyLensText.xcodeproj -scheme StudyLensText -configuration Release \
  -destination "generic/platform=iOS" -derivedDataPath "$PWD/build/Derived" \
  TARGETED_DEVICE_FAMILY=1 CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO LENS_ID="$id" build
app="$PWD/build/Derived/Build/Products/Release-iphoneos/StudyLensText.app"
test -f "$app/StudyLensText"
test -f "$app/PlugIns/ReviewIsland.appex/ReviewIsland"
plutil -lint "$app/Info.plist" "$app/PlugIns/ReviewIsland.appex/Info.plist"
out=$(mktemp -d "$PWD/build/package.XXXXXXXX")
mkdir "$out/Payload"
ditto "$app" "$out/Payload/StudyLensText.app"
(cd "$out" && ditto -c -k --keepParent Payload StudyLensText-unsigned.ipa)
cp "$out/StudyLensText-unsigned.ipa" build/
