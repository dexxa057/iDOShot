#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${ROOT_DIR}"
chmod +x "${SCRIPT_DIR}/build-dmg.sh" "${SCRIPT_DIR}/test.sh" 2>/dev/null || true

APP_NAME="iDOShot"
VERSION="${VERSION:-1.3.1}"
BUILD_MODE="${1:-native}" # pass --universal for arm64 + x86_64 universal binary

if [[ -d "/Applications/Xcode.app/Contents/Developer" ]]; then
    export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
    SWIFT_BIN="/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift"
else
    SWIFT_BIN="swift"
fi

echo "==> [1/5] Compilation Release de ${APP_NAME}..."
if [[ "${BUILD_MODE}" == "--universal" ]]; then
    "${SWIFT_BIN}" build -c release --arch arm64 --arch x86_64
    BIN_PATH="$("${SWIFT_BIN}" build -c release --arch arm64 --arch x86_64 --show-bin-path)/${APP_NAME}"
else
    "${SWIFT_BIN}" build -c release
    BIN_PATH="$("${SWIFT_BIN}" build -c release --show-bin-path)/${APP_NAME}"
fi

echo "==> [2/5] Génération de l'icône Retina AppIcon.icns..."
mkdir -p build dist
"${SWIFT_BIN}" scripts/generate-icon.swift build/AppIcon.iconset
/usr/bin/iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns

echo "==> [3/5] Assemblage du bundle ${APP_NAME}.app..."
APP_BUNDLE="dist/${APP_NAME}.app"
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
chmod +x "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp "Resources/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${VERSION}" "${APP_BUNDLE}/Contents/Info.plist"
cp "build/AppIcon.icns" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
printf "APPL????" > "${APP_BUNDLE}/Contents/PkgInfo"

echo "==> [4/5] Signature macOS..."
DEV_IDENTITY=""
if [[ "${PUBLIC_RELEASE:-0}" != "1" ]]; then
    DEV_IDENTITY="$(/usr/bin/security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development:/ {print $2; exit}')"
fi
if [[ -n "${DEV_IDENTITY}" ]]; then
    echo "    Certificat détecté : ${DEV_IDENTITY} (préserve les autorisations TCC Enregistrement de l'écran)"
    /usr/bin/codesign --force --deep --options runtime --sign "${DEV_IDENTITY}" "${APP_BUNDLE}"
else
    echo "    Signature ad-hoc universelle (distribution publique / CI)"
    /usr/bin/codesign --force --deep --sign - "${APP_BUNDLE}"
fi
/usr/bin/codesign --verify --verbose=2 "${APP_BUNDLE}"

echo "==> [5/5] Création de l'image disque distribuable DMG..."
DMG_STAGING="build/dmg-staging"
DMG_PATH="dist/${APP_NAME}-${VERSION}.dmg"
rm -rf "${DMG_STAGING}" "${DMG_PATH}"
mkdir -p "${DMG_STAGING}"
cp -R "${APP_BUNDLE}" "${DMG_STAGING}/"
ln -s /Applications "${DMG_STAGING}/Applications"

/usr/bin/hdiutil create \
    -volname "${APP_NAME} ${VERSION}" \
    -srcfolder "${DMG_STAGING}" \
    -ov \
    -format UDZO \
    "${DMG_PATH}"

rm -rf "${DMG_STAGING}"

echo ""
echo "✓ Terminé avec succès !"
echo "  • Application : ${ROOT_DIR}/${APP_BUNDLE}"
echo "  • Image DMG   : ${ROOT_DIR}/${DMG_PATH}"
