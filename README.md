# NTFuse (macOS NTFS Read & Write Manager)

A native macOS menu bar app (SwiftUI) that detects external **NTFS** hard disks and enables **read & write** access with one click, similar to Mounty.

Ships as a self-contained installer: the NTFS driver (ntfs-3g + fuse-t) is bundled inside the app, so end users need no Homebrew, no internet, and no manual driver setup.

---

## Install (end users, recommended)

1. Open **`NTFuse.pkg`** (inside the `.dmg` if you received it that way).
2. Click **Continue**, then **Install**. Enter your Mac admin password when asked.
3. Done. Open **NTFuse** from `/Applications` or Spotlight.
4. Plug in an NTFS hard disk. Click the NTFuse icon in the top menu bar, then **Enable Read & Write**.

### What the installer does automatically

- Installs `NTFuse.app` into `/Applications`.
- The app carries its own driver under `Contents/Resources/Helpers`: `ntfs-3g`, `ntfsfix`, the fuse-t server (`go-nfsv4`), plus `libfuse-t`, `libntfs-3g`, and `libintl` rewritten to `@loader_path`. The app therefore runs on another Mac without depending on Homebrew at all.
- The `postinstall` script prepares fuse-t at the standard system locations (`/Library/Application Support/fuse-t/` plus symlinks in `/usr/local/lib` and `/usr/local/bin`) and registers the app with LaunchServices.

### Why fuse-t instead of macFUSE

- On Apple Silicon, macFUSE is a System Extension that the user must approve manually in System Settings, sometimes needs a reboot, and in some versions needs Reduced Security mode. No installer can bypass that, it is an Apple platform limit.
- fuse-t works in user space through a loopback NFS server. No System Extension, no approval prompt, no reboot. For the user the result is the same: the NTFS partition mounts read-write and appears in Finder.
- Known fuse-t trait: files created on the NTFS volume may leave `._filename` sidecar files (AppleDouble) from the NFS layer. This predates the installer and does not damage data.

### Requirements

- **Apple Silicon** Mac (M1 or later). The bundled driver build is arm64, so on Intel Macs the app shows a clear message that the driver cannot run.
- macOS 13 (Ventura) or newer.
- An admin password when running the `.pkg`, because the installer writes to `/Applications` and `/Library`. This is standard for every macOS installer.

### macOS security warning (until notarized)

Builds from this repository are ad-hoc signed, not Developer ID signed and notarized. On a first download, macOS may warn that the app cannot be checked. If that happens, either:

- Right-click (or Control-click) the `.pkg` file, choose **Open**, then **Open** again.
- Or run this in Terminal after install:

```bash
xattr -dr com.apple.quarantine "/Applications/NTFuse.app"
```

Notarizing properly only matters for public distribution with an Apple Developer account. See the maintainer build section below.

### Alternative without the .pkg: drag the .app, then click Install inside the app

If you received `NTFuse.app` on its own, the app shows a **"Finish this one-time setup"** banner the first time it is opened from outside `/Applications`. Click **Install to Applications & Prepare Driver**, enter the admin password when asked, and the app copies itself to `/Applications`, prepares the system fuse-t symlinks, clears quarantine, and verifies the bundled driver actually runs on that Mac. Click **Open from Applications** to switch to the installed copy.

### Uninstall

1. Quit NTFuse (the **Quit** button in the menu bar), then trash `NTFuse.app` from `/Applications`.
2. Optional, remove the system fuse-t driver the installer placed:

```bash
sudo rm -rf "/Library/Application Support/fuse-t"
sudo rm -f /usr/local/lib/libfuse-t.dylib /usr/local/lib/libfuse.dylib /usr/local/bin/go-nfsv4
```

Remove `/usr/local/lib/libfuse.2.dylib` only if it is a symlink created by this installer and nothing else on the machine uses it.

### If mounting fails with a permission error

If you see a "Full Disk Access permission is required" message, open System Settings > Privacy & Security > Full Disk Access, enable NTFuse, and try again. The app shows a shortcut button to that page when this error occurs.

