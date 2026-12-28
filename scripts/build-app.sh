#!/bin/zsh
# 构建并签名 build/LogicMouse.app。
# 用固定证书签名，重新构建后“输入监控”授权才不会失效；可用 SIGN_ID 指定证书。
set -euo pipefail
cd "${0:A:h}/.."
APP=build/LogicMouse.app
CONFIG=${CONFIG:-release}   # 调试时用 CONFIG=debug，增量构建更快
FLAGS=(-c "$CONFIG")
if [[ -n ${UNIVERSAL:-} ]]; then FLAGS+=(--arch arm64 --arch x86_64); fi   # 同时支持 Apple 芯片和 Intel

swift build "${FLAGS[@]}" --product LogicMouse
swift build "${FLAGS[@]}" --product lmctl
BIN=$(swift build "${FLAGS[@]}" --show-bin-path)

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/LogicMouse" "$APP/Contents/MacOS/LogicMouse"
cp "$BIN/lmctl" build/lmctl
cp scripts/Info.plist "$APP/Contents/Info.plist"

if [[ ! -f build/AppIcon.icns || scripts/make-icon.swift -nt build/AppIcon.icns ]]; then
    ICONSET=$(mktemp -d)/AppIcon.iconset
    swift scripts/make-icon.swift "$ICONSET"
    iconutil -c icns "$ICONSET" -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/"
cp -R Resources/*.lproj "$APP/Contents/Resources/"

if [[ -z ${SIGN_ID:-} ]]; then
    # 优先用发布证书：与安装包一致，已有的系统授权继续有效。
    SIGN_ID=$(security find-identity -v -p codesigning | awk '/Developer ID Application/ {id=$2; exit} /Apple Development/ && !dev {dev=$2} END {print id ? id : dev}')
fi
codesign --force --options runtime --sign "${SIGN_ID:--}" "$APP"
codesign --verify --strict "$APP"
echo "已生成 $APP"
