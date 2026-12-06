# One-shot setup for a fresh NixOS install:
#
#   nix --extra-experimental-features "nix-command flakes" \
#     run github:surajssc1232/dotfiles
#
# Clones the repo, creates hosts/<hostname> for this machine from its
# own hardware-configuration.nix, and switches to it. Running it again on a
# machine that already has a host folder just rebuilds.

repo_url="${DOTFILES_REPO:-https://github.com/surajssc1232/dotfiles}"
repo="${DOTFILES_DIR:-$HOME/dotfiles}"

ask() { # ask <prompt> <default>
  local answer
  read -r -p "$1 [$2]: " answer </dev/tty
  echo "${answer:-$2}"
}

if [ "$(id -u)" = 0 ]; then
  echo "Run this as your normal user, not root (sudo is used where needed)." >&2
  exit 1
fi
if [ ! -e /etc/NIXOS ]; then
  echo "This installer is for NixOS. On other distros see the README." >&2
  exit 1
fi

if [ ! -d "$repo/.git" ]; then
  echo "==> Cloning $repo_url into $repo"
  git clone "$repo_url" "$repo"
fi
cd "$repo"

default_host=$(hostname)
# "nixos" is the stock hostname and is already taken by the author's laptop.
[ "$default_host" = nixos ] && default_host="$USER-pc"
host=$(ask "Hostname for this machine" "$default_host")
hostdir="hosts/$host"

if [ -d "$hostdir" ]; then
  echo "==> $hostdir already exists, rebuilding it"
else
  user=$(ask "Your username" "$USER")
  timezone=$(ask "Time zone" "$(timedatectl show -p Timezone --value 2>/dev/null || echo UTC)")
  state_version=$(nixos-version | cut -c1-5)

  if [ -d /sys/firmware/efi ]; then
    bootloader='  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;'
  else
    disk=$(ask "Disk to install GRUB on (BIOS system)" "/dev/sda")
    bootloader="  boot.loader.grub.enable = true;
  boot.loader.grub.device = \"$disk\";"
  fi

  echo "==> Creating $hostdir"
  mkdir -p "$hostdir"
  if [ -f /etc/nixos/hardware-configuration.nix ]; then
    cp /etc/nixos/hardware-configuration.nix "$hostdir/"
  else
    nixos-generate-config --show-hardware-config > "$hostdir/hardware-configuration.nix"
  fi

  sed -e "s|@user@|$user|" \
      -e "s|@timezone@|$timezone|" \
      -e "s|@stateVersion@|$state_version|" \
      hosts/template.nix > "$hostdir/default.nix.tmp"
  # The bootloader block spans several lines, so it is spliced in separately.
  while IFS= read -r line; do
    if [ "$line" = "@bootloader@" ]; then printf '%s\n' "$bootloader"; else printf '%s\n' "$line"; fi
  done < "$hostdir/default.nix.tmp" > "$hostdir/default.nix"
  rm "$hostdir/default.nix.tmp"

  # Flakes only see files git knows about.
  git add "$hostdir"

  if [ "$user" != "$USER" ]; then
    echo "NOTE: '$user' will be created without a password. Set one after the"
    echo "      rebuild with: sudo passwd $user"
  fi
fi

echo
echo "Ready to switch this machine to $repo#$host"
echo "(review or edit $repo/$hostdir/default.nix first if you like)."
case $(ask "Continue? (y/n)" "y") in
  [yY]*) ;;
  *) echo "Stopped. Run this again, or: sudo nixos-rebuild switch --flake $repo#$host"; exit 0 ;;
esac

echo "==> Building and switching (this takes a while the first time)"
sudo nixos-rebuild switch --flake "$repo#$host" \
  --option extra-experimental-features "nix-command flakes"

echo
echo "Done. Reboot to land in niri. Your configs are symlinked from $repo,"
echo "so edit them there and commit as you like."
