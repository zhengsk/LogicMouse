#!/bin/zsh
# 制作可分发的安装包 build/LogicMouse-<版本>.dmg：通用二进制、Developer ID 签名、苹果公证。
#
# 公证凭据只需保存一次（会提示输入 Apple ID、App 专用密码和团队 ID）：
#   xcrun notarytool store-credentials LogicMouse
#
# 可选变量：SIGN_ID 指定证书；NOTARY_PROFILE 指定凭据名称；SKIP_NOTARIZE=1 只试打包，产物不能分发。
set -euo pipefail
cd "${0:A:h}/.."
APP=build/LogicMouse.app
PROFILE=${NOTARY_PROFILE:-LogicMouse}
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' scripts/Info.plist)
DMG=build/LogicMouse-$VERSION.dmg
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

SIGN_ID=${SIGN_ID:-$(security find-identity -v -p codesigning | awk '/Developer ID Application/ {print $2; exit}')}
[[ -n $SIGN_ID ]] || { echo "没有找到 Developer ID Application 证书" >&2; exit 1; }
if [[ -z ${SKIP_NOTARIZE:-} ]] && ! xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null; then
    echo "公证凭据“$PROFILE”不可用，请先运行：xcrun notarytool store-credentials $PROFILE" >&2
    exit 1
fi

notarize() {
    [[ -z ${SKIP_NOTARIZE:-} ]] || return 0
    local result id
    result=$(xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait --output-format json)
    if [[ $(plutil -extract status raw -o - - <<<"$result") != Accepted ]]; then
        id=$(plutil -extract id raw -o - - <<<"$result")
        xcrun notarytool log "$id" --keychain-profile "$PROFILE" >&2
        exit 1
    fi
    xcrun stapler staple "$2"
}

UNIVERSAL=1 SIGN_ID=$SIGN_ID scripts/build-app.sh

# 先公证应用本身，这样拖到“应用程序”后不联网也能通过检查。
ditto -c -k --keepParent "$APP" "$WORK/LogicMouse.zip"
notarize "$WORK/LogicMouse.zip" "$APP"

mkdir "$WORK/dmg"
ditto "$APP" "$WORK/dmg/LogicMouse.app"
ln -s /Applications "$WORK/dmg/Applications"
rm -f "$DMG"
hdiutil create -quiet -volname LogicMouse -srcfolder "$WORK/dmg" -format UDZO "$DMG"
codesign --sign "$SIGN_ID" --timestamp "$DMG"
notarize "$DMG" "$DMG"

echo "已生成 $DMG"
shasum -a 256 "$DMG"
