#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "==> 1. Building Rust tg-ffi staticlib for aarch64-apple-ios"
rustup target add aarch64-apple-ios >/dev/null 2>&1 || true
cargo build -p tg-ffi --release --target aarch64-apple-ios

echo "==> 2. Generating AppIcon (if Pillow is available)"
if command -v python3 >/dev/null 2>&1; then
  python3 scripts/generate_tg_icon.py || true
fi

echo "==> 3. Generating Xcode project with XcodeGen"
if ! command -v xcodegen >/dev/null 2>&1; then
  echo "xcodegen not found. Install via: brew install xcodegen" >&2
  exit 1
fi
pushd ios-tg >/dev/null
xcodegen generate
popd >/dev/null

echo "==> 4. Building unsigned AyuTG.app via xcodebuild (resolves TDLibKit SPM)"
rm -rf build_ios dist
set +e
xcodebuild \
  -project ios-tg/AyuCustomTG.xcodeproj \
  -scheme AyuCustomTG \
  -configuration Release \
  -sdk iphoneos \
  -arch arm64 \
  -derivedDataPath build_ios \
  -clonedSourcePackagesDirPath build_ios/spm \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  ONLY_ACTIVE_ARCH=NO > xcodebuild.log 2>&1
XC_STATUS=$?
set -e

if [ $XC_STATUS -ne 0 ]; then
  echo "xcodebuild failed with exit code $XC_STATUS. Errors:" >&2
  grep -E "error:|fatal error:|BUILD FAILED" xcodebuild.log | tail -n 60 >&2 || tail -n 60 xcodebuild.log >&2
  exit $XC_STATUS
fi

APP_PATH="build_ios/Build/Products/Release-iphoneos/AyuTG.app"
if [ ! -d "$APP_PATH" ]; then
  echo "Build failed: $APP_PATH not found" >&2
  exit 1
fi

echo "==> 5. Packaging unsigned Payload into dist/AyuCustomTG.ipa (ready for Sideloadly)"
mkdir -p dist/Payload
cp -R "$APP_PATH" dist/Payload/
find dist/Payload -name ".DS_Store" -delete

pushd dist >/dev/null
zip -qry AyuCustomTG.ipa Payload
popd >/dev/null

echo "==> Done! IPA path: $ROOT_DIR/dist/AyuCustomTG.ipa"
