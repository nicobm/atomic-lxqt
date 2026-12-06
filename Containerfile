# Base image: Fedora 45 bootc.
FROM quay.io/fedora/fedora-bootc:45

# Fedora LXQt environment. Same environment group as the LXQt Spin.
RUN --mount=type=cache,dst=/var/cache \
    --mount=type=cache,dst=/var/log \
    --mount=type=tmpfs,dst=/tmp \
    dnf5 install -y --allowerasing \
        @^lxqt-desktop-environment \
        fedora-release-identity-lxqt \
        glibc-all-langpacks \
        kernel-modules-extra \
        f45-backgrounds-base \
        lxqt-labwc-session

# Flatpak is mandatory. No remote is preconfigured.
RUN --mount=type=cache,dst=/var/cache \
    --mount=type=cache,dst=/var/log \
    --mount=type=tmpfs,dst=/tmp \
    dnf5 install -y \
        flatpak \
        xdg-desktop-portal \
        xdg-desktop-portal-lxqt \
        xdg-desktop-portal-gtk \
        qtxdg-tools \
        wl-clipboard

# The flatpak package enables a service that adds the Fedora OCI remote on
# first boot. Mask it and start with a clean installation: no remotes at all.
RUN systemctl disable flatpak-add-fedora-repos.service 2>/dev/null || true; \
    systemctl mask flatpak-add-fedora-repos.service && \
    rm -rf /var/lib/flatpak && \
    rm -f /etc/flatpak/remotes.d/*.flatpakrepo

# Keep the user space 100% FLOSS: no OpenH264, RPM Fusion or COPR repos.
RUN --mount=type=cache,dst=/var/cache \
    --mount=type=cache,dst=/var/log \
    --mount=type=tmpfs,dst=/tmp \
    dnf5 remove -y --skip-unavailable \
        gstreamer1-plugin-openh264 \
        mozilla-openh264 \
        openh264 \
        libdvdcss \
        unrar && \
    rm -f /etc/yum.repos.d/fedora-cisco-openh264.repo \
          /etc/yum.repos.d/rpmfusion-*.repo \
          /etc/yum.repos.d/_copr*

# Keep those repositories disabled even if fedora-repos restores them.
RUN install -d /etc/dnf/repos.override.d && \
    printf '%s\n' \
        '[fedora-cisco-openh264]' \
        'enabled=0' \
        '' \
        '[rpmfusion-free]' \
        'enabled=0' \
        '' \
        '[rpmfusion-free-updates]' \
        'enabled=0' \
        '' \
        '[rpmfusion-nonfree]' \
        'enabled=0' \
        '' \
        '[rpmfusion-nonfree-updates]' \
        'enabled=0' \
        > /etc/dnf/repos.override.d/99-floss.conf

# Applications are installed as Flatpaks. Remove the apps and browsers that
# come with the Fedora LXQt group, plus the X11 session/server/Openbox so only
# Wayland + labwc remains.
RUN --mount=type=cache,dst=/var/cache \
    --mount=type=cache,dst=/var/log \
    --mount=type=tmpfs,dst=/tmp \
    dnf5 remove -y --skip-unavailable \
        'brave-browser*' \
        'chromium*' \
        dnfdragora-updater \
        'epiphany*' \
        'falkon*' \
        featherpad \
        firewall-config \
        'firefox*' \
        'google-chrome*' \
        initial-setup-gui \
        'konqueror*' \
        lximage-qt \
        lxqt-archiver \
        lxqt-x11-session \
        'microsoft-edge*' \
        'midori*' \
        'netsurf*' \
        obconf-qt \
        'openbox*' \
        'opera*' \
        qps \
        'qutebrowser*' \
        screengrab \
        sddm-conf \
        'vivaldi*' \
        'xorg-x11-drv-*' \
        xorg-x11-server-Xorg

# bootc install defaults: btrfs + GRUB2.
# Fedora 45 bootc uses the ostree backend; systemd-boot requires composefs/UKI.
RUN install -d /usr/lib/bootc/install && \
    printf '%s\n' \
        '[install]' \
        'bootloader = "grub"' \
        '' \
        '[install.filesystem.root]' \
        'type = "btrfs"' \
        > /usr/lib/bootc/install/20-atomic-lxqt.toml

# LXQt Wayland session: labwc as the window manager.
RUN install -d /etc/xdg/lxqt && \
    printf '%s\n' \
        '[General]' \
        'compositor=labwc' \
        'lock_command_wayland=swaylock' \
        > /etc/xdg/lxqt/session.conf

# Keep root out of the graphical login.
RUN install -d /etc/sddm.conf.d && \
    printf '%s\n' \
        '[Users]' \
        'MinimumUid=1000' \
        'HideUsers=root' \
        > /etc/sddm.conf.d/10-atomic-lxqt.conf

# If sshd is present, allow key-only access and never root login.
RUN if [ -f /etc/ssh/sshd_config ]; then \
        printf '\n%s\n' \
            'PermitRootLogin no' \
            'PasswordAuthentication no' \
            'KbdInteractiveAuthentication no' \
            >> /etc/ssh/sshd_config; \
    fi

# Require the sudo password every time and log sudo usage.
RUN install -d /etc/sudoers.d && \
    printf '%s\n' \
        'Defaults timestamp_timeout=0' \
        'Defaults use_pty' \
        'Defaults logfile=/var/log/sudo.log' \
        > /etc/sudoers.d/10-atomic-lxqt && \
    chmod 0440 /etc/sudoers.d/10-atomic-lxqt

# The LXQt Wayland session does not activate graphical-session.target by
# itself, which keeps xdg-desktop-portal from starting. This unit activates
# the target and pulls the portal in.
RUN install -d /usr/lib/systemd/user /usr/lib/systemd/user-preset && \
    printf '%s\n' \
        '[Unit]' \
        'Description=Activate graphical-session.target for the LXQt session' \
        'Wants=graphical-session.target xdg-desktop-portal.service' \
        'After=graphical-session.target' \
        '' \
        '[Service]' \
        'Type=oneshot' \
        'ExecStart=/bin/true' \
        'RemainAfterExit=yes' \
        '' \
        '[Install]' \
        'WantedBy=default.target' \
        > /usr/lib/systemd/user/lxqt-graphical-session.service && \
    printf '%s\n' \
        'enable lxqt-graphical-session.service' \
        > /usr/lib/systemd/user-preset/90-lxqt.preset && \
    systemctl --global enable lxqt-graphical-session.service

# Pre-register Desktop Plus OAuth schemes so the host resolves them even
# before the app writes its own mimeapps.list.
RUN install -d /etc/xdg && \
    printf '%s\n' \
        '[Default Applications]' \
        'x-scheme-handler/x-github-client=desktop-plus.desktop' \
        'x-scheme-handler/x-github-desktop-auth=desktop-plus.desktop' \
        > /etc/xdg/mimeapps.list

# Workaround for Ladybird's Flatpak sandbox not resolving host URL schemes:
# copy the callback to the clipboard and run this helper.
RUN printf '%s\n' \
        '#!/bin/sh' \
        'url=$(wl-paste | grep -o "x-github-desktop-auth://[^[:space:]]*" | head -1)' \
        '[ -n "$url" ] || { echo "No hay callback de Desktop Plus en el portapapeles" >&2; exit 1; }' \
        'exec xdg-open "$url"' \
        > /usr/bin/open-oauth-callback && \
    chmod 0755 /usr/bin/open-oauth-callback

# Graphical login.
RUN systemctl set-default graphical.target && \
    systemctl enable sddm.service

# Validate the final bootc image.
RUN bootc container lint
