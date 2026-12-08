# RaviOS merged ravios-apps seed integration

Based on the supplied `RaviOS.zip`, with the ravios-apps seed changes merged additively.

## Preservation
- A/B slot metadata and `--tag` support are retained.
- GRUB chainload module installation and GRUB synchronization are retained.
- RootFS `e2fsck` / `resize2fs` handling and install verification are retained.
- Existing `ravios-oneclick.sh` modes and options are retained.
- Existing project files and application Bundle contents are retained.

## Changes
- `post-image.sh` prepares the Docker Data seed tree in `RAVIOS_DOCKER_DATA=None` mode as well as `Create` mode. In `None` mode this is for payload packaging only, not disk.img embedding.
- `package-install-payload.sh` copies `artifacts/ravios-apps` into `docker-data-seed/ravios-apps` for bare-metal install payloads.
- `install-ravios-payload.sh` preserves its install behavior and reports when ravios-apps seed content is present.
- `configure-ravios-docker-data.sh` seeds Bundles onto Docker Data without deleting unrelated files or source-absent files already on the partition.
- `S70ravios-apps` discovers `image/*.tar`, `image/*.tar.gz`, and `image/*.tgz`, retaining legacy root-level `image.tar` support.
- `ravios-oneclick.sh` clarifies the Docker Data prompt without removing existing options or modes.

## Validation
- `bash -n` passed for all modified Bash scripts.
- `sh -n` passed for `post-image.sh` and `S70ravios-apps`.
- Static checks passed for slot tags, GRUB chainload support, `resize2fs`, and oneclick modes/options.
- Patch dry-run against the supplied original RaviOS tree passed.

A full Buildroot build, physical-disk installation, and runtime container test have not been performed. Run those before production use.

## Apply companion patch
From the directory containing the `RaviOS/` project directory:

```sh
patch -p1 --dry-run < RaviOS-ravios-apps-merged.patch
patch -p1 < RaviOS-ravios-apps-merged.patch
```
