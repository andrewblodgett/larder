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

# The icon goes where every desktop looks for an app's own, under the app's id.
# Touching the theme's folder makes them notice it.
icons=$data/icons/hicolor
mkdir -p "$icons/scalable/apps"
cp "$app/data/$id.svg" "$icons/scalable/apps/$id.svg"
touch "$icons"

# The launcher entry's name must be the app's id, so the desktop matches the
# running window to it. It also claims larder:// links, which the bookmarklet
# opens to subscribe to the blog you are looking at.
mkdir -p "$data/applications"
cat > "$data/applications/$id.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Larder
Comment=A calm feed reader for the blogs you follow
Exec="$app/larder" %u
Icon=$id
Terminal=false
StartupNotify=true
Categories=Network;News;
StartupWMClass=$id
MimeType=x-scheme-handler/larder;
DESKTOP
update-desktop-database "$data/applications" 2>/dev/null || true
xdg-mime default "$id.desktop" x-scheme-handler/larder 2>/dev/null || true

echo "Installed. Open Larder from your applications."
