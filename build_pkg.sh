#!/bin/bash
# Build the "NTFuse.pkg" installer (+ .dmg) from the self-contained app.
#
# On another Mac the user just: double-clicks .pkg -> Continue -> Install ->
# enter the admin password -> the app lands in /Applications and
# postinstall prepares the fuse-t driver automatically. No Homebrew,
# no internet, no System Extension approval (fuse-t loopback NFS).
#
# Optional env vars:
#   SKIP_BUILD=1                  Skip building the .app (reuse existing one)
#   SIGN_IDENTITY="Developer ID Application: ... (TEAMID)"
#                                 Sign the .app with Developer ID
#   PKG_SIGN_IDENTITY="Developer ID Installer: ... (TEAMID)"
#                                 Sign the .pkg
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="NTFuse"
APP_SRC="$DIR/build/$APP_NAME.app"
HELPERS_SRC="$APP_SRC/Contents/Resources/Helpers"
STAGING="$DIR/build/pkg-root"
DMG_STAGING="$DIR/build/dmg-root"
PKG_OUT="$DIR/build/$APP_NAME.pkg"
DMG_OUT="$DIR/build/$APP_NAME.dmg"
VERSION="$(grep -m1 '^VERSION=' "$DIR/package_app.sh" | cut -d'"' -f2)"
VERSION="${VERSION:-1.1.0}"

if [ "${SKIP_BUILD:-0}" != "1" ]; then
    "$DIR/package_app.sh"
fi

if [ ! -d "$APP_SRC" ]; then
    echo "ERROR: $APP_SRC does not exist. Run ./package_app.sh first." >&2
    exit 1
fi
if [ ! -x "$HELPERS_SRC/ntfs-3g" ] || [ ! -x "$HELPERS_SRC/go-nfsv4" ]; then
    echo "ERROR: bundled Helpers are incomplete in $HELPERS_SRC" >&2
    echo "Rebuild with ./package_app.sh (do not reuse an old .app copy)." >&2
    exit 1
fi

LIBFUSE_T=""
for cand in \
    "/Library/Application Support/fuse-t/lib/libfuse-t.dylib" \
    /usr/local/lib/libfuse-t.dylib; do
    if [ -e "$cand" ]; then LIBFUSE_T="$cand"; break; fi
done
if [ -z "$LIBFUSE_T" ]; then
    echo "ERROR: libfuse-t.dylib not found for the system payload." >&2
    exit 1
fi

FUSE_T_DIR_SYSTEM="/Library/Application Support/fuse-t"

echo "==> Staging payload installer v$VERSION..."
rm -rf "$STAGING" "$DMG_STAGING"
mkdir -p "$STAGING/Applications"
mkdir -p "$STAGING/Library/Application Support/fuse-t/bin"
mkdir -p "$STAGING/Library/Application Support/fuse-t/cfg"
mkdir -p "$STAGING/usr/local/lib"

cp -R "$APP_SRC" "$STAGING/Applications/$APP_NAME.app"
# Payload fuse-t NFS server = same binary as the bundled one.
cp -L "$HELPERS_SRC/go-nfsv4" "$STAGING/Library/Application Support/fuse-t/bin/go-nfsv4-1.0.49"
chmod +x "$STAGING/Library/Application Support/fuse-t/bin/go-nfsv4-1.0.49"
if [ -f "$HELPERS_SRC/fuse-t.ini" ]; then
    cp "$HELPERS_SRC/fuse-t.ini" "$STAGING/Library/Application Support/fuse-t/cfg/fuse-t.ini"
elif [ -f "$FUSE_T_DIR_SYSTEM/cfg/fuse-t.ini" ]; then
    cp "$FUSE_T_DIR_SYSTEM/cfg/fuse-t.ini" "$STAGING/Library/Application Support/fuse-t/cfg/fuse-t.ini"
