actions:
    @gh run list -R dbdahl/rpkgbuilder --workflow build-r-binaries.yml --limit 10

# Check a deployed source package, such as salso_0.3.72, on macOS,
# macOS-intel, windows, or windows-arm.
check source_basename os="macOS":
    gh workflow run check-r-package.yml --repo dbdahl/rpkgbuilder --ref main -f source_basename={{source_basename}} -f os={{os}}

checks:
    @gh run list -R dbdahl/rpkgbuilder --workflow check-r-package.yml --limit 10

deploy:
    #!/usr/bin/env bash
    set -euo pipefail
    marky --theme sakura-dark README.md
    mv README.html index.html
    rsync -av --delete index.html src bin dahl.byu.edu:docs/devel/website-professional/html/rpkgbuilder/

remove-r-version r_version: && _deploy-reminder
    rm -rf bin/windows/contrib/{{r_version}}
    rm -rf bin/windows/arm64/contrib/{{r_version}}
    rm -rf bin/macosx/big-sur-arm64/contrib/{{r_version}}

remove package: && _deploy-reminder
    rm -f src/contrib/{{package}}_*.tar.gz
    rm -f bin/windows/contrib/*/{{package}}_*.zip
    rm -f bin/windows/arm64/contrib/*/{{package}}_*.zip
    rm -f bin/macosx/big-sur-arm64/contrib/*/{{package}}_*.tgz
    rm -rf src/contrib/Archive/{{package}}
    rm -rf bin/windows/contrib/*/Archive/{{package}}
    rm -rf bin/windows/arm64/contrib/*/Archive/{{package}}
    rm -rf bin/macosx/big-sur-arm64/contrib/*/Archive/{{package}}
    Rscript -e 'drat::updateRepo(".", type = "source")'
    Rscript -e 'drat::updateRepo(".", type = "win.binary", version = NA)'
    Rscript -e 'for (d in Sys.glob("bin/windows/arm64/contrib/*")) tools::write_PACKAGES(d, type = "win.binary", latestOnly = FALSE)'
    Rscript -e 'drat::updateRepo(".", type = "mac.binary.big-sur-arm64", version = NA)'

sources:
    #!/usr/bin/env Rscript
    x <- read.dcf("src/contrib/PACKAGES")
    o <- order(x[, "Package"])
    write.table(
      x[o, c("Package", "Version"), drop = FALSE],
      row.names = FALSE,
      col.names = TRUE,
      quote = FALSE
    )

windows: (_binaries "bin/windows/contrib/*/PACKAGES")

windows-arm: (_binaries "bin/windows/arm64/contrib/*/PACKAGES")

macos: (_binaries "bin/macosx/big-sur-arm64/contrib/*/PACKAGES")

_binaries glob:
    #!/usr/bin/env Rscript
    paths <- Sys.glob("{{glob}}")
    if (!length(paths)) {
      quit(save = "no")
    }
    rows <- lapply(paths, function(path) {
      x <- read.dcf(path)
      data.frame(
        R = sub(".*/contrib/([^/]+)/PACKAGES$", "\\1", path),
        Package = x[, "Package"],
        Version = x[, "Version"],
        row.names = NULL,
        check.names = FALSE
      )
    })
    out <- do.call(rbind, rows)
    o <- order(out$R, out$Package)
    write.table(out[o, , drop = FALSE], row.names = FALSE, col.names = TRUE, quote = FALSE)

_deploy-reminder:
    @printf '\nLocal repo updated.\nRun `just deploy` to push the changes to the server.\n\n'
