#!/usr/bin/env bash
# Builds the Android app from the game's files. Run from app/ by .github/workflows/android.yml.
# Needs: Node 22, JDK 21, the Android SDK, and the offline map pack in ../build/mappack (optional).
set -euo pipefail
RUN="${1:-1}"
npm install --no-audit --no-fund
node build-www.mjs ../build/mappack
[ -d android ] || npx cap add android
npx @capacitor/assets generate --android --assetPath assets \
  --iconBackgroundColor '#1d2733' --iconBackgroundColorDark '#1d2733' --splashBackgroundColor '#1d2733' --splashBackgroundColorDark '#1d2733'
npx cap sync android
node patch-android.mjs "$RUN"
mkdir -p ~/.android && cp keystore/debug.keystore ~/.android/debug.keystore   # the same key every build, so updates install over the old app
(cd android && chmod +x gradlew && ./gradlew assembleDebug --no-daemon --stacktrace)
cp android/app/build/outputs/apk/debug/app-debug.apk ../korfez-tycoon.apk
ls -la ../korfez-tycoon.apk
