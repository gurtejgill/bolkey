#!/usr/bin/env bash
set -euo pipefail

# Stamp your own reverse-domain Bundle ID prefix, App Group, and legal/copyright name
# across Android, iOS, and LICENSE before submitting to App Store & Google Play.
#
# Usage:
#   bash scripts/configure_identity.sh "com.yourname" "Your Full Name"

if [[ $# -lt 2 ]]; then
  echo "Usage: $0 <bundle-prefix> \"<Your Name>\""
  echo "Example: $0 com.jassisingh \"Jassi Singh\""
  exit 1
fi

PREFIX="$1"
DEV_NAME="$2"
APP_ID="${PREFIX}.bolkey"
APP_GROUP="group.${APP_ID}.shared"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "Configuring BolKey identity:"
echo "  Developer Name : $DEV_NAME"
echo "  Bundle / App ID: $APP_ID"
echo "  iOS App Group  : $APP_GROUP"

python3 - "$ROOT" "$PREFIX" "$APP_ID" "$APP_GROUP" "$DEV_NAME" <<'PY'
import os, sys

root, prefix, app_id, app_group, dev_name = sys.argv[1:]

replacements = [
    ("android/app/build.gradle.kts", 'applicationId = "com.bolkey.app"', f'applicationId = "{app_id}"'),
    ("ios/project.yml", "bundleIdPrefix: com.bolkey", f"bundleIdPrefix: {prefix}"),
    ("ios/project.yml", "PRODUCT_BUNDLE_IDENTIFIER: com.bolkey.app.keyboard", f"PRODUCT_BUNDLE_IDENTIFIER: {app_id}.keyboard"),
    ("ios/project.yml", "PRODUCT_BUNDLE_IDENTIFIER: com.bolkey.app", f"PRODUCT_BUNDLE_IDENTIFIER: {app_id}"),
    ("ios/project.yml", "PRODUCT_BUNDLE_IDENTIFIER: com.bolkey.tests", f"PRODUCT_BUNDLE_IDENTIFIER: {app_id}.tests"),
    ("ios/project.yml", "CFBundleURLName: com.bolkey.app", f"CFBundleURLName: {app_id}"),
    ("ios/BolKey/BolKey.entitlements", "group.com.bolkey.shared", app_group),
    ("ios/BolKeyKeyboard/BolKeyKeyboard.entitlements", "group.com.bolkey.shared", app_group),
    ("ios/Shared/SharedStore.swift", 'static let appGroupId = "group.com.bolkey.shared"', f'static let appGroupId = "{app_group}"'),
    ("LICENSE", "Copyright (c) 2026 BolKey Contributors", f"Copyright (c) 2026 {dev_name}"),
]

for rel, old, new in replacements:
    path = os.path.join(root, rel)
    with open(path, "r", encoding="utf-8") as f:
        text = f.read()
    if old in text:
        text = text.replace(old, new)
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
        print(f"  Updated {rel}")
    else:
        print(f"  Skipped {rel} (already customized)")
PY

echo "Done! Verify with: git diff"
