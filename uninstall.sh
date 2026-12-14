#!/bin/bash
# Removes the bt-keyboard hook and rebuilds the boot images without it.
# Run it as your user: it calls sudo.

set -Eeuo pipefail

readonly HOOK_NAME=bt-keyboard
readonly DROPIN=/etc/mkinitcpio.conf.d/zz-bt-keyboard.conf
readonly INSTALL_HOOK=/etc/initcpio/install/$HOOK_NAME
readonly RUNTIME_HOOK=/etc/initcpio/hooks/$HOOK_NAME

step() { printf '\n\033[1;34m==>\033[0m \033[1m%s\033[0m\n' "$*"; }
info() { printf '    %s\n' "$*"; }
die() {
  printf '\033[1;31m    x %s\033[0m\n' "$*" >&2
  exit 1
}

if ((EUID == 0)); then
  die "Run it as your user, not as root (it calls sudo when needed)."
fi

if command -v omarchy-boot-rebuild >/dev/null; then
  rebuild=(omarchy-boot-rebuild)
elif command -v limine-mkinitcpio >/dev/null; then
  rebuild=(limine-mkinitcpio)
else
  die "Neither omarchy-boot-rebuild nor limine-mkinitcpio was found."
fi

step "Removing the bt-keyboard hook"
found=0
for file in "$DROPIN" "$INSTALL_HOOK" "$RUNTIME_HOOK"; do
  if [[ -e $file ]]; then
    found=1
    info "$file"
  fi
done
((found)) || die "Nothing to remove: the hook is not installed."

read -r -p "    Remove these files and rebuild the boot images? [y/N] " answer
[[ $answer == [yY]* ]] || die "Stopped; nothing was changed."

sudo rm -f -- "$DROPIN" "$INSTALL_HOOK" "$RUNTIME_HOOK"

step "Rebuilding the boot images (${rebuild[*]})"
sudo "${rebuild[@]}" || die "${rebuild[*]} failed; run it again and check its output."

step "Done"
info "The unlock prompt is back to wired and 2.4 GHz keyboards only."
