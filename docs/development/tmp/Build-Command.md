# Build Commands

```Powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass

docker exec -it ravios-dev make -C /workspace/buildroot O=/workspace/output BR2_EXTERNAL=/workspace/buildroot-external ravios_x86_64_defconfig


.\build.ps1 -clean
.\build.ps1 -CleanRootfs
.\build.ps1 -RefreshConfig

.\build.ps1 -Target VMware -DockerData Create -DiskSize 16G

```

/usr/bin/ravios-session 2>&1 | tee /tmp/session.log

export LIBGL_ALWAYS_SOFTWARE=1
export GALLIUM_DRIVER=softpipe
/usr/bin/ravios-session

## Docker Pull on Host

Use this:

Windows:

```Powershell
.\scripts\make-image-tar.ps1 portainer/portainer-ce:lts   artifacts\ravios-apps\portainer

.\scripts\make-image-tar.ps1 portainer/portainer-ce:lts artifacts\ravios-apps\portainer --mirror docker.iranserver.com

.\scripts\make-image-tar.ps1 getarcaneapp/manager:latest artifacts\ravios-apps\arcane --mirror docker.iranserver.com

```

OR:

```Powershell
docker pull ghcr.io/getarcaneapp/manager:latest

docker tag ghcr.io/getarcaneapp/manager:latest getarcaneapp/manager:latest

docker save -o artifacts\ravios-apps\arcane\image.tar getarcaneapp/manager:latest

```

Linux:

```Shell
./scripts/make-image-tar.sh portainer/portainer-ce:lts artifacts/ravios-apps/portainer --mirror docker.iranserver.com
```
