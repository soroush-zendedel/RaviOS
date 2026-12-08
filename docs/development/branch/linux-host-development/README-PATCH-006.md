# Light rebuild (avoid --fresh for single-package changes)

## When NOT to use --fresh

`--fresh` runs `make clean` and rebuilds **every** package. Use it only when the
tree is corrupted or you intentionally want a wipe.

## GRUB chainload fix (modules) — light path

You already applied `ravios_x86_64_defconfig` + `post-image.sh` from the
chainload-modules patch. Rebuild **only GRUB** + incremental image:

```bash
# Host:
./build.sh --rebuild grub2

# Then package + install:
./scripts/package-install-payload.sh
sudo ./scripts/ravios-oneclick.sh --update --yes --tag "grub-chainfix"
```

Or via oneclick:

```bash
sudo ./scripts/ravios-oneclick.sh --build-only --yes --rebuild-pkg grub2
sudo ./scripts/ravios-oneclick.sh --update --yes --tag "grub-chainfix"
```

What this does:

1. Re-apply defconfig (picks up `BR2_TARGET_GRUB2_BUILTIN_MODULES_EFI`)
2. `make grub2-dirclean` + `make grub2-rebuild`
3. Normal incremental `make` (post-image copies `.mod` files onto `efi-part`)

Unchanged packages are **not** recompiled.

## Other examples

```bash
./build.sh --rebuild linux          # kernel only + incremental make
./build.sh --rebuild grub2,linux
./build.sh                          # pure incremental (no forced package rebuild)
```

## --fresh still means

`clean-rootfs` + `make clean` + defconfig + full build (hours). Keep for rare cases.
