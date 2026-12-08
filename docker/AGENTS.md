# Agent instructions — `docker/`

- Read `docker/README.md` and the specific component README before editing an image or build environment.
- Keep the host development container separate from target RootFS packages and target Docker runtime services.
- Check the root Compose file and `build.sh` before changing development-container assumptions.
- Record image base, tag, build context, build arguments, output archive and reproducibility impact.
- Do not commit generated image archives or caches unless they are explicitly required as offline seeds.
- Review privileged mode, host sockets/devices, namespaces and security options as security-sensitive changes.
- Validate helper syntax and build the affected image when Docker is available; state when it was not built.
