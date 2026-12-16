#!/bin/sh
# Renders the app icon (1024 px, opaque, as the App Store wants it): frontend/public/logo.svg on the dark ground of the Android icon.
# Only needed when the logo changes; the result is committed (App/Assets.xcassets/AppIcon.appiconset/icon-1024.png).
set -e
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
swiftc -o "$tmp/make-icon" tools/make-icon.swift
"$tmp/make-icon" ../frontend/public/logo.svg App/Assets.xcassets/AppIcon.appiconset/icon-1024.png
rm -rf "$tmp"
