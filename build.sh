#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
xcodebuild -version
sdk=$(xcrun --sdk iphoneos --show-sdk-version)
if [ "${sdk%%.*}" -lt 27 ]; then echo "iOS 27 SDK required"; exit 1; fi
command -v xcodegen >/dev/null || { echo "Install XcodeGen first"; exit 1; }
id="${LENS_ID:-org.example.StudyLens}"
if ! [[ "$id" =~ ^[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)+$ ]]; then echo "Invalid bundle ID"; exit 1; fi
mkdir -p build
swiftc App/Practice.swift App/QuestionFilter.swift App/ChoiceLayout.swift App/AnswerService.swift Tests/main.swift -o build/check
build/check
xcodegen generate
xcodebuild -project StudyLens.xcodeproj -scheme StudyLens -configuration Release \
  -destination "generic/platform=iOS" -derivedDataPath "$PWD/build/Derived" \
  TARGETED_DEVICE_FAMILY=1 CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO LENS_ID="$id" build
app="$PWD/build/Derived/Build/Products/Release-iphoneos/StudyLens.app"
test -f "$app/StudyLens"
test -f "$app/PlugIns/LensIsland.appex/LensIsland"
plutil -lint "$app/Info.plist" "$app/PlugIns/LensIsland.appex/Info.plist"
out=$(mktemp -d "$PWD/build/package.XXXXXXXX")
mkdir "$out/Payload"
ditto "$app" "$out/Payload/StudyLens.app"
(cd "$out" && ditto -c -k --keepParent Payload StudyLens-unsigned.ipa)
cp "$out/StudyLens-unsigned.ipa" build/
echo "Unsigned package: build/StudyLens-unsigned.ipa"
