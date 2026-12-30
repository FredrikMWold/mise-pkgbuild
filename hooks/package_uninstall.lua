local pkgbuild = require("pkgbuild")

function PLUGIN:PackageUninstall(ctx)
    if ctx.dry_run then return end
    for _, pkg in ipairs(ctx.packages) do
        pkgbuild.uninstall(pkg.name)
    end
end
