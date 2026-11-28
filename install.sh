#!/bin/zsh
# Compiles PlayCount.applescript into Music's Scripts menu as "Set Play Count".
set -euo pipefail
here=${0:A:h}
dest="$HOME/Library/Music/Scripts"
mkdir -p "$dest"
osacompile -o "$dest/Set Play Count.scpt" "$here/PlayCount.applescript"
echo "Installed: $dest/Set Play Count.scpt"
echo "In Music, select songs, then choose Set Play Count from the Scripts menu (the scroll icon in the menu bar)."
echo "If the Scripts menu isn't showing yet, quit and reopen Music."
