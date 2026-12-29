# TurboCPP AppImage

Repackages the official Linux `.deb` release of [vineetchoudhary/TurboCPP](https://github.com/vineetchoudhary/TurboCPP) into a portable `x86_64` AppImage.

> **Disclosure:** AI was used to create the build script, GitHub Actions workflow, and this README.

## Download & Run

Grab the latest `.AppImage` from the [Releases](../../releases) page, mark it executable, and run it:

```bash
chmod +x TurboCPP-*-x86_64.AppImage
./TurboCPP-*-x86_64.AppImage
```

You can verify the download against `SHA256SUMS-appimage.txt` included in each release:

```bash
sha256sum -c SHA256SUMS-appimage.txt
```

## Build Locally

Requirements: `ar` (`binutils`), `tar`, and either `appimagetool` in `PATH` or `curl` (to download and cache `appimagetool` and the AppImage `type2-runtime`).

```bash
# Default: reads ./TurboCPP-Linux-x64.deb and writes ./TurboCPP-<version>-<arch>.AppImage
./build-appimage.sh

# Custom paths
./build-appimage.sh path/to/TurboCPP-Linux-x64.deb path/to/output.AppImage
```

Downloaded `appimagetool` and runtime binaries are cached in `${XDG_CACHE_HOME:-$HOME/.cache}/turbocpp-appimage` (overridable via `CACHE_DIR`).

## Automated Releases

The [Build and Publish AppImage](.github/workflows/build-appimage.yml) workflow:

- Checks `vineetchoudhary/TurboCPP` daily at `06:00 UTC` (and on pushes to `build-appimage.sh` or the workflow file, or manually via `workflow_dispatch`).
- Downloads `TurboCPP-Linux-x64.deb` and verifies its SHA-256 checksum against upstream `SHA256SUMS-linux.txt`.
- Builds and smoke-tests the AppImage using `build-appimage.sh`.
- Publishes a GitHub Release tagged with the matching upstream release tag (e.g., `v4.1`), including `SHA256SUMS-appimage.txt`.

Manual dispatch supports specifying an upstream `tag` and setting `force: true` to rebuild and overwrite existing release assets.

## Notes

- This is an unofficial repackaging repository. All TurboCPP software, DOSBox Staging runtime, and trademarks belong to their respective upstream authors.
- Because AppImages do not run `.deb` `postinst` hooks, desktop menu, MIME type, and URL-scheme registration are not performed automatically.
