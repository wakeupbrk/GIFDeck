#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build-artifacts dist

mode="${1:-resignable}"
if [[ "$mode" == "signed" ]]; then
  : "${GIFDECK_TEAM_ID:?Set GIFDECK_TEAM_ID to your Apple Developer team}"
  xcodebuild -project GIFDeck.xcodeproj -scheme GIFDeck -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath .build-artifacts/Signed \
    -archivePath dist/GIFDeck-Signed.xcarchive DEVELOPMENT_TEAM="$GIFDECK_TEAM_ID" \
    -allowProvisioningUpdates archive
  /usr/bin/python3 Scripts/export-options.py "$GIFDECK_TEAM_ID" dist/ExportOptions.plist
  xcodebuild -exportArchive -archivePath dist/GIFDeck-Signed.xcarchive \
    -exportPath dist/Signed -exportOptionsPlist dist/ExportOptions.plist -allowProvisioningUpdates
  /usr/bin/python3 Scripts/validate-ipa.py dist/Signed/GIFDeck.ipa --require-provisioned
elif [[ "$mode" == "resignable" ]]; then
  # Direct target archive avoids destination resolution on SDK-only Xcode hosts.
  # Native CFBundleIconFiles PNGs provide icons when actool needs an absent runtime.
  if [[ -d .build-artifacts/Release ]]; then
    xattr -w com.apple.xcode.CreatedByBuildSystem true .build-artifacts/Release
  fi
  xcodebuild -project GIFDeck.xcodeproj -target GIFDeck -sdk iphoneos -configuration Release \
    SYMROOT="$PWD/.build-artifacts/Release" OBJROOT="$PWD/.build-artifacts/Release/Intermediates" \
    DSTROOT="$PWD/.build-artifacts/ArchiveInstall" \
    EXCLUDED_SOURCE_FILE_NAMES='*.xcassets' ASSETCATALOG_COMPILER_APPICON_NAME= \
    CODE_SIGNING_ALLOWED=NO clean archive
  /usr/bin/python3 Scripts/package-resignable.py
  /usr/bin/python3 Scripts/validate-ipa.py dist/GIFDeck.ipa
else
  echo 'Usage: Scripts/build.sh [resignable|signed]' >&2
  exit 2
fi
