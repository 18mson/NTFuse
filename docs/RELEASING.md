# Publishing a release (maintainers)

This document is for maintainers. End users only need the `.pkg` from the
[Releases](https://github.com/18mson/NTFuse/releases) page.

## Artifacts are not committed to git

The built `.app`, `.pkg`, and `.dmg` are **not committed to git** (see
`.gitignore`: `build/` is ignored). Publish them as GitHub Release assets
instead, so the repository stays source-only and cloneable.

## Steps

1. Make sure `main` contains the code you want to release and the version
   in `package_app.sh` (`VERSION`) matches the tag you are about to push.
2. Build the artifacts and generate checksums:

```bash
./build_pkg.sh
cd build && shasum -a 256 NTFuse.pkg NTFuse.dmg > SHA256SUMS.txt && cd ..
```

3. Tag the release commit on `origin`:

```bash
git tag -a v1.1.0 -m "NTFuse 1.1.0"
git push origin main v1.1.0
```

4. Create the GitHub release with the artifacts attached. With the GitHub
   CLI (or via the web UI: Releases > Create a new release > choose the
   tag > attach the files):

```bash
gh release create v1.1.0 \
  build/NTFuse.pkg build/NTFuse.dmg build/SHA256SUMS.txt \
  --title "NTFuse 1.1.0" \
  --notes "Self-contained installer (ntfs-3g + fuse-t bundled, no Homebrew needed). Not yet notarized: right-click the .pkg and choose Open on first run, or see the README Gatekeeper note."
```

## Before a notarized release

Ad-hoc-signed builds trigger the Gatekeeper warning described in the
README. For a fully smooth first-run experience on other people's Macs,
sign with a Developer ID and notarize before publishing. The exact
environment variables and `notarytool` commands are in the README under
"Build (maintainers)" > "Optional Developer ID signing".
