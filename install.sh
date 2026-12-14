#!/bin/bash
# Lets a paired Bluetooth keyboard type the disk unlock passphrase on Omarchy.
#
#   bash install.sh                     pick the paired keyboard
#   bash install.sh AA:BB:CC:DD:EE:FF   use this keyboard
#   bash install.sh --debug             also log bluetoothd in detail at boot
#
# It installs the bt-keyboard mkinitcpio hook, test-builds an image in /tmp,
# checks what went into it, and only then rebuilds the real boot images
# (omarchy-boot-rebuild, or limine-mkinitcpio on older Omarchy). Any failure
# before that point removes what it installed and leaves the boot images
# untouched. Run it as your user: it calls sudo.

set -Eeuo pipefail

SOURCE_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
readonly SOURCE_DIR
readonly HOOK_NAME=bt-keyboard
readonly DROPIN=/etc/mkinitcpio.conf.d/zz-bt-keyboard.conf
readonly INSTALL_HOOK=/etc/initcpio/install/$HOOK_NAME
readonly RUNTIME_HOOK=/etc/initcpio/hooks/$HOOK_NAME
readonly STORAGE=/var/lib/bluetooth
readonly MIN_ESP_FREE_MB=64

files_installed=0
work_dir=''
rebuild=()

step() { printf '\n\033[1;34m==>\033[0m \033[1m%s\033[0m\n' "$*"; }
info() { printf '    %s\n' "$*"; }
warn() { printf '\033[1;33m    ! %s\033[0m\n' "$*" >&2; }
die() {
  printf '\033[1;31m    x %s\033[0m\n' "$*" >&2
  exit 1
}

usage() {
  sed -n '2,12s/^# \{0,1\}//p' "${BASH_SOURCE[0]}"
}

confirm() {
  local answer
  read -r -p "    $1 [y/N] " answer
  [[ $answer == [yY]* ]]
}

remove_installed_files() {
  sudo rm -f -- "$DROPIN" "$INSTALL_HOOK" "$RUNTIME_HOOK"
}

on_exit() {
  local status=$?
  if ((status != 0 && files_installed)); then
    warn "Removing the hook files again; the boot images were not touched."
    remove_installed_files || true
  fi
  if [[ -n $work_dir ]]; then
    sudo rm -rf -- "$work_dir"
  fi
  return "$status"
}
trap on_exit EXIT

