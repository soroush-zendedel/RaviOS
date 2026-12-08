# RaviOS Build Logs

The Ubuntu host build driver (`./build.sh`) writes one timestamped log per invocation here:

```text
artifacts/logs/build-YYYYMMDD-HHMMSS-PID.log
```

The log captures the build driver's standard output and standard error while continuing to display them in the terminal. It includes successful builds and failed build attempts. Log files are local build artifacts and are intentionally ignored by Git.

After a successful Buildroot build, `./build.sh` refreshes `docs/system-inventory.md` using the Bash generator at `tools/generate-system-inventory.sh`. The generator reads the active Buildroot output through Docker and requires no Python installation. If inventory collection fails, the build log records the warning and the previous inventory report is preserved.
