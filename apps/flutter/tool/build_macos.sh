#!/bin/sh
set -eu

flutter_bin=${FLUTTER:-}
if [ -z "$flutter_bin" ]; then
  for candidate in \
    "$(dirname -- "$(dirname -- "$(command -v dart 2>/dev/null || true)")")/flutter" \
    /opt/homebrew/bin/flutter \
    /usr/local/bin/flutter \
    /Users/arsenij/development/flutter/bin/flutter \
    /Users/arsenij/flutter/bin/flutter \
    /opt/flutter/bin/flutter
  do
    if [ -x "$candidate" ]; then
      flutter_bin=$candidate
      break
    fi
  done
fi
if [ -z "$flutter_bin" ]; then
  flutter_bin=flutter
fi
if ! command -v "$flutter_bin" >/dev/null 2>&1; then
  echo "Flutter 3.50.4+ is required. Install Flutter and add its bin directory to PATH, or run FLUTTER=/path/to/flutter/bin/flutter sh tool/build_macos.sh." >&2
  exit 1
fi

app_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$app_dir"
arch=$(uname -m)
sdk=$(xcrun --sdk macosx --show-sdk-path)
build="$app_dir/build/command-line"
mkdir -p "$build"
stage=$(mktemp -d "$build/.bundle.XXXXXX")
trap 'rm -rf "$stage"' EXIT

"$flutter_bin" precache --macos
"$flutter_bin" pub get
"$flutter_bin" assemble --no-version-check --output="$build/macos/" \
  -dTargetPlatform=darwin -dTargetFile=lib/main.dart -dBuildMode=release \
  -dConfiguration=Release "-dDarwinArchs=$arch" "-dSdkRoot=$sdk" \
  -dTreeShakeIcons=true -dXcodeBuildScript=build release_macos_bundle_flutter_assets

bundle="$stage/Epilogue.app"
contents="$bundle/Contents"
frameworks="$contents/Frameworks"
mkdir -p "$frameworks" "$contents/MacOS" "$contents/Resources"
ditto "$build/macos/FlutterMacOS.framework" "$frameworks/FlutterMacOS.framework"
ditto "$build/macos/App.framework" "$frameworks/App.framework"

xcrun --sdk macosx swiftc -O -swift-version 5 -target "$arch-apple-macos12.0" -sdk "$sdk" \
  -F "$frameworks" -framework FlutterMacOS -Xlinker -rpath -Xlinker '@executable_path/../Frameworks' \
  macos/Runner/AppDelegate.swift macos/Runner/MainFlutterWindow.swift \
  macos/Flutter/GeneratedPluginRegistrant.swift -o "$contents/MacOS/Epilogue"

ARCHS="$arch" TARGET_BUILD_DIR="$stage" EXECUTABLE_FOLDER_PATH="Epilogue.app/Contents/MacOS" \
  TEMP_DIR="$stage" /bin/sh tool/build_bridge.sh

icons="macos/Runner/Assets.xcassets/AppIcon.appiconset"
iconset="$stage/AppIcon.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
  cp "$icons/app_icon_$size.png" "$iconset/icon_${size}x$size.png"
  cp "$icons/app_icon_$((size * 2)).png" "$iconset/icon_${size}x$size@2x.png"
done
iconutil -c icns "$iconset" -o "$contents/Resources/AppIcon.icns"

version=$(awk '$1 == "version:" { print $2 }' pubspec.yaml)
identifier=$(awk '$1 == "PRODUCT_BUNDLE_IDENTIFIER" { print $3 }' macos/Runner/Configs/AppInfo.xcconfig)
sed -e 's/$(DEVELOPMENT_LANGUAGE)/ru/g' -e 's/$(EXECUTABLE_NAME)/Epilogue/g' \
  -e "s/\$(PRODUCT_BUNDLE_IDENTIFIER)/$identifier/g" -e 's/$(PRODUCT_NAME)/Epilogue/g' \
  -e "s/\$(FLUTTER_BUILD_NAME)/${version%+*}/g" -e "s/\$(FLUTTER_BUILD_NUMBER)/${version#*+}/g" \
  -e 's/$(MACOSX_DEPLOYMENT_TARGET)/12.0/g' -e 's/$(PRODUCT_COPYRIGHT)/Epilogue/g' \
  macos/Runner/Info.plist > "$contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleIconFile AppIcon' "$contents/Info.plist"

codesign --force --sign - "$frameworks/FlutterMacOS.framework"
codesign --force --sign - "$frameworks/App.framework"
codesign --force --sign - "$bundle"
codesign --verify --deep --strict "$bundle"

output="$build/Epilogue.app"
rm -rf "$output"
mv "$bundle" "$output"
printf '%s\n' "$output"
