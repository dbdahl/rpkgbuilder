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

remove package: && _update-indexes _deploy-reminder
    rm -f src/contrib/{{package}}_*.tar.gz
    rm -f bin/windows/contrib/*/{{package}}_*.zip
    rm -f bin/windows/arm64/contrib/*/{{package}}_*.zip
    rm -f bin/macosx/big-sur-arm64/contrib/*/{{package}}_*.tgz
    rm -rf src/contrib/Archive/{{package}}
    rm -rf bin/windows/contrib/*/Archive/{{package}}
    rm -rf bin/windows/arm64/contrib/*/Archive/{{package}}
    rm -rf bin/macosx/big-sur-arm64/contrib/*/Archive/{{package}}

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

# Update the package indexes as drat::updateRepo() does, except that a
# directory left without packages gets an empty index: update_PACKAGES()
# stops on such a directory, or leaves its old index in place.
_update-indexes:
    #!/usr/bin/env Rscript
    dirs <- list(
      source = "src/contrib",
      win.binary = Sys.glob(c("bin/windows/contrib/*", "bin/windows/arm64/contrib/*")),
      mac.binary = Sys.glob("bin/macosx/big-sur-arm64/contrib/*")
    )
    pattern <- c(source = "_.*[.]tar[.]gz$", win.binary = "_.*[.]zip$", mac.binary = "_.*[.]tgz$")
    for (type in names(dirs)) {
      for (dir in dirs[[type]]) {
        if (length(list.files(dir, pattern[[type]]))) {
          tools::update_PACKAGES(dir, type = type, latestOnly = FALSE)
        } else {
          message("No packages left in ", dir, "; writing an empty index.")
          index <- file.path(dir, "PACKAGES")
          writeLines(character(), index)
          close(gzfile(paste0(index, ".gz"), "w"))
          saveRDS(read.dcf(index), paste0(index, ".rds"), compress = "xz")
        }
      }
    }

_deploy-reminder:
    @printf '\nLocal repo updated.\nRun `just deploy` to push the changes to the server.\n\n'
