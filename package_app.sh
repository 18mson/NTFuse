#!/bin/bash
# Build a SELF-CONTAINED "NTFuse.app": ntfs-3g, ntfsfix, the fuse-t
# server (go-nfsv4) and all supporting libraries are bundled under
# Contents/Resources/Helpers, with install names rewritten to
# @loader_path. The result runs on another Mac (Apple Silicon)
# without Homebrew and without internet.
#
# Optional env vars:
#   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
#     When set, all binaries are signed with Developer ID + hardened
#     runtime (ready to notarize). Default: ad-hoc ("-"), enough locally.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="NTFuse"
BUNDLE_DIR="$DIR/build/$APP_NAME.app"
CONTENTS_DIR="$BUNDLE_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
HELPERS_DIR="$RESOURCES_DIR/Helpers"
LIB_DIR="$HELPERS_DIR/lib"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
VERSION="1.1.0"

sign() {
    if [ "$SIGN_IDENTITY" = "-" ]; then
        codesign -s - --force "$1"
    else
        codesign -s "$SIGN_IDENTITY" --force --options runtime --timestamp "$1"
    fi
}

echo "==> Building Release Binary with Swift..."
swift build -c release
RELEASE_BIN="$(swift build -c release --show-bin-path)/NTFuse"

find_first() {
    # find_first <label> <path1> <path2> ...
    local label="$1"; shift
    local p
    for p in "$@"; do
        if [ -e "$p" ]; then
            printf '%s' "$p"
            return 0
        fi
    done
    echo "ERROR: $label not found. Paths tried:" >&2
    local q
    for q in "$@"; do echo "  $q" >&2; done
    return 1
}

NTFS_PREFIX="$(find_first "ntfs-3g-mac" \
    /opt/homebrew/opt/ntfs-3g-mac \
    /usr/local/opt/ntfs-3g-mac \
    /opt/homebrew/Cellar/ntfs-3g-mac/2022.10.3)"
NTFS3G_BIN="$(find_first "ntfs-3g" "$NTFS_PREFIX/bin/ntfs-3g")"
NTFSFIX_BIN="$(find_first "ntfsfix" "$NTFS_PREFIX/bin/ntfsfix")"
LIBNTFS=""
for cand in "$NTFS_PREFIX/lib/libntfs-3g.89.dylib" "$NTFS_PREFIX"/lib/libntfs-3g*.dylib; do
    if [ -e "$cand" ]; then LIBNTFS="$cand"; break; fi
done
if [ -z "$LIBNTFS" ]; then
    echo "ERROR: libntfs-3g not found in $NTFS_PREFIX/lib" >&2
    exit 1
fi

LIBINTL="$(find_first "libintl" \
    /opt/homebrew/opt/gettext/lib/libintl.8.dylib \
    /usr/local/opt/gettext/lib/libintl.8.dylib)"

LIBFUSE_T="$(find_first "libfuse-t" \
    /usr/local/lib/libfuse-t.dylib \
    "/Library/Application Support/fuse-t/lib/libfuse-t.dylib")"

GO_NFS="$(find_first "go-nfsv4" \
    "/Library/Application Support/fuse-t/bin/go-nfsv4-1.0.49" \
    "/Library/Application Support/fuse-t/bin/go-nfsv4" \
    /usr/local/bin/go-nfsv4)"

FUSE_T_INI="$(find_first "fuse-t.ini" \
    "/Library/Application Support/fuse-t/cfg/fuse-t.ini" \
    /usr/local/lib/fuse-t.ini)" || FUSE_T_INI=""

echo "==> Creating macOS App Bundle..."
rm -rf "$BUNDLE_DIR"
mkdir -p "$MACOS_DIR" "$HELPERS_DIR" "$LIB_DIR"

cp "$RELEASE_BIN" "$MACOS_DIR/NTFuse"
chmod +x "$MACOS_DIR/NTFuse"

echo "==> Bundling helpers (ntfs-3g, ntfsfix, fuse-t)..."
# -L: follow Homebrew symlinks so the bundle gets the real binaries.
cp -L "$NTFS3G_BIN"  "$HELPERS_DIR/ntfs-3g"
cp -L "$NTFSFIX_BIN" "$HELPERS_DIR/ntfsfix"
cp -L "$GO_NFS"      "$HELPERS_DIR/go-nfsv4"
cp -L "$LIBFUSE_T"   "$LIB_DIR/libfuse.2.dylib"
cp -L "$LIBNTFS"     "$LIB_DIR/libntfs-3g.89.dylib"
cp -L "$LIBINTL"     "$LIB_DIR/libintl.8.dylib"
if [ -n "$FUSE_T_INI" ]; then
    cp -L "$FUSE_T_INI" "$HELPERS_DIR/fuse-t.ini"
fi

