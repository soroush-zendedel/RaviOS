# RaviOS Chromium - minimal Wayland client with best-effort GPU/VAAPI
# Apt mirrors: Arvan Cloud (including security)
#
# Security:
#   - Non-root user "browser" (UID/GID 1000) is created and used at runtime.
#   - entrypoint starts as root only long enough to fix volume ownership,
#     then drops privileges with setpriv before exec'ing Chromium.
#   - chrome-sandbox is NOT setuid (mode 755). Chromium then uses its
#     user-namespace sandbox automatically — no --no-sandbox and no
#     --disable-setuid-sandbox, so there is no yellow unsupported-flag bar.
#   - Manifest may set security_opt seccomp=unconfined so nested user
#     namespaces are not blocked by the default Docker seccomp profile.
#   - Global no-new-privileges baseline stays enabled (no setuid needed).
#
# Persistent profile/cache (mounted at runtime from app.json volumes):
#   /data  -> user-data-dir (history, cookies, local storage, ...)
#   /cache -> disk-cache-dir (separately clearable)

ARG BASE_IMAGE=debian:bookworm-slim
FROM ${BASE_IMAGE}

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8

RUN rm -f /etc/apt/sources.list.d/* \
    && printf '%s\n' \
        'deb http://mirror.iranserver.com/debian bookworm main contrib non-free non-free-firmware' \
        'deb http://mirror.iranserver.com/debian bookworm-updates main contrib non-free non-free-firmware' \
        'deb http://mirror.iranserver.com/debian-security bookworm-security main contrib non-free non-free-firmware' \
        > /etc/apt/sources.list

RUN apt-get update && apt-get install -y --no-install-recommends \
        chromium \
        fonts-liberation \
        fonts-noto-core \
        ca-certificates \
        libgl1 \
        libegl1 \
        libgles2 \
        libgbm1 \
        libdrm2 \
        libgl1-mesa-dri \
        mesa-va-drivers \
        mesa-vdpau-drivers \
        mesa-vulkan-drivers \
        libva2 \
        libva-drm2 \
        libva-x11-2 \
        vainfo \
        intel-media-va-driver \
        i965-va-driver \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/* \
    && rm -rf /usr/share/doc /usr/share/man /usr/share/info \
    && if [ -f /usr/lib/chromium/chrome-sandbox ]; then \
         chmod 755 /usr/lib/chromium/chrome-sandbox; \
       fi \
    && groupadd --gid 1000 browser \
    && useradd --uid 1000 --gid 1000 --create-home --home-dir /home/browser \
         --shell /usr/sbin/nologin --comment "RaviOS Chromium" browser \
    && mkdir -p /data /cache /usr/share/ravios /tmp/runtime-browser \
    /etc/chromium/policies/managed \
    && chown -R browser:browser /home/browser /data /cache /tmp/runtime-browser \
    && chmod 755 /data /cache

COPY files/webui-wait.html /usr/share/ravios/webui-wait.html
COPY files/entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 755 /usr/local/bin/entrypoint.sh

# Do not switch USER here: entrypoint must start as root to chown volumes,
# then drops to UID 1000 before exec.
WORKDIR /home/browser

ENV HOME=/home/browser \
    XDG_RUNTIME_DIR=/tmp/runtime-browser \
    WAYLAND_DISPLAY=wayland-1 \
    XDG_SESSION_TYPE=wayland \
    LIBGL_ALWAYS_SOFTWARE=0 \
    LIBVA_DRIVERS_PATH=/usr/lib/x86_64-linux-gnu/dri

# No --no-sandbox / --test-type / --disable-setuid-sandbox. Namespace sandbox via non-setuid helper.
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD [ \
    "chromium", \
    "--user-data-dir=/data", \
    "--disk-cache-dir=/cache", \
    "--download-default-directory=/data/Downloads", \
    "--ozone-platform=wayland", \
    "--enable-features=VaapiVideoDecoder,VaapiVideoEncoder,VaapiIgnoreDriverChecks,CanvasOopRasterization,UseOzonePlatform,AcceleratedVideoEncoder,AcceleratedVideoDecodeLinuxGL,AcceleratedVideoDecodeLinuxZeroCopyGL", \
    "--ignore-gpu-blocklist", \
    "--enable-gpu-rasterization", \
    "--enable-zero-copy", \
    "--use-gl=angle", \
    "--use-angle=gl", \
    "--disable-gpu-driver-bug-workarounds", \
    "--disable-features=TranslateUI,MediaRouter,UseChromeOSDirectVideoDecoder", \
    "--check-for-update-interval=31536000", \
    "--disable-component-update", \
    "--no-first-run", \
    "--no-default-browser-check", \
    "--disable-sync", \
    "--disable-background-networking" \
]
