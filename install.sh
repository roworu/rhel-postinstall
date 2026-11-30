#!/usr/bin/env bash
set -euo pipefail

# DEBUG=1 bash install.sh <task> traces every command with function and line
if [[ -n "${DEBUG:-}" ]]; then
    PS4='+ ${FUNCNAME[0]:-main}:${LINENO}: '
    set -x
fi


detect_system() {
    # shellcheck disable=SC1091
    . /etc/os-release
    if [[ "${ID:-}" != "rhel" ]]; then
        echo "Error: RHEL is required (detected: ${ID:-unknown})." >&2
        return 1
    fi
    RHEL_VERSION="${VERSION_ID%%.*}"
    ARCH="$(uname -m)"
}


# enables crb, epel and rpmfusion (free + nonfree, for codecs)
enable_repos() {
    if ! sudo subscription-manager identity > /dev/null 2>&1; then
        echo "Error: system is not registered. Register it first: sudo rhc connect (or sudo subscription-manager register)" >&2
        return 1
    fi
    sudo subscription-manager repos \
        --enable "codeready-builder-for-rhel-${RHEL_VERSION}-${ARCH}-rpms"
    sudo dnf -y install \
        "https://dl.fedoraproject.org/pub/epel/epel-release-latest-${RHEL_VERSION}.noarch.rpm"
    sudo dnf -y install --nogpgcheck \
        "https://mirrors.rpmfusion.org/free/el/rpmfusion-free-release-${RHEL_VERSION}.noarch.rpm" \
        "https://mirrors.rpmfusion.org/nonfree/el/rpmfusion-nonfree-release-${RHEL_VERSION}.noarch.rpm"
}


ask_yes() {
    local answer
    while true; do
        read -rp "$1 (Yes/No, default Yes): " answer
        answer="${answer:-yes}"
        case "${answer,,}" in
            yes|y) return 0 ;;
            no|n)  return 1 ;;
            *)     echo "Answer Yes or No." ;;
        esac
    done
}


task_nvidia() {
    detect_system
    enable_repos

    # extensions repo ships red hat signed precompiled modules, so secure boot works without mok
    sudo subscription-manager repos --enable "rhel-${RHEL_VERSION}-for-${ARCH}-extensions-rpms"
    sudo dnf config-manager --add-repo \
        "https://developer.download.nvidia.com/compute/cuda/repos/rhel${RHEL_VERSION}/${ARCH}/cuda-rhel${RHEL_VERSION}.repo"

    sudo dnf install kmod-nvidia-open nvidia-driver nvidia-driver-cuda

    # driver is not loaded until reboot, so read the version from the package
    echo "Nvidia driver $(rpm -q --qf '%{VERSION}' nvidia-driver) installed. Reboot to load the driver."
}


task_plasma() {
    detect_system
    enable_repos

    sudo mkdir -p /etc/systemd/system-generators
    sudo touch /etc/systemd/system-generators/systemd-rc-local-generator

    sudo dnf -y install \
        plasma-desktop \
        plasma-login-manager \
        plasma-discover \
        konsole \
        dolphin \
        gwenview \
        kwrite \
        kde-gtk-config \
        kinfocenter \
        kscreen

    sudo systemctl enable plasmalogin.service
    sudo systemctl set-default graphical.target

    sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo

    local wallpaper=/usr/share/wallpapers/RHEL10_Isometric/
    if [[ -e "$wallpaper" ]]; then
        # appletsrc does not exist before first login, so use a plasma update script instead.
        # plasma runs it once per user on next login, and skips scripts in ~/.local, so it must live in a system dir
        local updates=/usr/local/share/plasma/shells/org.kde.plasma.desktop/contents/updates
        sudo mkdir -p "$updates"
        sudo tee "$updates/rhel-wallpaper.js" > /dev/null <<EOF
desktops().forEach(d => {
    d.wallpaperPlugin = "org.kde.image";
    d.currentConfigGroup = ["Wallpaper", "org.kde.image", "General"];
    d.writeConfig("Image", "file://$wallpaper");
});
EOF
        kwriteconfig6 --file kscreenlockerrc --group Greeter --group Wallpaper --group org.kde.image --group General --key Image "file://$wallpaper"
        echo "Wallpaper: $wallpaper"
        echo "  desktop script: $updates/rhel-wallpaper.js (runs once on next login)"
        # plasma logs update script errors as warnings, but print() only at debug level
        echo "  check after login: grep -A1 Updates ~/.config/plasmashellrc (lists the script once it ran)"
        echo "  script errors: journalctl --user -b | grep -i plasmashell"
    else
        echo "Warning: $wallpaper not found, wallpaper not set." >&2
    fi

    kwriteconfig6 --file kdeglobals --group KDE --key AutomaticLookAndFeel true
    kwriteconfig6 --file kdeglobals --group KDE --key LookAndFeelPackage "org.kde.breeze.desktop"

    kwriteconfig6 --file discoverrc --group FlatpakSources --key Sources "flathub"
    kwriteconfig6 --file discoverrc --group ResourcesModel --key currentApplicationBackend "flatpak-backend"

    echo "Plasma installation complete."
}


