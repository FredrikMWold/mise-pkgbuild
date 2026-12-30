local pkgbuild = require("pkgbuild")

-- mise only knows installed and missing, so a package built from an older commit
-- than the origin's head is reported missing; PackageInstall then rebuilds it.
function PLUGIN:PackageInstalled(ctx)
    local results = {}
    for _, pkg in ipairs(ctx.packages) do
        -- Prune passes the recorded version; "latest" passes nil. An older build still exists.
        local current, version = pkgbuild.current(pkg.name, pkg.version ~= nil)
        table.insert(results, {
            name = pkg.name,
            state = current and "installed" or "missing",
            version = current and version or nil,
        })
    end
    return { packages = results }
end