fi
# Pristine fuse-t library (original fuse-t install name) for the system symlink.
cp -L "$LIBFUSE_T" "$STAGING/usr/local/lib/libfuse-t.dylib"

SCRIPTS_DIR="$DIR/packaging/scripts"
chmod +x "$SCRIPTS_DIR/postinstall"

echo "==> Building .pkg..."
rm -f "$PKG_OUT"
PKG_SIGN_ARGS=()
if [ -n "${PKG_SIGN_IDENTITY:-}" ]; then
    PKG_SIGN_ARGS=(--sign "$PKG_SIGN_IDENTITY")
fi
pkgbuild \
    --root "$STAGING" \
    --install-location "/" \
    --component-plist "$DIR/packaging/component.plist" \
    --scripts "$SCRIPTS_DIR" \
    --identifier "com.user.ntfuse.pkg" \
    --version "$VERSION" \
    ${PKG_SIGN_ARGS[@]+"${PKG_SIGN_ARGS[@]}"} \
    "$PKG_OUT"

echo "==> Building .dmg (pkg + short guide)..."
mkdir -p "$DMG_STAGING"
cp "$PKG_OUT" "$DMG_STAGING/$APP_NAME.pkg"
if [ -d "$DIR/licenses" ]; then
    mkdir -p "$DMG_STAGING/Licenses"
    cp "$DIR"/licenses/*.txt "$DMG_STAGING/Licenses/"
    cp "$DIR/THIRD_PARTY_NOTICES.md" "$DMG_STAGING/Licenses/" 2>/dev/null || true
fi
cat > "$DMG_STAGING/Read Me.txt" << 'TXT'
NTFuse - Installation
======================

1. Double-click "NTFuse.pkg"
2. Click Continue, then Install, and enter your Mac admin password.
3. Done. Open "NTFuse" from the Applications folder / Spotlight.
4. Plug in your NTFS hard disk, click NTFuse in the top menu bar,
   then click "Enable Read & Write".

No Homebrew needed, no internet needed. The NTFS driver (ntfs-3g + fuse-t)
is included in the installer. Third-party license texts are in the
Licenses folder of this disk image and inside the app bundle.

macOS security note:
This build is not signed with an Apple Developer ID (not notarized), so a
Mac opening a downloaded file for the first time may show a warning that
the app cannot be checked. If that happens:
- Right-click (or Control-click) the .pkg file, choose Open, then Open.
- Or run in Terminal:
    xattr -dr com.apple.quarantine "/Applications/NTFuse.app"

Requirements: Apple Silicon Mac (M1 or later), macOS 13 or newer.
TXT
rm -f "$DMG_OUT"
hdiutil create -volname "$APP_NAME" -srcfolder "$DMG_STAGING" -ov -format UDZO "$DMG_OUT" >/dev/null

# Quick verification: expand the .pkg and check payload + postinstall.
EXPAND_DIR="$DIR/build/pkg-expand-check"
rm -rf "$EXPAND_DIR"
pkgutil --expand "$PKG_OUT" "$EXPAND_DIR" >/dev/null
if ! lsbom "$EXPAND_DIR/Bom" | grep -q "Applications/NTFuse.app/Contents/MacOS/NTFuse"; then
    echo "ERROR: .pkg payload does not contain the app." >&2
    exit 1
fi
if ! lsbom "$EXPAND_DIR/Bom" | grep -q "Library/Application Support/fuse-t/bin/go-nfsv4-1.0.49"; then
    echo "ERROR: .pkg payload does not contain the fuse-t server." >&2
    exit 1
fi
test -x "$EXPAND_DIR/Scripts/postinstall" || {
    echo "ERROR: postinstall is missing from the .pkg." >&2
    exit 1
}
rm -rf "$EXPAND_DIR"

echo "==> Done!"
echo "Installer : $PKG_OUT"
echo "DMG       : $DMG_OUT"
du -sh "$PKG_OUT" "$DMG_OUT"
