#!/bin/zsh
# 编译 SwiftUI 前端并组装 Blip.app
set -e
cd "$(dirname "$0")"

echo "==> swiftc 编译"
mkdir -p build
swiftc -parse-as-library -O -swift-version 5 -target arm64-apple-macos13.0 \
  App/*.swift -o build/Blip 2>&1

echo "==> 组装 bundle"
APP=Blip.app
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp build/Blip $APP/Contents/MacOS/Blip

# 图标: 若 bundle 里没有 icns 则从 assets 生成
if [ ! -f $APP/Contents/Resources/AppIcon.icns ]; then
  echo "==> 生成 icns"
  rm -rf /tmp/cw.iconset && mkdir -p /tmp/cw.iconset
  for sz in 16 32 128 256 512; do
    sips -z $sz $sz assets/icon_1024_alpha.png --out /tmp/cw.iconset/icon_${sz}x${sz}.png >/dev/null
    dbl=$((sz*2))
    sips -z $dbl $dbl assets/icon_1024_alpha.png --out /tmp/cw.iconset/icon_${sz}x${sz}@2x.png >/dev/null
  done
  iconutil -c icns /tmp/cw.iconset -o $APP/Contents/Resources/AppIcon.icns
fi

cat > $APP/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Blip</string>
    <key>CFBundleIdentifier</key><string>dev.xzh.blip</string>
    <key>CFBundleName</key><string>Blip</string>
    <key>CFBundleDisplayName</key><string>Blip</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>2.0</string>
    <key>CFBundleVersion</key><string>2.0</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsLocalNetworking</key><true/>
    </dict>
</dict>
</plist>
PLIST

echo "==> ad-hoc 签名"
codesign --force -s - $APP 2>/dev/null || true

# 刷新 LaunchServices 注册
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f $APP

echo "==> 完成: $APP ($(du -sh $APP | cut -f1))"
