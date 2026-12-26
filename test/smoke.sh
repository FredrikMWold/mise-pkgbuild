#!/usr/bin/env bash
# Runs the installed plugin against a throwaway config holding one package.
# History stays off: a bootstrap under a config without [dotfiles] would
# otherwise save an empty checkpoint and drop every tracked file from history.
set -euo pipefail

package=${1:-FredrikMWold/home-theater}
config=$(mktemp --suffix=.toml)
trap 'rm -f "$config"' EXIT
printf '[bootstrap.packages]\n"pkgbuild:%s" = "latest"\n' "$package" >"$config"

export MISE_CONFIG_FILE=$config MISE_HISTORY_ENABLED=false
mise bootstrap packages status
mise bootstrap packages apply --manager pkgbuild "${@:2}"
