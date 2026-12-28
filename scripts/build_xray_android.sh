#!/usr/bin/env bash
# Builds android/app/libs/xray.aar from the xray Go module (which wraps the
# Patt-Xray-core submodule) with gomobile.
#
# Requires: Go, a JDK, Android SDK platform + NDK, and gomobile
# (go install golang.org/x/mobile/cmd/gomobile@latest && gomobile init).
# ANDROID_HOME / ANDROID_NDK_HOME must point at the SDK and NDK.
set -euo pipefail
cd "$(dirname "$0")/.."

git submodule update --init --depth 1 xray/third_party/xray-core
mkdir -p android/app/libs
cd xray
# -checklinkname=0: github.com/wlynxg/anet (via pion/stun) linknames
# net.zoneCache, which the Go 1.27 linker rejects on Android.
# All ABIs in one AAR (arm64-v8a, armeabi-v7a, x86_64); Flutter's
# --split-per-abi / universal packaging picks the right libgojni.so.
gomobile bind -target=android/arm64,android/arm,android/amd64 -androidapi 24 \
  -ldflags="-checklinkname=0" \
  -o ../android/app/libs/xray.aar .
echo "Built android/app/libs/xray.aar"
