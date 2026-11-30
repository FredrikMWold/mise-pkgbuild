local pkgbuild = require("pkgbuild")

function PLUGIN:PackageUninstall(ctx)
    for _, pkg in ipairs(ctx.packages) do
        pkgbuild.uninstall(pkg.name)
    end
end
