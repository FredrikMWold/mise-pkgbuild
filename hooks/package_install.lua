local pkgbuild = require("pkgbuild")

function PLUGIN:PackageInstall(ctx)
    for _, pkg in ipairs(ctx.packages) do
        if ctx.dry_run then
            print("would build and install " .. pkgbuild.url(pkg.name))
        else
            local commit = pkgbuild.install(pkg.name)
            print("installed " .. pkg.name .. " at " .. commit:sub(1, 7))
        end
    end
end
