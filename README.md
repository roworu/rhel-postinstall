# rhel10-postinstall

a set of postinstall scripts i use for my rhel installations.

**please, review each script before using!**

you should use these for minimal installation.
if you already have `workstation` edition installed - you could try to remove gnome related stuff using the `remove_gnome` task, and then proceed with plasma installation.

every task is run the same way, as a normal user (not root, tasks call `sudo` themselves):

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/roworu/rhel10-postinstall/main/install.sh) <task>
```

tasks that enable repositories (`nvidia`, `plasma`, `multimedia`, `steam`) need a registered system and enable `codeready-builder-for-rhel`, `epel` and `rpmfusion` (free + nonfree).

### nvidia

1) adds red hat [partner](https://partner-repositories.redhat.com/nvidia/) nvidia cuda repository
2) installs red hat signed precompiled `kmod-nvidia-open` with `nvidia-driver` (works with secure boot, no mok enrollment)

the repo uses your subscription certificate; rerun the task after the certificate is renewed.

### plasma

1) installs minimal kde set of apps (network, bluetooth, discover with flatpak, system monitor, screenshots, archives, video thumbnails)
2) enables `plasmalogin` service for graphical login
3) sets `graphical.target` for systemd
4) adds flathub and makes it the default discover backend

### remove_gnome

1) disables `gdm` and removes gnome apps
2) optionally resets user caches/state so gnome/gtk settings do not leak into plasma

### multimedia

asks for your gpu (intel/amd/nvidia), then installs `ffmpeg`, gstreamer plugins and the matching va-api driver.
amd has no native va-api driver on rhel; use flatpak apps for hardware decoding.

### steam

installs flatpak steam with `steam-devices` and the latest [proton-cachyos](https://github.com/CachyOS/proton-cachyos).

### zram

asks for swap size (default: half of ram), installs `zram-generator` and writes `/etc/systemd/zram-generator.conf`. reboot to apply.

### dnf

asks for `max_parallel_downloads` and `defaultyes` and saves them to `/etc/dnf/dnf.conf`.

### hostname

asks for a new hostname and sets it with `hostnamectl`.
