#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Capture the actual build command without fetching a repository.
lua - "$tmp/prune" >"$tmp/build" <<'LUA'
package.loaded.cmd = {
    exec = function(command)
        if command:find("printsrcinfo") then return "\npkgname = fixture\n" end
        return "/fixture\n/gitconfig\nabc123"
    end,
    stream = function(command) print(command); return 0 end,
}
local plugin = require("lib.pkgbuild")
plugin.install("test/fixture")
plugin.state = function() return { pkgnames = { "fixture" } } end
plugin.installed_version = function() return "1.0-1" end
plugin.remote_head = function() return "newer" end
package.loaded.pkgbuild = plugin
PLUGIN = {}
dofile("hooks/package_installed.lua")
local function status(version)
    return PLUGIN:PackageInstalled({packages = {{name = "test/fixture", version = version}}}).packages[1].state
end
assert(status(nil) == "missing")
assert(status("1.0-1") == "installed")
plugin.installed_version = function() return nil end
assert(status("1.0-1") == "missing")
package.loaded.cmd.stream = function(command)
    local file = assert(io.open(arg[1], "w"))
    file:write(command)
    file:close()
    return 1
end
assert(not pcall(plugin.uninstall, "test/fixture"))
LUA

cd "$tmp"
export PATH="$tmp:$PATH" HOME="$tmp" XDG_CONFIG_HOME="$tmp"
export MAKEPKG_CONF="$tmp/base.conf" WAYLAND_DISPLAY=fixture
unset DISPLAY
echo 'source /etc/makepkg.conf' >base.conf
cat >PKGBUILD <<'EOF'
pkgname=fixture
pkgver=1
pkgrel=1
arch=(any)
depends=(mise-pkgbuild-missing-fixture)
package() { :; }
EOF
cat >sudo <<'EOF'
#!/bin/sh
echo "${0##*/} $*" >args
exit 1
EOF
chmod +x sudo
ln -s sudo pkexec

check() {
  rm -f args
  "$@" </dev/null >log 2>&1 || :
  [[ -s args ]] || { cat log; exit 1; }
}
check sh build
grep -q '^pkexec .*pacman .*mise-pkgbuild-missing-fixture' args
check env -u WAYLAND_DISPLAY sh build
grep -q '^sudo -k .*pacman ' args
check script -qec 'sh build' /dev/null
grep -q '^sudo -k .*pacman ' args
echo 'PACMAN_AUTH=(sudo -n)' >>base.conf
check sh build
grep -q '^sudo -n .*pacman ' args
export PKGNAMES=fixture
check sh prune
grep -q '^pkexec /usr/bin/pacman -R --noconfirm -- fixture$' args
check script -qec 'sh prune' /dev/null
grep -q '^sudo /usr/bin/pacman -R --noconfirm -- fixture$' args
