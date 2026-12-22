#!/usr/bin/env bash
# Generates the Android/iOS platform folders around the provided source,
# then applies the iOS Info.plist keys GarageDesk needs.
set -euo pipefail
cd "$(dirname "$0")"

# Existing files (lib/, test/, pubspec.yaml, AndroidManifest.xml) are kept.
flutter create --org lk.gunathilakamotors --project-name garagedesk --platforms=android,ios .
flutter pub get

PLIST="ios/Runner/Info.plist"
if [[ -f "$PLIST" && -x /usr/libexec/PlistBuddy ]]; then
  PB=/usr/libexec/PlistBuddy
  $PB -c "Delete :NSAppTransportSecurity" "$PLIST" 2>/dev/null || true
  $PB -c "Add :NSAppTransportSecurity dict" "$PLIST"
  $PB -c "Add :NSAppTransportSecurity:NSAllowsLocalNetworking bool true" "$PLIST"
  $PB -c "Delete :NSCameraUsageDescription" "$PLIST" 2>/dev/null || true
  $PB -c "Add :NSCameraUsageDescription string 'Take photos of vehicles for job cards.'" "$PLIST"
  $PB -c "Delete :NSPhotoLibraryUsageDescription" "$PLIST" 2>/dev/null || true
  $PB -c "Add :NSPhotoLibraryUsageDescription string 'Attach existing photos to job cards.'" "$PLIST"
  $PB -c "Delete :NSLocalNetworkUsageDescription" "$PLIST" 2>/dev/null || true
  $PB -c "Add :NSLocalNetworkUsageDescription string 'Connect to the GarageDesk server on your workshop network.'" "$PLIST"
  $PB -c "Delete :LSApplicationQueriesSchemes" "$PLIST" 2>/dev/null || true
  $PB -c "Add :LSApplicationQueriesSchemes array" "$PLIST"
  $PB -c "Add :LSApplicationQueriesSchemes:0 string tel" "$PLIST"
  $PB -c "Add :LSApplicationQueriesSchemes:1 string whatsapp" "$PLIST"
  $PB -c "Add :LSApplicationQueriesSchemes:2 string https" "$PLIST"
  $PB -c "Set :CFBundleDisplayName GarageDesk" "$PLIST" 2>/dev/null || true
  echo "iOS Info.plist updated."
else
  echo "Skipped iOS Info.plist changes (not on macOS). See README for the keys to add."
fi

echo "Done. Run: flutter run"
