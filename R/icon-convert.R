# Caches SVG-to-path-data conversion per icon path, so each distinct icon is parsed once, not once per row.
icon_convert_cache <- new.env(parent = emptyenv())

get_icon_converted <- function(path) {
  if (is.na(path)) {
    return(NULL)
  }

  cached <- icon_convert_cache[[path]]
  if (!is.null(cached)) {
    return(cached)
  }

  converted <- build_icon_converted(path)
  icon_convert_cache[[path]] <- converted
  converted
}

build_icon_converted <- function(path) {
  # A missing file is a real configuration mistake (a bad path from the caller), so it's
  # reported loudly rather than silently dropped.
  if (!file.exists(path)) {
    cli::cli_abort("Can't find the icon's SVG file at {.file {path}}.")
  }

  # Normalise arbitrary SVG (groups, transforms, arcs, gradients, ...) into a flat set of
  # <path> elements using only absolute M/L/C/Z commands, so parse_svg_paths() doesn't need
  # to handle the full SVG grammar. Curves are kept as cubic Beziers here, not flattened to
  # a fixed polygon - that happens later, adaptively, once the render size is known.
  tmp <- tempfile(fileext = ".svg")
  on.exit(unlink(tmp))

  # Anything past this point depends on rsvg's and our own parser's assumptions about SVG
  # content actually holding (e.g. a path command outside the M/L/C/Z set rsvg_svg() is
  # expected to normalise everything to). One malformed or unusual icon shouldn't take
  # down a whole plot, so failures here are downgraded to a warning and a skipped icon by
  # build_icon_geometry(), the same as an icon with no fillable path data.
  tryCatch(
    {
      rsvg::rsvg_svg(path, tmp)
      parse_svg_paths(tmp)
    },
    error = function(e) {
      cli::cli_warn(c(
        "Icon at {.file {path}} couldn't be read as SVG path data.",
        "i" = "The icon will be skipped.",
        "x" = conditionMessage(e)
      ))
      NULL
    }
  )
}

# Reads every <path> element of a (rsvg-normalised) SVG file into a list of shapes, each a
# fill rule plus a list of subpaths. A subpath is a starting point ($x0, $y0) plus a list of
# segments, each either a straight line (type "L", one endpoint) or a cubic Bezier (type "C",
# two control points and an endpoint), all in the SVG's own (y-down) coordinate system.
parse_svg_paths <- function(svg_file) {
  doc <- xml2::read_xml(svg_file)
  xml2::xml_ns_strip(doc)
  path_nodes <- xml2::xml_find_all(doc, ".//path")

  lapply(path_nodes, function(node) {
    d <- xml2::xml_attr(node, "d")
    rule <- xml2::xml_attr(node, "fill-rule")
    # SVG's fill-rule vocabulary ("nonzero"/"evenodd") isn't grid's pathGrob(rule=)
    # vocabulary ("winding"/"evenodd"); translate here so downstream code only deals
    # with grid's names.
    rule <- if (is.na(rule) || rule == "nonzero") "winding" else rule
    list(rule = rule, subpaths = parse_path_d(d))
  })
}

# A minimal parser for the restricted subset of SVG path data rsvg_svg() emits: absolute
# moveto (M), lineto (L) and cubic Bezier (C) commands, and closepath (Z). Mirrors the
# command handling grImport2:::parsePathData() uses for the same normalised dialect, but
# keeps curves as control points instead of flattening them into a polyline immediately.
parse_path_d <- function(d) {
  pieces <- strsplit(trimws(d %||% ""), "\\s+")[[1]]
  pieces <- pieces[nzchar(pieces)]
  n <- length(pieces)

  subpaths <- list()
  cur <- NULL
  start <- c(NA_real_, NA_real_)
  pos <- c(NA_real_, NA_real_)
  i <- 1L

  while (i <= n) {
    command <- pieces[[i]]
    if (command == "M") {
      if (!is.null(cur) && length(cur$segs) > 0) {
        subpaths[[length(subpaths) + 1]] <- cur
      }
      xy <- as.numeric(pieces[i + 1:2])
      cur <- list(x0 = xy[1], y0 = xy[2], segs = list())
      start <- pos <- xy
      i <- i + 3L
    } else if (command == "L") {
      xy <- as.numeric(pieces[i + 1:2])
      cur$segs[[length(cur$segs) + 1]] <- list(type = "L", x = xy[1], y = xy[2])
      pos <- xy
      i <- i + 3L
    } else if (command == "C") {
      xy <- as.numeric(pieces[i + 1:6])
      cur$segs[[length(cur$segs) + 1]] <- list(
        type = "C", x1 = xy[1], y1 = xy[2], x2 = xy[3], y2 = xy[4], x = xy[5], y = xy[6]
      )
      pos <- xy[5:6]
      i <- i + 7L
    } else if (command == "Z") {
      if (!isTRUE(all.equal(pos, start))) {
        cur$segs[[length(cur$segs) + 1]] <- list(type = "L", x = start[1], y = start[2])
      }
      pos <- start
      i <- i + 1L
    } else {
      cli::cli_abort("Unsupported SVG path command {.val {command}}.")
    }
  }
  if (!is.null(cur) && length(cur$segs) > 0) {
    subpaths[[length(subpaths) + 1]] <- cur
  }

  subpaths
}
