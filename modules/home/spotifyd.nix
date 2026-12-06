# Spotify without a browser: spotifyd is a small Spotify Connect speaker
# (~20 MB) that the quickshell Spotify widget plays on. Premium only.
#
# Log in once after the first switch:
#   spotifyd authenticate --cache-path ~/.cache/spotifyd
{ config, ... }:

{
  services.spotifyd = {
    enable = true;
    settings.global = {
      device_name = "Quickshell";
      device_type = "computer";
      backend = "pulseaudio";          # pipewire-pulse
      bitrate = 320;
      use_mpris = true;                # the widget reads what is playing from MPRIS
      dbus_type = "session";
      cache_path = "${config.home.homeDirectory}/.cache/spotifyd";
      no_audio_cache = true;           # keep only the login, not the music
      volume_normalisation = true;
      initial_volume = 80;
      autoplay = true;
    };
  };
}
