#!/bin/bash
# 打未签名 IPA 的唯一实现：GitHub Actions / Codemagic / Azure Pipelines / 本地 Mac 都调这个脚本。
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="HarKey"
APPEX_NAME="HarKeyKeyboard"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "错误：缺少 xcodegen，先执行 brew install xcodegen" >&2
  exit 1
fi

xcodegen generate --spec project.yml

# 构建号用时间戳：iOS 会缓存键盘扩展，版本号不变时覆盖安装经常还是旧键盘
BUILD_NUMBER="${HARKEY_BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}"
echo "构建号：$BUILD_NUMBER"

xcodebuild \
  -project "$APP_NAME.xcodeproj" \
  -scheme "$APP_NAME" \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build

APP="build/Build/Products/Release-iphoneos/$APP_NAME.app"
APPEX="build/Build/Products/Release-iphoneos/$APPEX_NAME.appex"

if [ ! -d "$APP" ]; then
  echo "错误：找不到 $APP，构建没有产出应用包" >&2
  exit 1
fi

# 正常情况 Xcode 会把 .appex 放进 PlugIns，这里再兜底一次
if [ -d "$APPEX" ] && [ ! -d "$APP/PlugIns/$APPEX_NAME.appex" ]; then
  echo "手动嵌入键盘扩展"
  mkdir -p "$APP/PlugIns"
  cp -R "$APPEX" "$APP/PlugIns/"
fi

if [ ! -d "$APP/PlugIns/$APPEX_NAME.appex" ]; then
  echo "错误：键盘扩展没有嵌入 PlugIns，装上去会没有键盘" >&2
  exit 1
fi

rm -rf "$APP/_CodeSignature"
rm -rf Payload "$APP_NAME-unsigned.ipa"
mkdir -p Payload
cp -R "$APP" Payload/
zip -qr "$APP_NAME-unsigned.ipa" Payload

echo "IPA 大小：$(du -h "$APP_NAME-unsigned.ipa" | cut -f1)"
echo "构建号：$BUILD_NUMBER"
echo "完成: $(pwd)/$APP_NAME-unsigned.ipa"