# HOOKS as mkinitcpio will see them, without this tool's drop-in.
effective_hooks() {
  bash -c '
    set +eu
    . /etc/mkinitcpio.conf
    for f in /etc/mkinitcpio.conf.d/*.conf; do
      [[ $f == "$1" ]] || . "$f"
    done
    printf "%s\n" "${HOOKS[*]}"
  ' effective_hooks "$DROPIN" 2>/dev/null
}

device_field() {
  bluetoothctl info "$1" 2>/dev/null | sed -n "s/^[[:space:]]*$2: //p" | head -n 1 || true
}

address=''
debug=no
for argument in "$@"; do
  case $argument in
  -h | --help)
    usage
    exit 0
    ;;
  --debug) debug=yes ;;
  -*) die "Unknown option '$argument' (see --help)." ;;
  *) address=${argument^^} ;;
  esac
done

# --------------------------------------------------------------------------
step "Checking the system"

if ((EUID == 0)); then
  die "Run it as your user, not as root (it calls sudo when needed)."
fi

for command in bluetoothctl mkinitcpio lsinitcpio dbus-daemon journalctl; do
  command -v "$command" >/dev/null || die "'$command' was not found."
done
[[ -x /usr/lib/bluetooth/bluetoothd ]] || die "/usr/lib/bluetooth/bluetoothd was not found (bluez)."
for file in "$SOURCE_DIR/initcpio/install/$HOOK_NAME" "$SOURCE_DIR/initcpio/hooks/$HOOK_NAME"; do
  [[ -f $file ]] || die "Missing $file next to this script."
done

# omarchy-boot-rebuild covers Limine and systemd-boot and checks what
# limine-mkinitcpio does not; older Omarchy only has limine-mkinitcpio.
if command -v omarchy-boot-rebuild >/dev/null; then
  rebuild=(omarchy-boot-rebuild)
elif command -v limine-mkinitcpio >/dev/null; then
  rebuild=(limine-mkinitcpio)
else
  die "Neither omarchy-boot-rebuild nor limine-mkinitcpio was found."
fi
info "Boot images are rebuilt with: ${rebuild[*]}"

hooks=" $(effective_hooks) "
[[ $hooks == *" encrypt "* ]] || die "HOOKS has no busybox 'encrypt' hook; this tool only supports that boot (HOOKS:$hooks)."
[[ $hooks != *" systemd "* ]] || die "HOOKS uses the systemd initramfs, which this tool does not support."
info "Busybox initramfs with 'encrypt': ok"

systemctl is-active --quiet bluetooth.service || die "bluetooth.service is not running."

sudo -v || die "sudo is needed."

# --------------------------------------------------------------------------
step "Finding the keyboard"

if [[ -n $address ]]; then
  [[ $address =~ ^([0-9A-F]{2}:){5}[0-9A-F]{2}$ ]] || die "'$address' is not a Bluetooth address."
  [[ $(device_field "$address" Paired) == "yes" ]] || die "$address is not paired."
else
  keyboards=()
  while read -r mac; do
    if [[ $(device_field "$mac" Icon) == "input-keyboard" ]]; then
      keyboards+=("$mac")
    fi
  done < <(bluetoothctl devices Paired | awk '$1 == "Device" { print $2 }')

  case ${#keyboards[@]} in
  0) die "No paired keyboard found. Pair it first (Omarchy menu > Setup > Bluetooth, or bluetoothctl)." ;;
  1) address=${keyboards[0]} ;;
  *)
    info "More than one paired keyboard:"
    for i in "${!keyboards[@]}"; do
      info "  $((i + 1))) ${keyboards[i]}  $(device_field "${keyboards[i]}" Name)"
    done
    read -r -p "    Which one? [1-${#keyboards[@]}] " choice
    if ! [[ $choice =~ ^[0-9]+$ ]] || ((choice < 1 || choice > ${#keyboards[@]})); then
      die "Invalid choice."
    fi
    address=${keyboards[choice - 1]}
    ;;
  esac
fi

name=$(device_field "$address" Name)
info "Keyboard: ${name:-unknown} ($address)"

if [[ $(device_field "$address" Bonded) == "no" ]]; then
  die "The keyboard is paired but not bonded, so no keys are stored. Remove it and pair it again."
fi
if [[ $(device_field "$address" Trusted) != "yes" ]]; then
  bluetoothctl trust "$address" >/dev/null || die "Could not mark $address as trusted."
  info "Marked as trusted."
fi
if [[ $(device_field "$address" Connected) != "yes" ]]; then
  warn "The keyboard is not connected right now (that is fine if it is paired)."
fi

mapfile -t adapters < <(sudo find "$STORAGE" -mindepth 2 -maxdepth 2 -type d -name "$address" -printf '%h\n' | xargs -r -n1 basename)
((${#adapters[@]})) || die "No pairing data for $address under $STORAGE."
adapter=${adapters[0]}
if ((${#adapters[@]} > 1)); then
  warn "Paired on more than one adapter; using $adapter."
fi
info "Adapter: $adapter"

if ! sudo grep -qE '^\[(LongTermKey|PeripheralLongTermKey|SlaveLongTermKey|LinkKey)\]' "$STORAGE/$adapter/$address/info"; then
  die "No pairing key stored for $address. Remove the keyboard and pair it again."
fi
info "Pairing keys: ok"

# --------------------------------------------------------------------------
step "Reading the Bluetooth controller"

modules=()
for hci in /sys/class/bluetooth/hci*; do
  [[ -e $hci/device/driver/module ]] || continue
  module=$(basename "$(readlink -f "$hci/device/driver/module")")
  if [[ $module =~ ^[A-Za-z0-9_-]+$ && " ${modules[*]} " != *" $module "* ]]; then
    modules+=("$module")
  fi
done
if ((${#modules[@]} == 0)); then
  warn "No controller driver found in /sys; only btusb will be added."
fi
info "Driver: ${modules[*]:-btusb}"

# Drivers such as btintel do not declare every file their newer chips load,
# so take the ones this boot actually loaded from the kernel log.
firmware=()
while read -r fw; do
  if compgen -G "/usr/lib/firmware/$fw*" >/dev/null; then
    firmware+=("$fw")
  fi
done < <(
  sudo journalctl -k -b -o cat --no-pager 2>/dev/null |
    grep -i 'bluetooth' |
    grep -oE '(intel|rtl_bt|mediatek|brcm|qca|qcom|nxp|ti-connectivity)/[A-Za-z0-9_.+-]+' |
    sed -E 's/\.+$//; s/\.(zst|xz)$//' |
    sort -u || true
)
if ((${#firmware[@]})); then
  info "Firmware loaded this boot: ${firmware[*]}"
else
  info "Firmware: none found in the kernel log (the driver's declared files are added anyway)."
fi

esp_free=$(df -BM --output=avail /boot 2>/dev/null | tail -n 1 | tr -dc '0-9' || true)
esp_free=${esp_free:-0}
info "Free space on /boot: ${esp_free} MB"
if ((esp_free < MIN_ESP_FREE_MB)); then
  warn "Less than $MIN_ESP_FREE_MB MB free; every boot image grows by a few MB."
  confirm "Continue anyway?" || die "Stopped."
fi

# --------------------------------------------------------------------------
step "Plan"
info "1. Install the hook in /etc/initcpio/ and $DROPIN"
info "2. Test-build an image in /tmp and check its contents"
info "3. Rebuild the boot images with ${rebuild[*]}"
echo
warn "The keyboard's pairing keys will sit inside the boot image, on the unencrypted"
warn "boot partition. Someone with access to it could use them to listen to this"
warn "keyboard over the air, including the disk passphrase as you type it."
echo
confirm "Continue?" || die "Stopped; nothing was changed."

# --------------------------------------------------------------------------
step "Installing the hook"

dropin_content=$(
  cat <<EOF
# Bluetooth keyboard at the disk unlock prompt (bt-keyboard hook).
# Written by omarchy-bt-keyboard/install.sh; remove it with uninstall.sh.
# After pairing the keyboard again, rebuild the boot images: sudo ${rebuild[*]}

BT_KEYBOARD_ADDRESS="$address"
BT_KEYBOARD_ADAPTER="$adapter"
BT_KEYBOARD_MODULES=(${modules[*]})
BT_KEYBOARD_FIRMWARE=(${firmware[*]})

# yes: bluetoothd logs debug output to /run/bt-keyboard/bluetoothd.log
BT_KEYBOARD_DEBUG=$debug

# Run right before the busybox encrypt hook. Omarchy's 00-omarchy-hooks.conf
# sets HOOKS again on every build, so this drop-in sorts after it and inserts
# the hook each time. A systemd initramfs (sd-encrypt) is left alone.
if [[ " \${HOOKS[*]} " == *" encrypt "* && " \${HOOKS[*]} " != *" bt-keyboard "* ]]; then
  _bt_keyboard_hooks=()
  for _bt_keyboard_hook in "\${HOOKS[@]}"; do
    [[ \$_bt_keyboard_hook == "encrypt" ]] && _bt_keyboard_hooks+=(bt-keyboard)
    _bt_keyboard_hooks+=("\$_bt_keyboard_hook")
  done
  HOOKS=("\${_bt_keyboard_hooks[@]}")
  unset _bt_keyboard_hooks _bt_keyboard_hook
fi
EOF
)

files_installed=1
sudo install -Dm644 "$SOURCE_DIR/initcpio/install/$HOOK_NAME" "$INSTALL_HOOK"
sudo install -Dm644 "$SOURCE_DIR/initcpio/hooks/$HOOK_NAME" "$RUNTIME_HOOK"
printf '%s\n' "$dropin_content" | sudo install -Dm644 /dev/stdin "$DROPIN"
info "Installed $INSTALL_HOOK"
info "Installed $RUNTIME_HOOK"
info "Installed $DROPIN"

# --------------------------------------------------------------------------
step "Test build (the boot images are not touched yet)"

work_dir=$(mktemp -d -t bt-keyboard.XXXXXX)
test_image=$work_dir/test.img
build_log=$work_dir/build.log

info "This takes a minute: it is a full image, splash and drivers included."
# The log belongs to the user; only mkinitcpio needs root.
# shellcheck disable=SC2024
if ! sudo mkinitcpio -k "$(uname -r)" -g "$test_image" >"$build_log" 2>&1; then
  tail -n 30 "$build_log" >&2
  die "The test build failed (log above)."
fi

if grep -q 'bt-keyboard:.*skipped' "$build_log"; then
  grep 'bt-keyboard:' "$build_log" >&2
  die "The hook skipped itself (message above)."
fi
grep 'bt-keyboard:' "$build_log" | sed 's/^/    /' >&2 || true

contents=$(sudo lsinitcpio "$test_image")
missing=()
for pattern in \
  '^hooks/bt-keyboard$' \
  '^usr/lib/bluetooth/bluetoothd$' \
  '^usr/bin/dbus-daemon$' \
  '^usr/lib/bt-keyboard/dbus\.conf$' \
  '^etc/passwd$' \
  '^etc/group$' \
  "^var/lib/bluetooth/$adapter/$address/info\$" \
  '/btusb\.ko' \
  '/uhid\.ko'; do
  grep -qE "$pattern" <<<"$contents" || missing+=("$pattern")
done
((${#missing[@]} == 0)) || die "The test image is missing: ${missing[*]}"
for fw in "${firmware[@]}"; do
  grep -qF "$fw" <<<"$contents" || warn "Firmware $fw is not in the test image."
done
info "Test image ok ($(du -h "$test_image" | cut -f1))."

# --------------------------------------------------------------------------
step "Rebuilding the boot images (${rebuild[*]})"

if ! sudo "${rebuild[@]}"; then
  warn "${rebuild[*]} failed; removing the hook and rebuilding without it."
  remove_installed_files
  files_installed=0
  if ! sudo "${rebuild[@]}"; then
    warn "The rebuild without the hook failed too; run 'sudo ${rebuild[*]}' and check its output."
  fi
  die "The boot images could not be rebuilt with the hook."
fi
files_installed=0

step "Done"
info "Keep a wired keyboard nearby for the first reboot, just in case."
info "At the password prompt: press a key on the keyboard, wait 2-3 seconds"
info "for it to reconnect, then type the password."
info "After booting, the logs are in /run/bt-keyboard/ (debug: $debug)."
info "To undo: bash uninstall.sh"
