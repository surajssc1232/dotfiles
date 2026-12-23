# Games: Windows ones run with `play`, which keeps the runtimes they expect
# (Visual C++, DirectX, .NET, PhysX...) in one shared Proton prefix, so there
# are no DLLs to go looking for. Double-clicking an .exe or .msi uses it.
{ pkgs, ... }:

let
  play = pkgs.writeShellApplication {
    name = "play";
    # umu-launcher and gamemode come from the system, so that `play` runs the
    # same ones as everything else.
    runtimeInputs = with pkgs; [ coreutils findutils gnugrep libnotify util-linux ];
    text = builtins.readFile ../../scripts/play.sh;
  };

  playDesktop = pkgs.makeDesktopItem {
    name = "play";
    desktopName = "Play Windows game";
    comment = "Run a Windows game or installer with Proton";
    exec = "play %f";
    icon = "applications-games";
    categories = [ "Game" ];
    noDisplay = true;
    mimeTypes = [
      "application/x-msdownload"
      "application/vnd.microsoft.portable-executable"
      "application/x-ms-dos-executable"
      "application/x-msi"
    ];
  };
in
{
  environment.systemPackages = [ play playDesktop ];

  programs = {
    # The module rather than the bare package: it adds the 32-bit graphics
    # and controller support that Steam's own games need.
    steam.enable = true;
    gamemode.enable = true;
  };

  # Lets Wine hand Windows locks to the kernel: fewer stalls, less CPU.
  boot.kernelModules = [ "ntsync" ];
}