---

## Build (maintainers)

### One command: app, .pkg installer, and .dmg

```bash
./build_pkg.sh
```

Outputs in `build/`:

- `NTFuse.pkg`: the installer for end users.
- `NTFuse.dmg`: the same `.pkg` plus `Read Me.txt` and the `Licenses/` folder.
- `NTFuse.app`: the built app (also used when only the .app is needed).

Every build takes the driver binaries from your local machine (Homebrew `ntfs-3g-mac`, gettext, and fuse-t 1.0.49 under `/Library/Application Support/fuse-t`). The script stops with a clear message if a source is missing, and verifies after bundling that the bundled `ntfs-3g` runs with no Homebrew paths involved.

### App only

```bash
./package_app.sh
```

### Optional Developer ID signing (for notarization)

```bash
export SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
export PKG_SIGN_IDENTITY="Developer ID Installer: Your Name (TEAMID)"
./build_pkg.sh

# Then notarize and staple the result:
xcrun notarytool submit "build/NTFuse.pkg" --keychain-profile <profile> --wait
xcrun stapler staple "build/NTFuse.pkg"
```

Without those variables the build uses ad-hoc signing (`-`). That is enough for local use and small teams who run the `xattr` command above, but Gatekeeper on other people's Macs will warn until the build is notarized.

### Publishing a GitHub release

The built `.app`, `.pkg`, and `.dmg` are **not committed to git** (see `.gitignore`: `build/` is ignored). Publish them as GitHub Release assets instead, so the repository stays source-only and cloneable:

```bash
./build_pkg.sh
cd build && shasum -a 256 NTFuse.pkg NTFuse.dmg > SHA256SUMS.txt && cd ..

gh release create v1.1.0 \
  build/NTFuse.pkg build/NTFuse.dmg build/SHA256SUMS.txt \
  --title "NTFuse 1.1.0" \
  --notes "Self-contained installer (ntfs-3g + fuse-t bundled, no Homebrew needed). Not yet notarized: right-click the .pkg and choose Open on first run, or see the README Gatekeeper note."
```

### Project structure

- `Package.swift`: Swift Package Manager configuration.
- `Sources/NTFuse/NTFuse.swift`: SwiftUI entry point (`Window` + `MenuBarExtra`).
- `Sources/NTFuse/SetupManager.swift`: completeness checks and self-install to `/Applications` when the app is opened from another folder.
- `Sources/NTFuse/MountManager.swift`: driver binary resolution (bundled first, Homebrew fallback) and mount/unmount/eject execution with administrator authorization.
- `Sources/NTFuse/DiskScanner.swift`: periodic disk and NTFS partition monitoring.
- `Sources/NTFuse/DiskRowView.swift`: disk card UI with action buttons.
- `Sources/NTFuse/MenuBarView.swift`: main menu bar popover, including the setup banner.
- `package_app.sh`: builds the self-contained .app (bundles the driver, rewrites `@loader_path`, signs, verifies, copies license texts into the bundle).
- `build_pkg.sh`: wraps the app into the `.pkg` installer and `.dmg`.
- `packaging/component.plist`: pkgbuild component configuration for the app bundle.
- `packaging/scripts/postinstall`: root script that prepares fuse-t on the system and registers the app.
- `licenses/` and `THIRD_PARTY_NOTICES.md`: license texts for the bundled third-party components.

---

## License

The NTFuse application code in this repository is MIT licensed, see `LICENSE`.

Bundled third-party components keep their own licenses, see `THIRD_PARTY_NOTICES.md` and `licenses/`:

- ntfs-3g: GNU GPL v2 (utilities), GNU LGPL v2 (`libntfs-3g`)
- fuse-t: free for **non-commercial use only**. Commercial use or bundling with commercial software requires a commercial license from the fuse-t authors. NTFuse is distributed free of charge under those terms.
- GNU gettext runtime (`libintl`): GNU LGPL v2.1
