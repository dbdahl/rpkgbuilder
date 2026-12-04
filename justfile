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

# Delete the binaries for an R version, such as 4.5, on every platform.
remove-r-version r_version: && _deploy-reminder
    rm -rf bin/*/contrib/{{r_version}} bin/*/*/contrib/{{r_version}}

# Delete every version of a package, source and binaries, and its runs on
# GitHub Actions, whose logs and artifacts can hold its code. Its runs are
# those whose titles start with PACKAGE_ or check PACKAGE_.
remove package: && _deploy-reminder
    #!/usr/bin/env bash
    set -euo pipefail
    package={{quote(package)}}
    if [[ ! $package =~ ^[[:alpha:]][[:alnum:].]*$ ]]; then
      echo "not a package name: $package" >&2
      exit 1
    fi
    runs=$(gh run list --repo dbdahl/rpkgbuilder --limit 1000 --json databaseId,displayTitle \
      --jq ".[] | select(.displayTitle | startswith(\"${package}_\") or startswith(\"check ${package}_\")) | .databaseId")
    for run in $runs; do
      gh api --silent -X DELETE "repos/dbdahl/rpkgbuilder/actions/runs/$run"
    done
    echo "Deleted $(wc -w <<< "$runs") GitHub Actions runs of $package."
    Rscript cranlike.R remove "$package"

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

windows: (_binaries "windows")

macos: (_binaries "macosx")

_binaries os:
    #!/usr/bin/env Rscript
    paths <- list.files("bin/{{os}}", "^PACKAGES$", recursive = TRUE, full.names = TRUE)
    paths <- grep("/contrib/[0-9]+[.][0-9]+/PACKAGES$", paths, value = TRUE)
    rows <- lapply(paths, function(path) {
      x <- read.dcf(path)
      if (!nrow(x)) {
        return(NULL)
      }
      data.frame(
        Platform = sub("^bin/(.*)/contrib/.*", "\\1", path),
        R = sub(".*/contrib/([^/]+)/PACKAGES$", "\\1", path),
        Package = x[, "Package"],
        Version = x[, "Version"],
        row.names = NULL,
        check.names = FALSE
      )
    })
    out <- do.call(rbind, rows)
    if (is.null(out)) {
      quit(save = "no")
    }
    o <- order(out$Platform, out$R, out$Package)
    write.table(out[o, , drop = FALSE], row.names = FALSE, col.names = TRUE, quote = FALSE)

_deploy-reminder:
    @printf '\nLocal repo updated.\nRun `just deploy` to push the changes to the server.\n\n'
