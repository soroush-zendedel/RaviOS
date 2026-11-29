# Buildroot Packages

You should add packages via buildroot-external like this:

find it's name in buildroot-external packages and add it like to deconfig file:

> buildroot-external\configs\ravios_x86_64_defconfig

```text
BR2_PACKAGE_BASH=y
BR2_PACKAGE_ZSH=y
BR2_PACKAGE_STARSHIP=y
```

then create a folder in package folder by it's name:

> buildroot-external\package\starship

```text
buildroot-external\package\starship\Config.in
buildroot-external\package\starship\starship.mk
buildroot-external\package\starship\starship.hash
```

then run this command:

```Powershell
docker exec -it ravios-dev make -C /workspace/buildroot O=/workspace/output BR2_EXTERNAL=/workspace/buildroot-external ravios_x86_64_defconfig
```

check errors!

then run this:

> download packages:

```Powershell
docker exec ravios-dev make -C /workspace/buildroot O=/workspace/output BR2_EXTERNAL=/workspace/buildroot-external starship-source V=1 

> build new packages:

```Powershell
docker exec ravios-dev make -C /workspace/buildroot O=/workspace/output BR2_EXTERNAL=/workspace/buildroot-external starship 
```

> Check

```Powershell
docker exec ravios-dev sh -lc "echo '===== ZSH CONFIG ====='; grep -E '^BR2_PACKAGE_(ZSH|STARSHIP)=' /workspace/output/.config; echo; echo '===== INSTALLED BINARIES ====='; ls -lh /workspace/output/target/bin/zsh /workspace/output/target/usr/bin/starship"
```

then build!

```Powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass

docker exec -it ravios-dev make -C /workspace/buildroot O=/workspace/output BR2_EXTERNAL=/workspace/buildroot-external ravios_x86_64_defconfig


.\build.ps1 -clean
.\build.ps1 -CleanRootfs
.\build.ps1 -RefreshConfig

.\build.ps1 -Target VMware -DockerData Create -DiskSize 16G

```

## Check and ReCheck

### Search for a package

```Powershell
docker exec ravios-dev sh -lc "echo '===== ZSH IN TARGET ====='; find /workspace/output/target -type f -name zsh -o -type l -name zsh; echo; echo '===== ZSH BUILD DIRECTORY ====='; ls -ld /workspace/output/build/zsh-* 2>/dev/null; echo; echo '===== ZSH BUILD STAMPS ====='; ls -la /workspace/output/build/zsh-*/.stamp_* 2>/dev/null"
===== ZSH IN TARGET =====

===== ZSH BUILD DIRECTORY =====

===== ZSH BUILD STAMPS =====
PS C:\Users\Soroush\Downloads\RaviOS-application-manager>
```

there is no package!

### Download and build that package

```Powershell
docker exec ravios-dev make -C /workspace/buildroot O=/workspace/output BR2_EXTERNAL=/workspace/buildroot-external zsh
```

### Verify that package

```Powershell
docker exec ravios-dev sh -lc "echo '===== ZSH EXECUTABLE ====='; ls -lah /workspace/output/target/bin/zsh*; echo; echo '===== ZSH VERSION ====='; /workspace/output/target/bin/zsh --version; echo; echo '===== SHELLS ENTRY ====='; grep -n '/bin/zsh' /workspace/output/target/etc/shells"
```

> Then add packages files to external-root and make your changes
after that:

### Build

to make files available in output we should build

```Powershell
docker exec ravios-dev sh -lc "make -C /workspace/buildroot O=/workspace/output target-finalize"

```

and:

```Powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass

docker exec -it ravios-dev make -C /workspace/buildroot O=/workspace/output BR2_EXTERNAL=/workspace/buildroot-external ravios_x86_64_defconfig


.\build.ps1 -clean
.\build.ps1 -CleanRootfs
.\build.ps1 -RefreshConfig

.\build.ps1 -Target VMware -DockerData Create -DiskSize 16G

```
