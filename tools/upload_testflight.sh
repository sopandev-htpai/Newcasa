#!/bin/bash
# Archives the Release build and uploads it to App Store Connect
# (TestFlight). Requires Config/Local.xcconfig with your DEVELOPMENT_TEAM
# (see Config/Local.xcconfig.example) and Xcode signed into that team's
# Apple ID (Settings → Accounts); cloud signing creates/renews the
# distribution certificate and provisioning profile automatically.
#
# Usage: bash tools/upload_testflight.sh
set -euo pipefail
cd "$(dirname "$0")/.."

ARCHIVE=dist/Newcasa.xcarchive

if ! grep -Eq '^[[:space:]]*DEVELOPMENT_TEAM[[:space:]]*=[[:space:]]*[A-Z0-9]{10}' Config/Local.xcconfig 2>/dev/null; then
    echo "error: set DEVELOPMENT_TEAM in Config/Local.xcconfig first (see Config/Local.xcconfig.example)" >&2
    exit 1
fi

python3 generate_project.py

echo "==> Archiving (Release)…"
xcodebuild -project Newcasa.xcodeproj -scheme Newcasa -configuration Release \
    -archivePath "$ARCHIVE" archive -allowProvisioningUpdates

echo "==> Exporting and uploading to App Store Connect…"
xcodebuild -exportArchive -archivePath "$ARCHIVE" \
    -exportOptionsPlist tools/ExportOptions.plist \
    -exportPath dist/export \
    -allowProvisioningUpdates

echo "==> Uploaded. Manage the build in App Store Connect → TestFlight."
