# Programs that need system-level setup (shell, tmux, nix-ld, appimage).
{ pkgs, ... }:

{
  programs = {
    git = {
      enable = true;
      config = {
        credential.helper = "cache";
      };
    };
    localsend.enable = true;
    appimage = {
      enable = true;
      binfmt = true;
      # extra libs some AppImages expect from the host (e.g. Epic Games Launcher needs libgpg-error)
      package = pkgs.appimage-run.override {
        extraPkgs = pkgs: [ pkgs.libgpg-error ];
      };
    };
    fish.enable = true;
    direnv = {
      enable = true;
      nix-direnv.enable = true;
    };
    nix-ld = {
      enable = true;
      libraries = with pkgs; [
        stdenv.cc.cc.lib
        zlib
        openssl
        curl
        glibc
        libgcc

        # X11 / GL / Vulkan, needed for prebuilt Wine/Proton builds (Heroic,
        # Lutris) to load their graphics driver via dlopen at runtime.
        libx11
        libxext
        libxrandr
        libxinerama
        libxcursor
        libxi
        libxfixes
        libxrender
        libxcomposite
        libxdamage
        libxcb
        libGL
        libglvnd
        vulkan-loader
      ];
    };
    tmux = {
      enable = true;
      terminal = "tmux-256color";
      clock24 = true; # Use 24-hour format
      escapeTime = 0;

      extraConfig = ''
        # Status bar configuration
        set -g status-position top
        set -g status-interval 1  # Update every second

        # Right side: battery and clock
        set -g status-right-length 50
        set -g status-right "#[fg=yellow]#(cat /sys/class/power_supply/BAT0/capacity 2>/dev/null || cat /sys/class/power_supply/BAT1/capacity 2>/dev/null || echo N/A)%% #[fg=white]| #[fg=green]%H:%M:%S #[fg=white]| #[fg=blue]%Y-%m-%d"

        # Left side: session name
        set -g status-left ""
        set -g status-left-length 0


        # Make status bar transparent
        set -g status-style bg=default,fg=white

        # Make pane borders transparent
        set -g pane-border-style fg=default
        set -g pane-active-border-style fg=cyan

        # Make window status transparent
        setw -g window-status-style bg=default,fg=white
        setw -g window-status-current-style bg=default,fg=cyan,bold

        # Prefix key configuration (commented out as in your config)
        # unbind C-b
        # set -g prefix C-a
        # bind M-a send-prefix

        # Create new window with Alt+c
        unbind C-c
        bind -n M-c new-window

        # Split panes using Alt+| and Alt+- without prefix
        bind -n M-\\ split-window -h  # Alt+\ (which appears as |)
        bind -n M-- split-window -v   # Alt+-

        # Switch panes using arrow keys without prefix
        bind -n M-Left select-pane -L
        bind -n M-Right select-pane -R
        bind -n M-Up select-pane -U
        bind -n M-Down select-pane -D

        # Switch windows using Shift+arrow without prefix
        bind -n S-Left previous-window
        bind -n S-Right next-window

        # Current pane close with Alt+x without prefix
        bind -n M-x kill-pane
      '';
    };
    gamemode.enable = true;
    niri.enable = true;
    zoxide = {
      enable = true;
      flags = [
        "--no-cmd"
        "--cmd j"
      ];
    };
  };
}
