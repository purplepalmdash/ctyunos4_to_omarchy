# Intel VA-API (iHD) for the nix profile's intel-media-driver.
# libva does not search ~/.nix-profile/lib/dri by default; expose it so
# VLC/mpv/Chromium/ffmpeg pick up hardware video decode/encode (UHD 630).
if [ -d "$HOME/.nix-profile/lib/dri" ]; then
  case ":${LIBVA_DRIVERS_PATH:-}:" in
    *":$HOME/.nix-profile/lib/dri:"*) ;;
    *) LIBVA_DRIVERS_PATH="$HOME/.nix-profile/lib/dri${LIBVA_DRIVERS_PATH:+:$LIBVA_DRIVERS_PATH}" ;;
  esac
  LIBVA_DRIVER_NAME="${LIBVA_DRIVER_NAME:-iHD}"
  export LIBVA_DRIVERS_PATH LIBVA_DRIVER_NAME
fi