task_remove_gnome() {
    sudo systemctl disable gdm

    sudo dnf remove \
        gnome-shell \
        gnome-bluetooth \
        gnome-bluetooth-libs \
        gnome-calculator \
        gnome-text-editor \
        snapshot \
        gnome-color-manager \
        gnome-disk-utility \
        gnome-system-monitor \
        loupe \
        papers-previewer \
        ptyxis \
        baobab \
        gnome-font-viewer \
        gnome-online-accounts \
        gnome-user-docs \
        gnome-remote-desktop \
        yelp-tools \
        yelp-xsl

    sudo dnf autoremove

    # reset app settings/themes so old gnome+gtk state does not leak into plasma
    rm -rf ~/.config/gtk-*
    rm -rf ~/.config/dconf
    rm -rf ~/.cache/*
    rm -rf ~/.local/share/gnome-shell
    rm -rf ~/.local/share/nautilus
    rm -rf ~/.local/state/*

    echo "Gnome removal complete."
}


task_dnf() {
    local parallel defaultyes=yes

    while true; do
        read -rp "Parallel downloads (1-20, default 5): " parallel
        parallel="${parallel:-5}"
        [[ "$parallel" =~ ^([1-9]|1[0-9]|20)$ ]] && break
        echo "Value must be between 1 and 20."
    done

    ask_yes "Set defaultyes?" || defaultyes=no

    # keep the first backup so reruns do not overwrite the original
    if [[ -f /etc/dnf/dnf.conf && ! -f /etc/dnf/dnf.conf.bak ]]; then
        sudo cp /etc/dnf/dnf.conf /etc/dnf/dnf.conf.bak
        echo "Backed up /etc/dnf/dnf.conf to /etc/dnf/dnf.conf.bak"
    fi

    sudo sed -i \
        -e '/^[[:space:]]*max_parallel_downloads[[:space:]]*=/d' \
        -e '/^[[:space:]]*defaultyes[[:space:]]*=/d' \
        /etc/dnf/dnf.conf

    sudo sed -i \
        '/^\[main\]/a max_parallel_downloads='"$parallel"'\ndefaultyes='"$defaultyes" \
        /etc/dnf/dnf.conf

    echo "Updated /etc/dnf/dnf.conf:"
    grep -E '^(max_parallel_downloads|defaultyes)=' /etc/dnf/dnf.conf
}


task_hostname() {
    local name
    local re='^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(\.[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*$'

    while true; do
        read -rp "New hostname: " name
        [[ "$name" =~ $re ]] && (( ${#name} <= 64 )) && break
        echo "Invalid hostname: use only letters, digits, '-' and '.' (e.g. my-server-01)."
    done

    name="${name,,}"
    sudo hostnamectl set-hostname "$name"

    echo "Hostname set to: $name"
}


tasks="$(compgen -A function task_ | sed 's/^task_//' | xargs)"
task="${1:-}"
if ! declare -F "task_${task}" > /dev/null; then
    echo "usage: install.sh <task>  (${tasks// / | })" >&2
    exit 1
fi
"task_${task}"
