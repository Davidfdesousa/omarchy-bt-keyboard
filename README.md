# omarchy-bt-keyboard

Type your disk password on a **Bluetooth keyboard** at Omarchy's boot unlock prompt.

Omarchy encrypts the whole disk, and the password prompt runs before the system that knows about Bluetooth has started, so today it only takes wired or 2.4 GHz keyboards. This adds a small mkinitcpio hook that brings up just enough Bluetooth for one keyboard you have already paired.

> **Status:** working on the author's machine (see [Tested hardware](#tested-hardware)). Reports from other keyboards and controllers are very welcome: they decide whether this can be proposed to Omarchy itself.

[Leia em português](README.pt-BR.md)

## How it works

- The `bt-keyboard` hook runs right before Omarchy's `encrypt` hook, in the same busybox initramfs.
- At boot it starts a private D-Bus bus and `bluetoothd`, and loads `btusb`, `uhid`, `cmac` and `ecdh_generic` (Bluetooth LE keyboards need the last three). Your keyboard reconnects while the prompt waits.
- Before the switch to the real system it stops both daemons, and the normal `bluetooth.service` takes the keyboard over.
- Only **that one keyboard's** pairing goes into the boot image. It does not copy `/etc/shadow`, your other devices or your real `machine-id`. `/etc/passwd` gets a single passwordless root line, which `dbus-daemon` needs to start.
- It never breaks a build. If something is missing (the keyboard was unpaired, bluez is gone), the hook prints a warning and skips itself, so a kernel update always produces a bootable image.
- It works with Omarchy's own boot splash and both boot loaders: images are rebuilt with `omarchy-boot-rebuild`, or `limine-mkinitcpio` on older Omarchy.

## Security trade-off: read this first

Your keyboard's Bluetooth pairing keys end up inside the boot image, on the **unencrypted** boot partition.

Someone with physical access to the disk could copy those keys and later decrypt the keyboard's radio traffic, including the disk password as you type it. It is a targeted, effortful attack, but it is a real step down, and Omarchy relies on disk encryption for everything.

If that matters to you, use a 2.4 GHz receiver instead. Many Logitech keyboards (the MX Keys Mini included) work with a Logi Bolt receiver, which can be paired on Linux with Solaar and needs no changes at all.

## Requirements

- Omarchy on x86 with full-disk encryption: the default busybox initramfs with the `encrypt` hook. Apple Silicon (systemd initramfs) is not supported.
- The keyboard paired and connected in Omarchy (menu → Setup → Bluetooth). The installer marks it as trusted if needed.
- A Bluetooth controller driven by `btusb`, which covers most laptops and desktops. Others are untested.

## Install

```bash
git clone https://github.com/Davidfdesousa/omarchy-bt-keyboard.git
cd omarchy-bt-keyboard
bash install.sh
```

Run it as your user; it asks for `sudo` when it needs it. In order, it:

1. Checks the boot setup, finds the paired keyboard and its adapter, and reads from the kernel log which firmware your controller loaded.
2. Shows the plan and the security note, and asks for confirmation.
3. Builds a **test image** in `/tmp` and checks that everything needed is inside.
4. Only then rebuilds the real boot images.

If anything fails before the last step, it removes what it installed and your boot images are left untouched.

Options: `bash install.sh AA:BB:CC:DD:EE:FF` picks a specific keyboard, `--debug` makes `bluetoothd` log in detail at boot.

## At boot

- Keep a wired keyboard nearby for the first reboot.
- At the password prompt, press any key on the Bluetooth keyboard to wake it, wait 2–3 seconds, then type your password.
- The keyboard must be on the Easy-Switch channel (or equivalent) paired with this computer.

## Maintenance

- **Paired the keyboard again:** rebuild the boot images (`sudo omarchy-boot-rebuild`). The hook copies the current keys on every build.
- **Switched to another keyboard:** run `bash install.sh` again.
- **Hibernation:** the hook also runs when resuming from hibernation. If Bluetooth acts up after resuming, `sudo systemctl restart bluetooth` fixes it.

## Troubleshooting

After booting, the logs of the unlock prompt are in `/run/bt-keyboard/` (`bluetoothd.log` and `dbus.log`). For detailed logs, run `bash install.sh --debug` and reboot.

- `Unable to get on D-Bus`: the D-Bus bus did not start; check `dbus.log`.
- Firmware load errors in `journalctl -k -b`: a firmware file is missing from `BT_KEYBOARD_FIRMWARE` in `/etc/mkinitcpio.conf.d/zz-bt-keyboard.conf`.
- `input-hog profile accept failed`: `uhid` did not load.

When asking for help, open an issue with your keyboard, controller, Omarchy version and those two logs.

## Uninstall

```bash
bash uninstall.sh
```

It removes the three files below and rebuilds the boot images.

## Installed files

- `/etc/initcpio/install/bt-keyboard`: what goes into the boot image.
- `/etc/initcpio/hooks/bt-keyboard`: what runs at boot.
- `/etc/mkinitcpio.conf.d/zz-bt-keyboard.conf`: keyboard, adapter, modules, firmware and the line that puts the hook before `encrypt`. It sorts after `00-omarchy-hooks.conf`, so it survives Omarchy updates.

## Tested hardware

- Logitech MX Keys Mini (Bluetooth LE), Intel controller (`intel/ibt-0041-0041` firmware), Omarchy 4.6.1, Limine.

Tried it on yours? Open an issue with the **Hardware report** template, whether it worked or not.

## Prior art

- [mkinitcpio-bluetooth](https://github.com/irreleph4nt/mkinitcpio-bluetooth) (AUR) and the workarounds people shared in Omarchy's discussion about Bluetooth keyboards at the unlock prompt (formerly issue #1744). This project takes the same idea and tailors it to Omarchy: no AUR package, only one keyboard's keys in the image, a test build before touching the boot images, firmware detected automatically, and builds that never fail because of it.

## License

[MIT](LICENSE)
