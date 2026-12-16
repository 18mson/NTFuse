# Third-party notices

Release builds of NTFuse bundle the following open-source components under
`NTFuse.app/Contents/Resources/Helpers/`. Their license texts live in the
`licenses/` folder of this repository and are copied into the app bundle
(`Contents/Resources/Licenses/`) and the DMG at build time.

| Component | Files in the bundle | License | Text included |
| --- | --- | --- | --- |
| ntfs-3g 2022.10.3 | `ntfs-3g`, `ntfsfix` | GNU GPL v2 | `licenses/ntfs-3g-GPL-2.0.txt` |
| libntfs-3g 2022.10.3 | `lib/libntfs-3g.89.dylib` | GNU LGPL v2 | `licenses/ntfs-3g-LGPL-2.0.txt` |
| fuse-t 1.0.49 | `go-nfsv4`, `lib/libfuse.2.dylib` (libfuse-t), `fuse-t.ini` | fuse-t license (free for non-commercial use, see below); included LIBFUSE code under LGPL | `licenses/fuse-t-LICENSE.txt` |
| GNU gettext runtime | `lib/libintl.8.dylib` | GNU LGPL v2.1 | `licenses/gettext-LGPL-2.1.txt` |

Upstream projects:

- ntfs-3g: https://www.tuxera.com/community/open-source-ntfs-3g/
- fuse-t: https://github.com/fuse-t/fuse-t
- GNU gettext: https://www.gnu.org/software/gettext/

## Important: fuse-t commercial-use restriction

The fuse-t binary distribution license states that it is free for
non-commercial use, and that for commercial use or bundling with commercial
software the vendor has to obtain a commercial license from the fuse-t
authors. NTFuse is distributed free of charge under those terms. If you
intend to sell NTFuse or bundle it into a commercial product, obtain a
commercial fuse-t license first, or replace fuse-t with macFUSE (which has
its own license and, on Apple Silicon, requires System Extension approval
from the user).

## GPL source availability

The ntfs-3g binaries in release builds are unmodified upstream GPLv2
binaries (install names rewritten to `@loader_path`, re-signed). Their
complete corresponding source is available from the ntfs-3g upstream
project linked above. The genuinely license-relevant modifications made by
this project are the build/packaging scripts in this repository
(`package_app.sh`, `build_pkg.sh`), which show exactly how the binaries
were assembled.
