#!/bin/sh
# Installs or updates Larder on Linux, from the latest build on GitHub:
#
#     curl -fsSL https://raw.githubusercontent.com/andrewblodgett/larder/main/install.sh | sh
#
# The app goes in ~/.local/share/larder/app, beside (never over) your library,
# ~/.local/share/larder/larder.db. A launcher entry puts it among your
# applications. Nothing needs root.
set -eu

repo=andrewblodgett/larder
id=dev.larder.larder
data=${XDG_DATA_HOME:-$HOME/.local/share}
app=$data/larder/app

temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT

echo "Downloading Larder..."
curl -fsSL "https://github.com/$repo/releases/download/latest/larder-linux-x64.tar.gz" \
  -o "$temp/larder.tar.gz"
tar -xzf "$temp/larder.tar.gz" -C "$temp"

# Swap the whole app at once, so a failed download never leaves half of one.
mkdir -p "$(dirname "$app")"
rm -rf "$app.old"
if [ -d "$app" ]; then mv "$app" "$app.old"; fi
mv "$temp/larder" "$app"
rm -rf "$app.old"

# The launcher entry's name must be the app's id, so the desktop matches the
# running window to it.
mkdir -p "$data/applications"
cat > "$data/applications/$id.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Larder
Comment=A calm feed reader for the blogs you follow
Exec="$app/larder"
Icon=application-rss+xml
Terminal=false
Categories=Network;News;
StartupWMClass=$id
DESKTOP
update-desktop-database "$data/applications" 2>/dev/null || true

echo "Installed. Open Larder from your applications."
