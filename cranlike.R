#!/usr/bin/env Rscript

# Maintain this CRAN-like repository with base R alone. Run it from the
# repository's top directory:
#
#   Rscript cranlike.R insert FILE...   add package files
#   Rscript cranlike.R import DIR...    add the binaries in downloaded builds
#   Rscript cranlike.R remove PACKAGE   delete every version of a package
#   Rscript cranlike.R index            rewrite every index
#
# An inserted file becomes its package's current version in its directory,
# and any other version there moves to Archive/PACKAGE.

fail <- function(...) {
  message("error: ", ...)
  quit(save = "no", status = 1L, runLast = FALSE)
}

extensions <- c(source = ".tar.gz", win.binary = ".zip", mac.binary = ".tgz")

# Where a binary goes, by the platform in its Built field. The builds on
# GitHub ask the R that built the binary instead, with contrib.url(), so this
# is only for binaries inserted by hand.
binary_dirs <- c(
  "x86_64-w64-mingw32" = "bin/windows/contrib",
  "aarch64-w64-mingw32" = "bin/windows/arm64/contrib",
  "x86_64-apple-darwin20" = "bin/macosx/big-sur-x86_64/contrib",
  "aarch64-apple-darwin20" = "bin/macosx/big-sur-arm64/contrib",
  "aarch64-apple-darwin23" = "bin/macosx/sonoma-arm64/contrib"
)

index_type <- function(dir) {
  if (identical(dir, "src/contrib")) {
    "source"
  } else if (startsWith(dir, "bin/windows/")) {
    "win.binary"
  } else if (startsWith(dir, "bin/macosx/")) {
    "mac.binary"
  } else {
    fail("not a repository directory: ", dir)
  }
}

package_name <- function(file) {
  sub("_.*", "", basename(file))
}

# Files of the given package with the given extension.
package_files <- function(files, package, extension) {
  files[startsWith(files, paste0(package, "_")) & endsWith(files, extension)]
}

built_field <- function(file) {
  description <- file.path(package_name(file), "DESCRIPTION")
  exdir <- tempfile()
  on.exit(unlink(exdir, recursive = TRUE))
  if (endsWith(file, ".zip")) {
    utils::unzip(file, files = description, exdir = exdir)
  } else {
    utils::untar(file, files = description, exdir = exdir)
  }
  path <- file.path(exdir, description)
  if (!file.exists(path)) {
    fail("no ", description, " in ", file)
  }
  read.dcf(path, fields = "Built")[1L, 1L]
}

default_dir <- function(file) {
  if (endsWith(file, extensions[["source"]])) {
    return("src/contrib")
  }
  built <- built_field(file)
  if (is.na(built)) {
    fail(file, " has no Built field, so it isn't a binary package")
  }
  fields <- strsplit(built, "; ", fixed = TRUE)[[1L]]
  r_version <- sub("^R ([0-9]+[.][0-9]+).*", "\\1", fields[[1L]])
  dir <- binary_dirs[fields[[2L]]]
  if (is.na(dir)) {
    fail("no directory for binaries built for ", fields[[2L]], ": ", file)
  }
  file.path(dir, r_version)
}

# tools::write_PACKAGES() leaves the old index of a directory with no
# packages in place, so write an empty one there.
write_index <- function(dir) {
  type <- index_type(dir)
  if (any(endsWith(list.files(dir), extensions[[type]]))) {
    tools::write_PACKAGES(dir, type = type, latestOnly = FALSE, addFiles = FALSE)
  } else {
    index <- file.path(dir, "PACKAGES")
    writeLines(character(), index)
    close(gzfile(paste0(index, ".gz"), "w"))
    saveRDS(read.dcf(index), paste0(index, ".rds"), compress = "xz")
  }
}

contrib_dirs <- function() {
  bin <- list.dirs("bin", recursive = TRUE)
  c(
    if (dir.exists("src/contrib")) "src/contrib",
    sort(grep("/contrib/[0-9]+[.][0-9]+$", bin, value = TRUE))
  )
}

insert <- function(file, dir = default_dir(file)) {
  if (!file.exists(file)) {
    fail(file, " not found")
  }
  name <- basename(file)
  package <- package_name(file)
  extension <- extensions[[index_type(dir)]]
  if (!endsWith(name, extension)) {
    fail(name, " doesn't belong in ", dir)
  }
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  others <- setdiff(package_files(list.files(dir), package, extension), name)
  if (length(others)) {
    archive <- file.path(dir, "Archive", package)
    dir.create(archive, recursive = TRUE, showWarnings = FALSE)
    if (!all(file.rename(file.path(dir, others), file.path(archive, others)))) {
      fail("could not archive ", paste(others, collapse = ", "))
    }
  }
  target <- file.path(dir, name)
  same <- file.exists(target) &&
    identical(normalizePath(file), normalizePath(target))
  if (!same && !file.copy(file, target, overwrite = TRUE)) {
    fail("could not copy ", file, " to ", dir)
  }
  write_index(dir)
  message(name, " -> ", dir)
}

# A downloaded build holds its binary at the path where it belongs, such as
# bin/macosx/sonoma-arm64/contrib/4.6/salso_0.3.72.tgz.
import <- function(root) {
  files <- list.files(root, recursive = TRUE)
  pattern <- "(^|/)(bin/[^/]+(/[^/]+)?/contrib/[0-9]+[.][0-9]+)/([^/]+[.](zip|tgz))$"
  matches <- regmatches(files, regexec(pattern, files))
  found <- lengths(matches) > 0L
  if (!any(found)) {
    fail("no binary packages in ", root)
  }
  for (i in which(found)) {
    insert(file.path(root, files[[i]]), matches[[i]][[3L]])
  }
}

remove <- function(package) {
  if (!grepl("^[[:alpha:]][[:alnum:].]*$", package)) {
    fail("not a package name: ", package)
  }
  for (dir in contrib_dirs()) {
    files <- package_files(list.files(dir), package, extensions[[index_type(dir)]])
    unlink(file.path(dir, files))
    unlink(file.path(dir, "Archive", package), recursive = TRUE)
    write_index(dir)
  }
}

args <- commandArgs(trailingOnly = TRUE)
command <- if (length(args)) args[[1L]] else ""
operands <- args[-1L]
if (command %in% c("insert", "import", "remove") && !length(operands)) {
  fail("'", command, "' needs at least one operand")
}
switch(
  command,
  insert = for (file in operands) insert(file),
  import = for (root in operands) import(root),
  remove = for (package in operands) remove(package),
  index = for (dir in contrib_dirs()) write_index(dir),
  fail("usage: Rscript cranlike.R insert FILE... | import DIR... | remove PACKAGE... | index")
)
