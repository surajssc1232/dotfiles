# dotfiles

My NixOS desktop: **niri** + **quickshell** bar/launcher/greeter, **foot**,
**fish**, **helix** and **neovim**, with dark Adwaita theming, all set up by one
flake.

## Fresh NixOS install (one command)

Install NixOS with any installer option (a minimal install is fine), log in as
your user, and run:

```sh
nix --extra-experimental-features "nix-command flakes" \
  run github:surajssc1232/dotfiles
```

The installer:

1. clones this repo to `~/dotfiles`
2. asks for a hostname, username and time zone
3. creates `nixos/hosts/<hostname>/` from your machine's own
   `hardware-configuration.nix`, with a bootloader that fits your machine
   (systemd-boot on UEFI, GRUB on BIOS)
4. runs `nixos-rebuild switch`

Reboot and you land in niri. Your `~/.config/{niri,fish,foot,quickshell,…}`
are symlinks into `~/dotfiles`, so edit them there and commit as you like.
Rebuild later with:

```sh
sudo nixos-rebuild switch --flake ~/dotfiles#<hostname>
```

Your machine's settings live in `nixos/hosts/<hostname>/default.nix`
(time zone, Intel GPU drivers, bootloader, extra packages).

## Use it from your own flake

If you already have a NixOS flake, add this repo as an input and keep your own
config:

```nix
inputs.dotfiles.url = "github:surajssc1232/dotfiles";

# in nixosSystem { modules = [ ... ]; }
dotfiles.nixosModules.default
{
  dots.user = "alice";
  dots.configSource = "store";   # read-only configs, no clone needed
}
```

`nix flake update` pulls in my latest changes. To start a new flake like this:

```sh
mkdir ~/nixos && cd ~/nixos
nix flake init -t github:surajssc1232/dotfiles
```

### Options

| option              | default               | what it does |
|---------------------|-----------------------|--------------|
| `dots.user`         | required              | main user; created if missing, auto-logged into niri |
| `dots.configSource` | `"symlink"`           | `symlink` to the clone at `dots.repoPath`, `store` for read-only copies, `none` to leave `~/.config` alone |
| `dots.repoPath`     | `~/dotfiles`          | where the repo is cloned |
| `dots.intelGpu`     | `false`               | Intel VA-API driver and early i915 |
| `dots.autoLogin`    | `true`                | boot straight into a locked niri session |

## Other distros

Only the configs are portable. Install niri, quickshell, foot, fish, fuzzel
and helix with your package manager, then:

```sh
git clone https://github.com/surajssc1232/dotfiles ~/dotfiles
for d in fish foot fuzzel niri nushell quickshell; do
  ln -sfn ~/dotfiles/$d ~/.config/$d
done
ln -sfn ~/dotfiles/nixos/helix/config.toml    ~/.config/helix/config.toml
ln -sfn ~/dotfiles/nixos/helix/languages.toml ~/.config/helix/languages.toml
```

Back up any existing folders first. The home-manager part
(`homeManagerModules.default`) also works with standalone home-manager on any
distro.

## Layout

```
flake.nix                 hosts, modules, template, installer
nixos/configuration.nix   the shared system (nixosModules.default)
nixos/home.nix            the shared user setup (homeManagerModules.default)
nixos/hosts/<name>/       one folder per machine
nixos/install.sh          what `nix run` executes
template/                 starter flake for `nix flake init`
fish/ foot/ niri/ …       ~/.config folders
```