# Third-party license texts travel with the bundled binaries.
if [ -d "$DIR/licenses" ]; then
    mkdir -p "$RESOURCES_DIR/Licenses"
    cp "$DIR"/licenses/*.txt "$RESOURCES_DIR/Licenses/"
    cp "$DIR/THIRD_PARTY_NOTICES.md" "$RESOURCES_DIR/Licenses/" 2>/dev/null || true
fi
chmod +x "$HELPERS_DIR/ntfs-3g" "$HELPERS_DIR/ntfsfix" "$HELPERS_DIR/go-nfsv4"
chmod u+w "$HELPERS_DIR"/* "$LIB_DIR"/* 2>/dev/null || true

echo "==> Rewriting dylib install names to @loader_path (tanpa Homebrew)..."
rewrite_deps() {
    local file="$1"
    # Strip quarantine + read-only flag so install_name_tool can write.
    xattr -cr "$file" 2>/dev/null || true
    chmod u+w "$file" 2>/dev/null || true
    local dep
    while IFS= read -r dep; do
        case "$dep" in
            *"/libfuse.2.dylib"|*"/libfuse-t.dylib")
                install_name_tool -change "$dep" "@loader_path/lib/libfuse.2.dylib" "$file" ;;
            *"/libntfs-3g."*.dylib)
                install_name_tool -change "$dep" "@loader_path/lib/libntfs-3g.89.dylib" "$file" ;;
            *"/libintl.8.dylib")
                install_name_tool -change "$dep" "@loader_path/lib/libintl.8.dylib" "$file" ;;
        esac
    done < <(otool -L "$file" 2>/dev/null | tail -n +2 | awk '{print $1}')
}

# Libraries living in lib/ use plain @loader_path because
# their neighbours in the same folder are what they load.
set_id_and_local_deps() {
    local file="$1" new_id="$2"
    xattr -cr "$file" 2>/dev/null || true
    chmod u+w "$file" 2>/dev/null || true
    install_name_tool -id "$new_id" "$file" || true
    local dep
    while IFS= read -r dep; do
        case "$dep" in
            *"/libintl.8.dylib")
                install_name_tool -change "$dep" "@loader_path/libintl.8.dylib" "$file" ;;
            *"/libntfs-3g."*.dylib)
                install_name_tool -change "$dep" "@loader_path/libntfs-3g.89.dylib" "$file" ;;
            *"/libfuse.2.dylib"|*"/libfuse-t.dylib")
                install_name_tool -change "$dep" "@loader_path/libfuse.2.dylib" "$file" ;;
        esac
    done < <(otool -L "$file" 2>/dev/null | tail -n +2 | awk '{print $1}')
}

rewrite_deps "$HELPERS_DIR/ntfs-3g"
rewrite_deps "$HELPERS_DIR/ntfsfix"
set_id_and_local_deps "$LIB_DIR/libfuse.2.dylib"    "@loader_path/libfuse.2.dylib"
set_id_and_local_deps "$LIB_DIR/libntfs-3g.89.dylib" "@loader_path/libntfs-3g.89.dylib"
set_id_and_local_deps "$LIB_DIR/libintl.8.dylib"     "@loader_path/libintl.8.dylib"

echo "==> Verifying no absolute Homebrew paths remain in bundled helpers..."
LEAK="$(for f in "$HELPERS_DIR/ntfs-3g" "$HELPERS_DIR/ntfsfix" "$LIB_DIR"/*.dylib; do
    otool -L "$f" 2>/dev/null | grep -E '/opt/homebrew|/usr/local/lib/libfuse' || true
done)"
if [ -n "$LEAK" ]; then
    echo "$LEAK"
    echo "ERROR: masih ada path absolut Homebrew di atas. Bundle belum self-contained." >&2
    exit 1
fi

echo "==> Creating Info.plist..."
cat <<EOF > "$CONTENTS_DIR/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>NTFuse</string>
    <key>CFBundleIdentifier</key>
    <string>com.user.ntfuse</string>
    <key>CFBundleName</key>
    <string>NTFuse</string>
    <key>CFBundleDisplayName</key>
    <string>NTFuse</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <false/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>NTFuse uses AppleScript to run ntfs-3g with administrator privileges when mounting NTFS disks.</string>
</dict>
</plist>
EOF

echo "==> Signing helpers first, then the app..."
for f in "$LIB_DIR"/*.dylib "$HELPERS_DIR/ntfs-3g" "$HELPERS_DIR/ntfsfix" "$HELPERS_DIR/go-nfsv4"; do
    sign "$f"
done
if [ "$SIGN_IDENTITY" = "-" ]; then
    codesign -s - --force --deep "$BUNDLE_DIR"
else
    codesign -s "$SIGN_IDENTITY" --force --deep --options runtime --timestamp "$BUNDLE_DIR"
fi

xattr -cr "$BUNDLE_DIR" 2>/dev/null || true

echo "==> Verifying bundled ntfs-3g runs without Homebrew in PATH..."
if ! "$HELPERS_DIR/ntfs-3g" --version 2>&1 | grep -q "ntfs-3g"; then
    echo "ERROR: bundled ntfs-3g does not run after bundling." >&2
    "$HELPERS_DIR/ntfs-3g" --version || true
    exit 1
fi
codesign --verify --deep --strict "$BUNDLE_DIR"

echo "==> Done! App created at:"
echo "$BUNDLE_DIR"
du -sh "$BUNDLE_DIR"
