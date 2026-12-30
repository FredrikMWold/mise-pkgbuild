local cmd = require("cmd")

local M = {}

-- Accepts owner/repo (GitHub) or a full git URL, and returns the URL to clone.
function M.url(name)
    if name:match("^[%w._-]+/[%w._-]+$") then
        return "https://github.com/" .. name .. ".git"
    end
    return name
end

-- Compares git URLs regardless of scheme, credentials, .git suffix or case.
function M.key(url)
    local key = url:lower()
    key = key:gsub("^%a[%w+.-]*://", "")
    key = key:gsub("^[^@/]*@", "")
    key = key:gsub("^([^/:]+):", "%1/")
    key = key:gsub("/+$", "")
    key = key:gsub("%.git$", "")
    return key
end

-- A filesystem-safe name for the repository's checkout and state.
function M.id(name)
    return (M.key(M.url(name)):gsub("[^%w._-]", "_"))
end

-- What was installed lives outside mise's cache, which `mise cache clear` empties.
local function state_dir()
    local base = os.getenv("XDG_STATE_HOME") or (os.getenv("HOME") .. "/.local/state")
    return base .. "/mise-pkgbuild"
end

local function cache_dir()
    local base = os.getenv("XDG_CACHE_HOME") or (os.getenv("HOME") .. "/.cache")
    return base .. "/mise-pkgbuild"
end

-- Returns the commit and package names recorded by the last install, or nil.
function M.state(name)
    local f = io.open(state_dir() .. "/" .. M.id(name), "r")
    if not f then
        return nil
    end
    local commit = f:read("*l")
    local pkgnames = {}
    for line in f:lines() do
        if line ~= "" then
            table.insert(pkgnames, line)
        end
    end
    f:close()
    if not commit or #pkgnames == 0 then
        return nil
    end
    return { commit = commit, pkgnames = pkgnames }
end

-- Returns the installed version of the first package, or nil when any is missing.
function M.installed_version(pkgnames)
    local ok, output = pcall(cmd.exec, 'pacman -Q -- $PKGNAMES', { env = { PKGNAMES = table.concat(pkgnames, " ") } })
    if not ok then
        return nil
    end
    return output:match("^%S+%s+(%S+)")
end

-- Returns the commit at the head of the origin's default branch, cached for 15
-- minutes, or nil when the origin can't be reached.
function M.remote_head(name)
    local ok, output = pcall(cmd.exec, [[
mkdir -p "$CACHE"
file="$CACHE/$ID.head"
if [ -z "$(find "$file" -mmin -15 2>/dev/null)" ]; then
  sha=$(GIT_TERMINAL_PROMPT=0 timeout 10 git ls-remote "$URL" HEAD 2>/dev/null | cut -f1)
  if [ -n "$sha" ]; then
    printf '%s\n' "$sha" >"$file.$$" && mv "$file.$$" "$file"
  fi
fi
[ -s "$file" ] && cat "$file"
exit 0
]], { env = { CACHE = cache_dir(), ID = M.id(name), URL = M.url(name) } })
    if not ok then
        return nil
    end
    local sha = output:match("^(%x+)")
    return sha
end

-- True when the recorded install exists in pacman and matches the origin's head.
function M.current(name, installed_only)
    local state = M.state(name)
    if not state then
        return false, nil
    end
    local version = M.installed_version(state.pkgnames)
    if not version then
        return false, nil
    end
    if installed_only then
        return true, version
    end
    local head = M.remote_head(name)
    return head == nil or head == state.commit, version
end

local select_auth = [[
auth=sudo
if [ ! -t 0 ] && [ -n "${WAYLAND_DISPLAY:-}${DISPLAY:-}" ] && command -v pkexec >/dev/null; then
  auth=pkexec
fi
]]

