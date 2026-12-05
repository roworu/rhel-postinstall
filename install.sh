#!/usr/bin/env bash
set -euo pipefail

# DEBUG=1 traces every command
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


# crb, epel, rpmfusion, terra, plus extra rhel repos from args
enable_repos() {
    local repo enable_args=()
    if ! sudo subscription-manager identity > /dev/null 2>&1; then
        echo "Error: system is not registered. Register it first: sudo rhc connect (or sudo subscription-manager register)" >&2
        return 1
    fi
    for repo in "codeready-builder-for-rhel-${RHEL_VERSION}-${ARCH}-rpms" "$@"; do
        enable_args+=(--enable "$repo")
    done
    sudo subscription-manager repos "${enable_args[@]}"
    sudo dnf -y install --nogpgcheck \
        "https://dl.fedoraproject.org/pub/epel/epel-release-latest-${RHEL_VERSION}.noarch.rpm" \
        "https://mirrors.rpmfusion.org/free/el/rpmfusion-free-release-${RHEL_VERSION}.noarch.rpm" \
        "https://mirrors.rpmfusion.org/nonfree/el/rpmfusion-nonfree-release-${RHEL_VERSION}.noarch.rpm"
    # --repofrompath clashes with an existing terra repo on reruns
    if ! rpm -q terra-release > /dev/null; then
        sudo dnf -y install --nogpgcheck \
            --repofrompath "terra,https://repos.fyralabs.com/terrael${RHEL_VERSION}" \
            terra-release terra-gpg-keys
    fi
}


ask_yes() {
    local answer
    while true; do
        read -rp "$1 (Yes/No, default Yes): " answer
        case "${answer,,}" in
            yes|y|"") return 0 ;;
            no|n)  return 1 ;;
            *)     echo "Answer Yes or No." ;;
        esac
    done
}


task_nvidia() {
    local cert url id keys=https://partner-repositories.redhat.com/keys/RPM-GPG-KEY-redhat-partner-nvidia-cuda
    detect_system
    enable_repos
    url="https://packages.redhat.com/partner-repositories/@partner-repos-nvidia-rm/cuda-monorepo-rhel-${RHEL_VERSION}/custom-1-${ARCH}/"

    # terra and rpmfusion-nonfree ship their own nvidia stacks under the same names
    # (kmod-nvidia-open, nvidia-driver, ...); dnf mixes them with the partner repo and fails,
    # and later upgrades would swap drivers. Keep nvidia packages from the partner repo only.
    local repo
    for repo in $(dnf -q repolist --all 2>/dev/null | awk '$1 ~ /^(terra|rpmfusion-nonfree)/ {print $1}'); do
        sudo dnf config-manager --save --setopt="${repo}.excludepkgs=*nvidia*"
    done

    # partner repo replaces the old extensions + cuda repos
    sudo subscription-manager repos --disable "rhel-${RHEL_VERSION}-for-${ARCH}-extensions-rpms"
    sudo rm -f "/etc/yum.repos.d/cuda-rhel${RHEL_VERSION}.repo"

    sudo dnf config-manager --add-repo "$url"

    # repo needs the subscription cert (rerun after renewal); id is what --add-repo derives from the url
    cert="$(sudo find /etc/pki/entitlement -name '*.pem' ! -name '*-key.pem' | head -1)"
    id="${url#https://}"; id="${id//@/}"; id="${id//\//_}"
    sudo dnf config-manager --save \
        --setopt="${id}.name=Red Hat Partner Repositories - NVIDIA CUDA for RHEL ${RHEL_VERSION}" \
        --setopt="${id}.sslclientcert=${cert}" \
        --setopt="${id}.sslclientkey=${cert%.pem}-key.pem" \
        --setopt="${id}.gpgcheck=1" \
        --setopt="${id}.gpgkey=${keys}-2 ${keys}-3pq"

    sudo dnf install kmod-nvidia-open nvidia-driver nvidia-driver-cuda

    # driver loads after reboot, so read the version from rpm
    echo "Nvidia driver $(rpm -q --qf '%{VERSION}' nvidia-driver) installed. Reboot to load the driver."
}


task_multimedia() {
    local gpu pkgs=(ffmpeg gstreamer1-plugins-good gstreamer1-plugins-bad-free
        gstreamer1-plugins-ugly gstreamer1-plugins-bad-freeworld
        gstreamer1-plugin-libav libde265 fdk-aac vo-aacenc librtmp libheif-freeworld)

    while true; do
        read -rp "GPU (intel/amd/nvidia): " gpu
        gpu="${gpu,,}"
        case "$gpu" in
            # intel-media-driver: broadwell+, libva-intel-driver: older
            intel)  pkgs+=(intel-media-driver libva-intel-driver); break ;;
            amd)    break ;;
            # needs the driver from the nvidia task
            nvidia) pkgs+=(libva-nvidia-driver); break ;;
            *)      echo "Answer intel, amd or nvidia." ;;
        esac
    done

    detect_system
    enable_repos

    # install, not swap: ffmpeg-free may be absent. @multimedia lacks gstreamer1-libav on el10
    sudo dnf -y install --allowerasing --setopt=install_weak_deps=False --exclude=PackageKit-gstreamer-plugin \
        "${pkgs[@]}"

    # rhel mesa has no va-api; no mesa-freeworld for el
    if [[ "$gpu" == amd ]]; then
        echo "AMD GPU: no native VA-API driver on RHEL; use Flatpak apps (Flathub runtime mesa) for hardware decoding."
    fi

    echo "Multimedia codecs installed."
}


