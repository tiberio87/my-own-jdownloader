#!/bin/sh
# Builds the iOS app (with its share extension) on a Mac with Xcode and XcodeGen (`brew install xcodegen`).
#   ios/build.sh                 build for the simulator (no signing needed)
#   ios/build.sh device          build signed for your iPhone and install it (connected by cable or on the same network, Developer Mode on)
#   ios/build.sh archive         archive and export an .ipa for TestFlight / the App Store to ios/dist/ (needs an App Store Connect app record)
# Signing is automatic with the team in Local.xcconfig (written here from your "Apple Development" certificate if missing); Xcode must
# be signed in to that Apple account (Xcode > Settings > Accounts), so it can register the bundle ids and make the profiles.
set -e
cd "$(dirname "$0")"
mode=${1:-simulator}
version=$(cat ../VERSION)
build=$(( $(date +%s) / 60 ))  # grows with every build, like the Android version code

if [ ! -f Local.xcconfig ]; then
  team=$(security find-certificate -c "Apple Development" -p 2>/dev/null | openssl x509 -noout -subject 2>/dev/null | sed -n 's/.*OU *= *\([A-Z0-9]*\).*/\1/p')
  [ -n "$team" ] || { echo "No Apple Development certificate found: put DEVELOPMENT_TEAM = <team id> into ios/Local.xcconfig"; exit 1; }
  printf 'DEVELOPMENT_TEAM = %s\n' "$team" > Local.xcconfig
  echo "-> ios/Local.xcconfig: team $team"
fi

xcodegen generate --quiet

# Passkeys on a sign-in page in front of the backend (e.g. Pocket ID behind an OIDC proxy) work in the app's web view only if the app
# is associated with that page's domain: SIGN_IN_DOMAINS in Local.xcconfig (space-separated host names), and on each of these hosts
# /.well-known/apple-app-site-association with {"webcredentials":{"apps":["<team id>.<bundle id>"]}}. XcodeGen writes the entitlements
# file anew every time, so the domains are added here.
domains=$(sed -n 's/^ *SIGN_IN_DOMAINS *= *//p' Local.xcconfig | tr -d '"')
if [ -n "$domains" ]; then
  plist=App/App.entitlements
  /usr/libexec/PlistBuddy -c "Add :com.apple.developer.associated-domains array" "$plist"
  i=0
  for d in $domains; do
    /usr/libexec/PlistBuddy -c "Add :com.apple.developer.associated-domains:$i string webcredentials:$d" "$plist"
    i=$((i + 1))
  done
  echo "-> associated domains: $domains"
fi
common="-project MyOwnJD.xcodeproj -scheme MyOwnJD -derivedDataPath build/dd MARKETING_VERSION=$version CURRENT_PROJECT_VERSION=$build"

case "$mode" in
  simulator)
    xcodebuild $common -configuration Debug -destination 'generic/platform=iOS Simulator' -quiet build
    echo "-> ios/build/dd/Build/Products/Debug-iphonesimulator/MyOwnJD.app ($version, build $build)"
    ;;
  device)
    device=$(xcrun devicectl list devices 2>/dev/null | awk '/physical/ && /available/ { for (i = 1; i <= NF; i++) if ($i ~ /^[0-9A-F]{8}-[0-9A-F]{16}$/) print $i }' | head -1)
    [ -n "$device" ] || { echo "No iPhone available: connect it, unlock it and turn on Developer Mode"; exit 1; }
    xcodebuild $common -configuration Release -destination "id=$device" -allowProvisioningUpdates -quiet build
    xcrun devicectl device install app --device "$device" build/dd/Build/Products/Release-iphoneos/MyOwnJD.app
    echo "-> installed on $device ($version, build $build)"
    ;;
  archive)
    xcodebuild $common -configuration Release -destination 'generic/platform=iOS' -archivePath build/MyOwnJD.xcarchive -allowProvisioningUpdates -quiet archive
    cat > build/export.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>method</key><string>app-store-connect</string><key>signingStyle</key><string>automatic</string></dict></plist>
PLIST
    xcodebuild -exportArchive -archivePath build/MyOwnJD.xcarchive -exportOptionsPlist build/export.plist -exportPath dist -allowProvisioningUpdates -quiet
    echo "-> ios/dist/ ($version, build $build): upload with Xcode's Organizer or xcrun altool / Transporter"
    ;;
  *)
    echo "usage: build.sh [simulator|device|archive]"; exit 1
    ;;
esac
