# Create offline image.tar seeds for RaviOS apps (Windows / PowerShell).
# Requires Docker Desktop (or any Docker engine) on the host.
#
# Usage:
#   .\make-image-tar.ps1 portainer/portainer-ce:lts artifacts\ravios-apps\portainer
#   .\make-image-tar.ps1 portainer/portainer-ce:lts artifacts\ravios-apps\portainer --mirror docker.iranserver.com
#   .\make-image-tar.ps1 getarcaneapp/manager:latest artifacts\ravios-apps\arcane -Mirror docker.iranserver.com
#
# When a mirror is set, the image is pulled from <mirror>/<image>
# (official images without a slash get library/ prefix)
# and then tagged/saved under the original image name.

$ErrorActionPreference = "Stop"

# Manual argv parse so both Unix-style (--mirror) and PowerShell-style (-Mirror) work.
# Formal [param()] binding rejects unknown tokens like --mirror before the script body runs.
$Image = $null
$DestDir = $null
$Mirror = $null
$i = 0
while ($i -lt $args.Count) {
    $a = [string]$args[$i]
    switch -Regex ($a) {
        '^(--mirror|--miror|-Mirror|-miror)$' {
            if ($i + 1 -ge $args.Count) {
                Write-Error "option $a requires a host value (e.g. docker.iranserver.com)"
                exit 1
            }
            $Mirror = [string]$args[$i + 1]
            $i += 2
            continue
        }
        '^(--mirror=|--miror=|-Mirror=|-miror=)(.+)$' {
            $Mirror = $Matches[2]
            $i += 1
            continue
        }
        '^(-h|--help)$' {
            Write-Host @"
Usage:
  .\make-image-tar.ps1 <image:tag> <app-seed-dir> [--mirror <host>]

Examples:
  .\make-image-tar.ps1 portainer/portainer-ce:lts artifacts\ravios-apps\portainer
  .\make-image-tar.ps1 portainer/portainer-ce:lts artifacts\ravios-apps\portainer --mirror docker.iranserver.com
  .\make-image-tar.ps1 getarcaneapp/manager:latest artifacts\ravios-apps\arcane -Mirror docker.iranserver.com
"@
            exit 0
        }
        default {
            if ($a.StartsWith("-")) {
                Write-Error "unknown option: $a"
                exit 1
            }
            if (-not $Image) { $Image = $a }
            elseif (-not $DestDir) { $DestDir = $a }
            else {
                Write-Error "unexpected argument: $a"
                exit 1
            }
            $i += 1
        }
    }
}

if (-not $Image -or -not $DestDir) {
    Write-Error "Usage: .\make-image-tar.ps1 <image:tag> <app-seed-dir> [--mirror <host>]"
    exit 1
}

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    Write-Error "Docker was not found in PATH. Install Docker Desktop and try again."
    exit 1
}

function Get-MirrorRef {
    param([string]$Img, [string]$MirrorHost)
    $ref = $Img
    if ($ref.StartsWith("docker.io/")) {
        $ref = $ref.Substring("docker.io/".Length)
    }
    if ($ref -match "/") {
        return "$MirrorHost/$ref"
    }
    return "$MirrorHost/library/$ref"
}

$DestDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($DestDir)
if (-not (Test-Path -LiteralPath $DestDir)) {
    New-Item -ItemType Directory -Path $DestDir -Force | Out-Null
}
$ImageDir = Join-Path $DestDir "image"
if (-not (Test-Path -LiteralPath $ImageDir)) { New-Item -ItemType Directory -Path $ImageDir -Force | Out-Null }
$Out = Join-Path $ImageDir "image.tar"

$PullRef = $Image
if ($Mirror) {
    $Mirror = $Mirror.TrimEnd("/")
    $PullRef = Get-MirrorRef -Img $Image -MirrorHost $Mirror
    Write-Host "Using mirror: $Mirror"
    Write-Host "Pulling $PullRef ..."
} else {
    Write-Host "Pulling $Image ..."
}

docker pull $PullRef
if ($LASTEXITCODE -ne 0) {
    Write-Error "docker pull failed for $PullRef"
    exit $LASTEXITCODE
}

if ($PullRef -ne $Image) {
    Write-Host "Tagging $PullRef -> $Image ..."
    docker tag $PullRef $Image
    if ($LASTEXITCODE -ne 0) {
        Write-Error "docker tag failed ($PullRef -> $Image)"
        exit $LASTEXITCODE
    }
}

Write-Host "Saving $Image to $Out ..."
if (Test-Path -LiteralPath $Out) {
    Remove-Item -LiteralPath $Out -Force
}
docker save -o $Out $Image
if ($LASTEXITCODE -ne 0) {
    Write-Error "docker save failed for $Image"
    exit $LASTEXITCODE
}

$item = Get-Item -LiteralPath $Out
$sizeMB = [math]::Round($item.Length / 1MB, 2)
Write-Host "Done. $Out ($sizeMB MB)"
Write-Host "Copy this app directory into the Docker Data ravios-apps seed on the RaviOS device."
