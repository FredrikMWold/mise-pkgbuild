# mise-pkgbuild

A [mise bootstrap package manager plugin](https://mise.jdx.dev/bootstrap/packages/plugins.html)
that builds an Arch package from a PKGBUILD kept in a git repository and installs it with pacman.
It suits private apps that can't go on the AUR.

```toml
[bootstrap.plugins]
pkgbuild = "https://github.com/FredrikMWold/mise-pkgbuild"

[bootstrap.packages]
"pkgbuild:FredrikMWold/home-theater" = "latest"   # owner/repo on GitHub
"pkgbuild:https://git.example.com/me/app.git" = "latest"
```

The PKGBUILD is read from `pkgbuild/PKGBUILD`, or `PKGBUILD` at the repository root.

| mise command | What runs |
| --- | --- |
| `mise bootstrap packages status` | `pacman -Q` for the recorded packages, and `git ls-remote` to compare the built commit with the origin's head |
| `mise bootstrap packages apply` | clone or fetch the repository, then `makepkg --syncdeps --install --force --cleanbuild` for missing or outdated packages |
| `mise bootstrap packages upgrade` | the same build, only for packages behind their origin |
| `mise bootstrap packages prune --manager pkgbuild` | `sudo pacman -R`, only for packages mise installed |

Pruning checks the recorded package names with pacman, even if the source
repository has newer commits. Add `--dry-run` to preview removals.

Installing and pruning use sudo in a terminal. In a graphical session without a
terminal, the plugin uses polkit (`pkexec`) when available. Builds still run
as your user and respect an existing makepkg `PACMAN_AUTH`.
This goes against mise's rule that plugins never elevate, the same way the built-in
`aur` manager lets yay call sudo.

makepkg ignores the user's git config, so the plugin hands it a config with your
`credential.*` settings (such as `gh auth setup-git`), letting PKGBUILDs fetch private
HTTPS sources.

The checkout, sources and built packages live in `$XDG_CACHE_HOME/mise-pkgbuild`; the built
commit and package names in `$XDG_STATE_HOME/mise-pkgbuild`. Remote lookups time out after
10 seconds and are cached for 15 minutes; an unreachable origin counts as up to date.

## Testing

`test/polkit.sh` checks package authentication with stubs instead of installing packages.

`test/smoke.sh [owner/repo] [apply flags]` runs the installed plugin against a throwaway config, for example `test/smoke.sh FredrikMWold/home-theater --dry-run`. It turns mise history off for the run.
