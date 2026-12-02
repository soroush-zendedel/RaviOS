# Import and Refresh

## Import – create a complete Bundle

```sh
ravi import <image> [--name <cli_name>] [--update]
ravi import --scan          # list images without a Bundle
ravi import --scan --yes    # import all of them
```

### Workflow

1. Ensure Docker image is available (local / registry / mirror).
2. Stage directory: `SEED_ROOT/<cli>.staging.$$`
3. Write `app.json` from `/etc/ravios/app-template.json` (template is **not** a live definition).
4. `docker save` → `image/<safe-name>.tar` (archive **retained** after any later load).
5. Create `config/`, `configs/`, `scripts/`, `assets/`.
6. Run `bundle-validator.sh bundle` on the staging tree.
7. Atomic `mv` staging → `SEED_ROOT/<cli>`.
8. Register CLI symlink via `ensure_cli_links`.

### Existing Bundle

| Situation | Behaviour |
|-----------|-----------|
| Same image, already present | Report existing; refresh CLI links |
| Different image, no `--update` | Error; suggest `--name` or `--update` |
| `--update` | Update `image` field, re-export archive, re-validate; **preserve** `configs/`, scripts, assets |

## Refresh – never invent applications

```sh
ravi refresh
```

- Discovers directories under `SEED_ROOT` that contain `app.json`.
- Validates each Bundle.
- Refreshes CLI links for **valid** Bundles only.
- Does **not** scan Docker images to create manifests.
- Points operators to `ravi import` for new Bundles.

## Error recovery

- Failed validation of a staged import → staging removed; nothing registered.
- Failed `docker save` → staging removed.
- Image load from Bundle archive never deletes the archive file.
- Invalid existing Bundle → skipped by refresh/list; start fails with a clear error.
