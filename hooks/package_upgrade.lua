local pkgbuild = require("pkgbuild")

function PLUGIN:PackageUpgrade(ctx)
    for _, pkg in ipairs(ctx.packages) do
        if pkgbuild.current(pkg.name) then
            print(pkg.name .. " is up to date")
        elseif ctx.dry_run then
            print("would rebuild " .. pkgbuild.url(pkg.name))
        else
            local commit = pkgbuild.install(pkg.name)
            print("upgraded " .. pkg.name .. " to " .. commit:sub(1, 7))
        end
    end
end