-- Clones or fast-forwards the repository, builds its PKGBUILD with makepkg and
-- installs the result, then records the commit and package names.
function M.install(name)
    local url = M.url(name)
    local id = M.id(name)
    local env = {
        URL = url,
        ID = id,
        CACHE = cache_dir(),
        STATE = state_dir(),
    }
    local prepared = cmd.exec([[
set -e
dir="$CACHE/$ID"
mkdir -p "$CACHE" "$STATE"
if [ -d "$dir/repo/.git" ]; then
  git -C "$dir/repo" remote set-url origin "$URL"
  GIT_TERMINAL_PROMPT=0 git -C "$dir/repo" fetch --quiet origin
  git -C "$dir/repo" reset --quiet --hard "$(git -C "$dir/repo" rev-parse origin/HEAD)"
  git -C "$dir/repo" clean --quiet -ffdx
else
  rm -rf "$dir/repo"
  GIT_TERMINAL_PROMPT=0 git clone --quiet "$URL" "$dir/repo"
fi
if [ -f "$dir/repo/pkgbuild/PKGBUILD" ]; then
  pkgdir="$dir/repo/pkgbuild"
elif [ -f "$dir/repo/PKGBUILD" ]; then
  pkgdir="$dir/repo"
else
  echo "no PKGBUILD at the root or in pkgbuild/ of $URL" >&2
  exit 1
fi
# makepkg ignores the user's git config, so sources from private repositories
# get the user's credential helpers through a config of their own.
gitconfig="$dir/gitconfig"
rm -f "$gitconfig"
[ -f /etc/makepkg.d/gitconfig ] && git config -f "$gitconfig" include.path /etc/makepkg.d/gitconfig
git config --global --get-regexp '^credential\.' 2>/dev/null | while read -r key value; do
  git config -f "$gitconfig" --add "$key" "$value"
done
touch "$gitconfig"
printf '%s\n%s\n%s\n' "$pkgdir" "$gitconfig" "$(git -C "$dir/repo" rev-parse HEAD)"
]], { env = env })
    local pkgdir, gitconfig, commit = prepared:match("^([^\n]+)\n([^\n]+)\n(%x+)")
    if not commit then
        error("could not prepare " .. url)
    end

    local srcinfo = cmd.exec("makepkg --printsrcinfo", { cwd = pkgdir })
    local pkgnames = {}
    for pkgname in srcinfo:gmatch("\npkgname = ([^\n]+)") do
        table.insert(pkgnames, pkgname)
    end
    if #pkgnames == 0 then
        error("the PKGBUILD in " .. url .. " declares no packages")
    end

    -- Load makepkg's usual config, including user overrides, before setting a default.
    local code = cmd.stream(select_auth .. [[
set -e
if [ "$auth" = pkexec ]; then
  conf=$(mktemp)
  trap 'rm -f "$conf"' EXIT
  export PKGBUILD_BASE_CONF="${MAKEPKG_CONF:-/etc/makepkg.conf}"
  cat >"$conf" <<'EOF'
source_makepkg_config "$PKGBUILD_BASE_CONF"
if (( ! ${#PACMAN_AUTH[@]} )); then
  PACMAN_AUTH=(pkexec)
fi
EOF
  export MAKEPKG_CONF="$conf"
fi
makepkg --syncdeps --install --force --cleanbuild --noconfirm
]], {
        cwd = pkgdir,
        env = {
            MAKEPKG_GIT_CONFIG = gitconfig,
            BUILDDIR = cache_dir() .. "/" .. id .. "/build",
            SRCDEST = cache_dir() .. "/" .. id .. "/sources",
            PKGDEST = cache_dir() .. "/" .. id .. "/packages",
        },
    })
    if code ~= 0 then
        error("makepkg failed for " .. url .. " with status " .. tostring(code))
    end

    cmd.exec([[mkdir -p "$STATE" && printf '%s\n' "$COMMIT" $PKGNAMES >"$STATE/$ID.$$" && mv "$STATE/$ID.$$" "$STATE/$ID"]], {
        env = { STATE = state_dir(), ID = id, COMMIT = commit, PKGNAMES = table.concat(pkgnames, " ") },
    })
    return commit
end

function M.uninstall(name)
    local state = M.state(name)
    if not state then
        error(name .. " was not installed by the pkgbuild plugin")
    end
    local code = cmd.stream(select_auth .. [["$auth" /usr/bin/pacman -R --noconfirm -- $PKGNAMES]], {
        env = { PKGNAMES = table.concat(state.pkgnames, " ") },
    })
    if code ~= 0 then
        error("pacman -R failed for " .. name .. " with status " .. tostring(code))
    end
    os.remove(state_dir() .. "/" .. M.id(name))
end

return M
