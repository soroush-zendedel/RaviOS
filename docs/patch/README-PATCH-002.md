# RaviOS one-click UX — --yes / --clean / --payload / --build

Replace:

```text
scripts/ravios-oneclick.sh
```

## New flags

| Flag | Meaning |
|------|---------|
| `--yes` / `-y` | Answer every confirmation with yes; only progress is printed |
| `--clean` | Run `./build.sh --clean` then `./build.sh --clean-rootfs` |
| `--build` | Force a Buildroot rebuild before update/install |
| `--payload PATH` | Use this `install-payload-*` dir (skips picker) |

## Examples

```bash
# Clean only, no prompts
sudo ./scripts/ravios-oneclick.sh --clean --yes

# A/B update with existing latest payload, no prompts
sudo ./scripts/ravios-oneclick.sh --update --yes

# Rebuild, then A/B update, no prompts
sudo ./scripts/ravios-oneclick.sh --update --build --yes

# Clean, rebuild, update
sudo ./scripts/ravios-oneclick.sh --clean --update --build --yes

# Explicit payload
sudo ./scripts/ravios-oneclick.sh --update --yes \
  --payload artifacts/install-payload-2026-12-07...
```

## Behaviour notes

- **`--yes` does not rebuild by default** on `--update` / install paths when a payload already exists. Pass **`--build`** to force rebuild (avoids multi-hour surprise builds).
- If there is **no** payload and you use `--yes`, it will build one.
- Interactive update: "build a newer payload?" defaults to **No** (Enter = no).
- Final disk-write confirmations still go through `ask_yes` (auto-accepted with `--yes`).
- Menu includes a **Clean** entry.

## Safety

Destructive steps still call the underlying scripts with their confirm tokens; `--yes` only skips the human prompts in this driver.
