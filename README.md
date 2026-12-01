# rhel-postinstall

a set of postinstall scripts i use for my rhel installations.

**please, review each script before using!**

you should use these for minimal installation.
if you already have `workstation` edition installed - you could try to remove gnome related stuff using the `remove_gnome` task, and then proceed with plasma installation.

### nvidia

1) enables `codeready-builder-for-rhel`, `epel`, `rpmfusion` and red hat [partner](https://partner-repositories.redhat.com/nvidia/) nvidia cuda repositories
2) installs red hat signed precompiled `kmod-nvidia-open` with `nvidia-driver` (works with secure boot, no mok enrollment)

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/roworu/rhel-postinstall/main/install.sh) nvidia
```

### kde plasma

1) enables `codeready-builder-for-rhel` and `epel` repositories
2) installs minimal kde set of apps
3) enables `plasmalogin` service for graphical login
4) sets `graphical.target` for systemd

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/roworu/rhel-postinstall/main/install.sh) plasma
```


other tasks (`dnf`, `steam`, `hostname`, `multimedia`, `remove_gnome`) are functions in `install.sh`, run them the same way:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/roworu/rhel-postinstall/main/install.sh) <task>
```
