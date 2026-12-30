#!/bin/bash
# The hq command, which runs the installed copy of hq. bash setup.sh hq installs it.
exec /usr/bin/python3 "$HOME/.local/share/dotfiles/hq/hq" "$@"
