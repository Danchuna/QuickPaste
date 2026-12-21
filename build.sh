#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/Cache dist
ARCH="$(uname -m)"
OUT="dist/快捷粘贴.app"
FLAGS=(-O -whole-module-optimization)
SIGNER="${CODE_SIGN_IDENTITY:-}"
if [[ $# -gt 1 ]] || [[ -n "${1:-}" && "$1" != "--local" && "$1" != "--preview" ]]; then
    printf '用法 %s [--local | --preview]\n' "$0" >&2
    exit 2
fi
if [[ "${1:-}" == "--local" ]]; then
    # Keep ad hoc builds separate so they never replace a certificate-signed app.
    mkdir -p dist/local
    OUT="dist/local/快捷粘贴.app"
    SIGNER="-"
elif [[ "${1:-}" == "--preview" ]]; then
    OUT=".build/快捷粘贴预览.app"
    FLAGS=(-D PREVIEW -Onone)
    SIGNER="-"
elif [[ -z "$SIGNER" || "$SIGNER" == "-" ]]; then
    # Never fall back silently to a per-build ad hoc identity for the user's app.
    SIGNER="$(security find-identity -v -p codesigning | awk '/"[Aa]pple Development:/ { print $2 }')"
    if [[ -z "$SIGNER" || "$SIGNER" == *$'\n'* ]]; then
        printf '%s\n' '请用 CODE_SIGN_IDENTITY 指定一个有效的开发签名身份，或使用 ./build.sh --local 在本机编译。' >&2
        exit 1
    fi
fi
STAGE="$(mktemp -d .build/quickpaste-build.XXXXXX)"
trap 'rm -rf -- "$STAGE"' EXIT
APP="$STAGE/快捷粘贴.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -swift-version 5 -parse-as-library -target "$ARCH-apple-macosx13.0" -module-cache-path .build/Cache \
    "${FLAGS[@]}" Sources/*.swift -o "$APP/Contents/MacOS/QuickPaste"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
if [[ "${1:-}" == "--preview" ]]; then
    plutil -replace CFBundleIdentifier -string app.qingtie.Pasteboard.preview "$APP/Contents/Info.plist"
    plutil -replace CFBundleName -string 快捷粘贴预览 "$APP/Contents/Info.plist"
    plutil -replace CFBundleDisplayName -string 快捷粘贴预览 "$APP/Contents/Info.plist"
fi
plutil -lint "$APP/Contents/Info.plist"
codesign --force --sign "$SIGNER" --timestamp=none "$APP"
codesign --verify --strict "$APP"
if [[ -d "$OUT" ]]; then
    # Once a certificate is in use, require updates to match the previous build.
    OLD_REQUIREMENT="$(codesign -d -r- "$OUT" 2>&1 | sed -n 's/^designated => //p')"
    if [[ -n "$OLD_REQUIREMENT" && "$SIGNER" != "-" ]]; then
        codesign --verify --strict "-R=$OLD_REQUIREMENT" "$APP" || {
            printf '%s\n' '新签名与旧版身份不匹配，保留现有应用。请使用与之前相同的开发证书。' >&2
            exit 1
        }
    fi
    mv "$OUT" "$STAGE/previous.app"
    if ! mv "$APP" "$OUT"; then
        mv "$STAGE/previous.app" "$OUT"
        exit 1
    fi
else
    mv "$APP" "$OUT"
fi
codesign --verify --strict "$OUT"
printf '构建完成 %s/%s\n' "$PWD" "$OUT"
