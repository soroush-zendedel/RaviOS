# Agent instructions — application Bundles

- Read the Bundle directory README, `docs/operations/application-management.md` and the active validator/runtime before changing a manifest.
- Treat `app.json` as an input contract interpreted by RaviOS shell/AWK helpers, not as unrestricted JSON. Verify supported types and nesting in source.
- Keep app-specific state in declared persistent Docker volumes/mounts; distinguish persistent from temporary data.
- Review network exposure, ports, devices, GPU/audio access, capabilities, security options and privileged mode explicitly.
- Do not assume a Docker image archive alone makes an app installable; the Bundle manifest and seed/package path must also be valid.
- Do not add large generated image/model archives to a code patch unless explicitly requested.
- Update the app README and central application-management guide when user-visible behavior or Bundle contracts change.
