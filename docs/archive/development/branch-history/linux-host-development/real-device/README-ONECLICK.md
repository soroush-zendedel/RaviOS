# RaviOS One-Click + Boot Fixes + On-device `ravios` CLI

## Install into the source tree

From `RaviOS-linux-host-development` root:

```bash
cp -a buildroot-external/. ./buildroot-external/
cp scripts/ravios-oneclick.sh ./scripts/
chmod +x ./scripts/ravios-oneclick.sh
# optional: copy docs
mkdir -p docs/operations
cp docs/operations/ab-slot-cli-and-oneclick.md ./docs/operations/
```

Rebuild / A/B-update so the on-device `ravios` command is present in RootFS.

## Host

```bash
sudo ./scripts/ravios-oneclick.sh
```

Interactive menu: A/B update, full install, build, **payload pick/delete**, uninstall.

## On the running RaviOS system

```text
ravios              # menu
ravios status
ravios switch b     # reboot into slot B
ravios confirm      # mark current slot healthy
ravios rollback
```

Full English write-up: `docs/operations/ab-slot-cli-and-oneclick.md`
