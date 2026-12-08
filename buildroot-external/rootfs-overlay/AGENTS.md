# Agent instructions — target RootFS overlay

- Files here are installed into the RaviOS target RootFS; they are not ordinary host tools.
- Inspect the relevant init service, runtime helper, callers and Buildroot package/config before editing.
- Preserve SysV init ordering and existing readiness/identity checks, especially Docker Data gating.
- Prefer POSIX `/bin/sh` and BusyBox-compatible utilities unless the target package configuration explicitly guarantees another interpreter/tool.
- Avoid assumptions about systemd, desktop display managers or a full GNU userland.
- Treat Docker socket access, device mounts, capabilities, namespaces and security options as security-sensitive.
- Validate shell syntax with the interpreter actually used (`sh -n` or Bash only where explicitly required); runtime-test in a target-like environment when possible.
- Update module and central docs when service order, CLI/runtime contracts, storage paths or boot behavior changes.
