#!/bin/bash
# Build Hevyfin for Linux and install it for the current user (menu entry + icon).
# Run from a shell that has Flutter and the mpv development package (mpv-devel / libmpv-dev),
# for example a toolbox or distrobox; the result also runs on the host.
# libmpv and a few libraries an immutable host may lack are bundled in lib/mpv, and a launcher
# points the loader there.
set -euo pipefail
cd "$(dirname "$0")/.."
[ "$(uname -m)" = x86_64 ] || { echo "This script is for x86-64 computers; this one is $(uname -m)" >&2; exit 1; }
# ldconfig is in /sbin, which isn't on everyone's PATH (Debian). 64-bit only: Steam and the like
# bring 32-bit libraries too.
MPV=$(PATH="$PATH:/usr/sbin:/sbin" ldconfig -p | awk '$1 == "libmpv.so.2" && /x86-64/ && !p {p = $NF} END {print p}')
[ -n "$MPV" ] || { echo "libmpv.so.2 not found: install mpv's development package first (docs/building.md)" >&2; exit 1; }
flutter build linux --release
B=build/linux/x64/release/bundle
mkdir -p $B/lib/mpv
cp -L "$MPV" $B/lib/mpv/
# By name without the version: that differs per distribution.
ldd "$MPV" | awk '$1 ~ /^lib(lua|mujs|uchardet|vapoursynth-script|xevdb?|xeveb?|Xpresent|nghttp3)[-.0-9a-z]*\.so/ && $3 ~ /^\// {print $3}' |
  while read -r p; do cp -L "$p" $B/lib/mpv/; done
DEST="$HOME/.local/opt/hevyfin"
rm -rf "$DEST" && mkdir -p "$DEST" && cp -a $B/. "$DEST/"
cat > "$DEST/hevyfin.sh" <<SH
#!/bin/sh
export LD_LIBRARY_PATH="$DEST/lib/mpv\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"
exec "$DEST/hevyfin" "\$@"
SH
chmod +x "$DEST/hevyfin.sh"
install -Dm644 branding/icon-512.png "$HOME/.local/share/icons/hicolor/512x512/apps/io.github.nickhemeryckehevan.hevyfin.png"
install -Dm644 branding/icon-256.png "$HOME/.local/share/icons/hicolor/256x256/apps/io.github.nickhemeryckehevan.hevyfin.png"
mkdir -p "$HOME/.local/share/applications"
# The file name matches the GTK application id so Wayland shows the right icon.
cat > "$HOME/.local/share/applications/io.github.nickhemeryckehevan.hevyfin.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Hevyfin
GenericName=Video Player
Comment=Watch your Jellyfin library and request more through Seerr
Exec=$DEST/hevyfin.sh
Icon=io.github.nickhemeryckehevan.hevyfin
Terminal=false
Categories=AudioVideo;Video;Player;
Keywords=jellyfin;movies;shows;netflix;seerr;
StartupWMClass=io.github.nickhemeryckehevan.hevyfin
DESKTOP
update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
echo "Installed to $DEST. Launch Hevyfin from the app menu."
