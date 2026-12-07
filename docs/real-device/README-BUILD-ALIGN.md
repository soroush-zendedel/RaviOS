# Build & install alignment (bare-metal first)

## Defaults (after this package)

| Item | Old | New |
|------|-----|-----|
| `RAVIOS_DOCKER_DATA` | `Create` (16G disk.img + fixed UUID docker) | **`None`** (small EFI+rootfs disk.img only) |
| Docker discovery | Fixed FS UUID `6666…` / label `revayat` | **PARTLABEL `RAVIOS-*-DOCKER`**, LABEL `RAVIOS-DOCKER`, optional `/etc/ravios/docker-data.conf` |
| App seed tree | Only when Create | **Always** prepared for `package-install-payload` |
| `disk.img` | Required large image | Optional VM/smoke; **oneclick does not use it** |

## Host flow

```bash
# copy overlay + scripts from this zip into the tree, then:
./build.sh                          # no 16G docker embed
./scripts/package-install-payload.sh
sudo ./scripts/ravios-oneclick.sh --update   # or full install
```

Optional VM image with embedded docker-data:

```bash
./build.sh --docker-data Create --disk-size 16G
./build.sh --export-image
```

## Why Docker failed on first successful desktop boot

Runtime still could not bind `/var/lib/docker` when discovery expected the legacy fixed UUID while the installer created `RAVIOS-*-DOCKER` with a random UUID. Fixes:

1. Overlay `ravios-docker-data` recognizes installer labels  
2. `install-ravios-payload.sh` writes `etc/ravios/docker-data.conf` with real PARTUUID into each RootFS  

Rebuild + A/B update to pick these up on hardware.
