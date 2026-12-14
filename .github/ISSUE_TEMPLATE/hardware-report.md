---
name: Hardware report
about: Tell us whether the Bluetooth keyboard worked at the unlock prompt on your machine
title: "[hardware] <keyboard> on <controller>: works / does not work"
labels: hardware-report
---

**Result**
- [ ] Works: I typed my disk password with the Bluetooth keyboard
- [ ] Does not work

**Keyboard**
Model, and Bluetooth LE or classic if you know (e.g. Logitech MX Keys Mini, LE):

**Bluetooth controller**
Paste the `Driver:` and `Firmware loaded this boot:` lines that `install.sh` printed:

```
```

**System**
- Omarchy version (`cat /etc/os-release | grep VERSION_ID`):
- Boot loader (`omarchy-boot-backend`):
- Kernel (`uname -r`):

**Logs from the boot** (only if it did not work)

`/run/bt-keyboard/bluetoothd.log`:

```
```

`/run/bt-keyboard/dbus.log`:

```
```

Anything else (needed to wake the keyboard first, took long to connect, etc.):
