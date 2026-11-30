# rhel-postinstall

a set of postinstall scripts i use for my rhel installations.

**please, review each script before using!**

you should use these for minimal installation.
if you already have `workstation` edition installed - you could try to remove gnome related stuff using `bash install.sh remove_gnome`, and then proceed with plasma installation.

### nvidia

1) enables `codeready-builder-for-rhel`, `epel`, `rpmfusion`, rhel `extensions` and `nvidia` repositories
2) installs red hat signed precompiled `kmod-nvidia-open` with `nvidia-driver` (works with secure boot, no mok enrollment)

```bash
curl -o install.sh https://raw.githubusercontent.com/roworu/rhel-postinstall/main/scripts/install.sh \
    && bash install.sh nvidia
```

### kde plasma

1) enables `codeready-builder-for-rhel` and `epel` repositories
2) installs minimal kde set of apps
3) enables `plasmalogin` service for graphical login
4) sets `graphical.target` for systemd

```bash
curl -o install.sh https://raw.githubusercontent.com/roworu/rhel-postinstall/main/scripts/install.sh \
    && bash install.sh plasma
```


other tasks (`dnf`, `hostname`, `remove_gnome`) are functions in `scripts/install.sh`.