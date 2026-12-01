# rhel10-postinstall

a set of postinstall scripts i use for my rhel installations.

**please, review each script before using!**

meant for minimal installs. on `workstation`, run `remove_gnome` first, then `plasma`.

run each task as a normal user (tasks use `sudo` themselves):

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/roworu/rhel10-postinstall/main/install.sh) <task>
```

`nvidia`, `plasma`, `multimedia` and `steam` need a registered system and enable `codeready-builder`, `epel`, `rpmfusion` and [`terra`](https://docs.terrapkg.com/usage/installing/#rhel).

### nvidia

installs `nvidia-driver` and red hat signed `kmod-nvidia-open` from the [partner repo](https://partner-repositories.redhat.com/nvidia/) (secure boot, no mok).
rerun after your subscription certificate is renewed.

### plasma

installs a minimal kde set (with `breeze-gtk` and `filelight` for disk usage), enables `plasmalogin` and `graphical.target`, and makes flathub the default discover backend.

### remove_gnome

disables `gdm`, removes gnome apps, optionally resets user caches/state.

### multimedia

asks for your gpu, then installs `ffmpeg`, gstreamer plugins, heif, extra codecs and the va-api driver.
amd has no va-api on rhel; use flatpak apps for hardware decoding.

### steam

installs flatpak steam, `steam-devices` and the latest [proton-cachyos](https://github.com/CachyOS/proton-cachyos).

### zram

asks for swap size (default: half of ram) and configures `zram-generator` with `zstd` compression. optionally removes the installer's lvm swap volume and grows `/home` (or `/`) into the freed space. reboot to apply.

### dnf

sets `max_parallel_downloads` and `defaultyes` in `/etc/dnf/dnf.conf`.