task_steam() {
    local proton_tag proton proton_url tmp
    local tools=~/.var/app/com.valvesoftware.Steam/data/Steam/compatibilitytools.d
    detect_system
    enable_repos

    sudo dnf -y install flatpak steam-devices
    sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
    sudo flatpak install -y flathub com.valvesoftware.Steam

    proton_tag="$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/CachyOS/proton-cachyos/releases/latest)"
    proton_tag="${proton_tag##*/}"
    proton="proton-${proton_tag}-${ARCH}"
    proton_url="https://github.com/CachyOS/proton-cachyos/releases/download/${proton_tag}/${proton}"
    tmp="$(mktemp -d)"
    curl -fsSL "${proton_url}.tar.xz" -o "${tmp}/${proton}.tar.xz"
    curl -fsSL "${proton_url}.sha512sum" -o "${tmp}/${proton}.sha512sum"
    (cd "$tmp" && sha512sum --check "${proton}.sha512sum")
    mkdir -p "$tools"
    tar -xJf "${tmp}/${proton}.tar.xz" -C "$tools"
    rm -rf "$tmp"

    echo "Steam and ${proton} installed. Select it in Steam: Settings > Compatibility."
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
        plasma-discover-flatpak \
        flatpak-kcm \
        plasma-nm \
        bluedevil \
        plasma-systemmonitor \
        konsole \
        dolphin \
        gwenview \
        kwrite \
        spectacle \
        ark \
        filelight \
        ffmpegthumbs \
        kde-gtk-config \
        kinfocenter \
        kscreen \
        breeze-gtk

    sudo systemctl enable plasmalogin.service
    sudo systemctl set-default graphical.target

    sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo

    kwriteconfig6 --file discoverrc --group FlatpakSources --key Sources "flathub"
    kwriteconfig6 --file discoverrc --group ResourcesModel --key currentApplicationBackend "flatpak-backend"

    sudo systemctl disable NetworkManager-wait-online.service

    echo "Plasma installation complete."
}


task_remove_gnome() {
    sudo systemctl disable gdm || true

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

    # keep gnome/gtk state out of plasma
    if ask_yes "Reset user caches/state (also wipes plasma state if already configured)?"; then
        rm -rf ~/.config/gtk-* ~/.config/dconf ~/.cache/* \
            ~/.local/share/gnome-shell ~/.local/share/nautilus ~/.local/state/*
    fi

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

    sudo dnf config-manager --save \
        --setopt=max_parallel_downloads="$parallel" \
        --setopt=defaultyes="$defaultyes"

    echo "Updated /etc/dnf/dnf.conf:"
    grep -E '^(max_parallel_downloads|defaultyes)=' /etc/dnf/dnf.conf
}


task_zram() {
    local size default

    # default: half of ram in GiB, rounded up
    default=$(( ($(awk '/^MemTotal:/ {print $2}' /proc/meminfo) + 2097151) / 2097152 ))

    while true; do
        read -rp "zram swap size in GiB (default ${default}): " size
        size="${size:-$default}"
        [[ "$size" =~ ^[1-9][0-9]*$ ]] && break
        echo "Value must be a positive whole number."
    done

    sudo dnf -y install zram-generator
    printf '[zram0]\nzram-size = %s\ncompression-algorithm = zstd\n' "$(( size * 1024 ))" | sudo tee /etc/systemd/zram-generator.conf > /dev/null

    local swap_lv vg_lv
    swap_lv="$(sudo lvs --noheadings -o lv_path -S 'lv_name=swap' 2>/dev/null | head -n1 | xargs)"
    if [[ -n "$swap_lv" ]] && ask_yes "Remove disk swap ${swap_lv} and give its space to $(findmnt -no TARGET /home || echo /)?"; then
        vg_lv="${swap_lv#/dev/}"
        sudo swapoff "$swap_lv"
        sudo sed -i -E '/^[^#]\S*\s+\S+\s+swap\s/s/^/#/' /etc/fstab
        # without this, boot waits for the removed lv
        sudo grubby --update-kernel=ALL --remove-args="rd.lvm.lv=${vg_lv} resume"
        sudo lvremove -y "$swap_lv"
        sudo lvextend -r -l +100%FREE "$(findmnt -no SOURCE /home || findmnt -no SOURCE /)"
    fi

    echo "zram swap set to ${size} GiB. Reboot to apply."
}


# tasks write to the user's home and use sudo themselves
if (( EUID == 0 )); then
    echo "Error: run as a normal user, not root (tasks use sudo when needed)." >&2
    exit 1
fi

task="${1:-}"
if ! declare -F "task_${task}" > /dev/null; then
    tasks="$(compgen -A function task_ | sed 's/^task_//' | xargs)"
    echo "usage: install.sh <task>  (${tasks// / | })" >&2
    exit 1
fi
"task_${task}"
