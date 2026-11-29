#!/bin/bash
# Archives Luka for iOS and exports or uploads it to App Store Connect / TestFlight.
# Reads LUKA_TEAM and LUKA_BUNDLE_ID from ios/Config/Local.xcconfig (or environment variables)
# so personal signing info never enters tracked git files.
#
# Usage:
#   ./scripts/upload-testflight.sh                # archive + upload to App Store Connect (TestFlight)
#   ./scripts/upload-testflight.sh --export-only  # archive + export signed App Store .ipa locally
#   ./scripts/upload-testflight.sh --upload-only  # upload the existing .build/Luka-iOS.xcarchive
set -euo pipefail
cd "$(dirname "$0")/.."

MODE="upload"
SKIP_ARCHIVE=0
for arg in "$@"; do
    case "$arg" in
        --export-only) MODE="export" ;;
        --upload-only) SKIP_ARCHIVE=1 ;;
        -h|--help)
            sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "Unknown argument: $arg" >&2
            exit 1
            ;;
    esac
done

# Locate Xcode.app if xcode-select currently points at CommandLineTools.
if ! xcodebuild -version >/dev/null 2>&1; then
    if [ -d "/Applications/Xcode.app/Contents/Developer" ]; then
        export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
    else
        echo "Xcode.app not found. Install Xcode or set DEVELOPER_DIR." >&2
        exit 1
    fi
fi

LOCAL_XCCONFIG="ios/Config/Local.xcconfig"
read_xcconfig() {
    local key=$1
    [ -f "$LOCAL_XCCONFIG" ] || return 0
    awk -F'=' -v k="$key" '
        /^[[:space:]]*\/\// { next }
        {
            sub(/\/\/.*$/, "", $0)
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", $1)
            if ($1 == k) {
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2)
                print $2
            }
        }
    ' "$LOCAL_XCCONFIG" | tail -n 1
}

TEAM_ID="${LUKA_TEAM:-$(read_xcconfig LUKA_TEAM)}"
if [ -z "$TEAM_ID" ]; then
    echo "LUKA_TEAM is not set. Add LUKA_TEAM = <TEAMID> to ios/Config/Local.xcconfig or export LUKA_TEAM." >&2
    exit 1
fi

ARCHIVE_PATH="$PWD/.build/Luka-iOS.xcarchive"
EXPORT_DIR="$PWD/.build/testflight-$MODE"
EXPORT_OPTIONS="$PWD/.build/ExportOptions-$MODE.plist"

mkdir -p "$PWD/.build"

if [ "$SKIP_ARCHIVE" -eq 0 ]; then
    rm -rf "$ARCHIVE_PATH"
    echo "Archiving Luka iOS (Release)..."
    xcodebuild \
        -project ios/Luka.xcodeproj \
        -scheme "Luka iOS" \
        -configuration Release \
        -destination 'generic/platform=iOS' \
        -archivePath "$ARCHIVE_PATH" \
        -allowProvisioningUpdates \
        archive
fi

if [ ! -d "$ARCHIVE_PATH" ]; then
    echo "Archive not found at $ARCHIVE_PATH" >&2
    exit 1
fi

cat > "$EXPORT_OPTIONS" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>app-store-connect</string>
	<key>destination</key>
	<string>${MODE}</string>
	<key>signingStyle</key>
	<string>automatic</string>
	<key>teamID</key>
	<string>${TEAM_ID}</string>
	<key>uploadSymbols</key>
	<true/>
	<key>manageAppVersionAndBuildNumber</key>
	<false/>
</dict>
</plist>
EOF

rm -rf "$EXPORT_DIR"
echo "Running xcodebuild -exportArchive (destination=$MODE)..."
xcodebuild \
    -exportArchive \
    -archivePath "$ARCHIVE_PATH" \
    -exportOptionsPlist "$EXPORT_OPTIONS" \
    -exportPath "$EXPORT_DIR" \
    -allowProvisioningUpdates

if [ "$MODE" = "export" ]; then
    echo "Signed App Store IPA exported to: $EXPORT_DIR"
else
    echo "Uploaded to App Store Connect (TestFlight)!"
fi
