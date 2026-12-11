# Caches each icon's normalised path geometry: local (still-curved) subpaths and a fill
# rule, in a coordinate system centred on and scaled to the icon's own bounding box.
# Runs once per unique icon and caches it, instead of recomputing per row. Curves are kept
# as cubic Beziers rather than flattened here - that only happens at draw time, once the
# real render resolution is known (see icon-bezier.R and makeContent.iconpath()).
icon_geometry_cache <- new.env(parent = emptyenv())

get_icon_geometry <- function(path) {
  if (is.na(path)) {
    return(NULL)
  }

  cached <- icon_geometry_cache[[path]]
  if (!is.null(cached)) {
    return(cached)
  }

  geom <- build_icon_geometry(path)
  icon_geometry_cache[[path]] <- geom
  geom
}

build_icon_geometry <- function(path) {
  shapes <- get_icon_converted(path)
  # NULL here means build_icon_converted() already warned (a parse failure, not merely an
  # icon with nothing fillable); don't warn a second time.
  if (is.null(shapes)) {
    return(NULL)
  }

  shapes <- Filter(function(s) length(s$subpaths) > 0, shapes)
  if (length(shapes) == 0) {
    cli::cli_warn(c(
      "Icon at {.file {path}} has no fillable path data.",
      "i" = "Only SVG {.code <path>} elements are supported; the icon will be skipped."
    ))
    return(NULL)
  }

  rules <- unique(vapply(shapes, `[[`, character(1), "rule"))
  if (length(rules) > 1) {
    cli::cli_warn(c(
      "Icon at {.file {path}} mixes multiple path fill rules.",
      "i" = "ggicons can only draw a single icon shape with one fill rule; the icon will be skipped."
    ))
    return(NULL)
  }

  bbox <- icon_bbox(shapes)
  scale <- max(bbox$xr[2] - bbox$xr[1], bbox$yr[2] - bbox$yr[1])
  x_mid <- mean(bbox$xr)
  y_mid <- mean(bbox$yr)

  norm_x <- function(x) (x - x_mid) / scale
  # Flips SVG's y-down coordinates into grid's y-up convention.
  norm_y <- function(y) (y_mid - y) / scale

  subpaths <- list()
  for (shape in shapes) {
    for (sp in shape$subpaths) {
      segs <- lapply(sp$segs, function(seg) {
        if (seg$type == "L") {
          list(type = "L", x = norm_x(seg$x), y = norm_y(seg$y))
        } else {
          list(
            type = "C",
            x1 = norm_x(seg$x1), y1 = norm_y(seg$y1),
            x2 = norm_x(seg$x2), y2 = norm_y(seg$y2),
            x = norm_x(seg$x), y = norm_y(seg$y)
          )
        }
      })
      subpaths[[length(subpaths) + 1]] <- list(x0 = norm_x(sp$x0), y0 = norm_y(sp$y0), segs = segs)
    }
  }

  list(subpaths = subpaths, rule = rules)
}

# The exact bounding box of every shape's subpaths, in raw (un-normalised) SVG coordinates.
# Curves can bulge past their endpoints, so their extremes (not just the endpoints) are
# included via cubic_extent_1d() - using only anchor points would under-scale icons whose
# curves reach further than their line segments do (e.g. a circle).
icon_bbox <- function(shapes) {
  xs <- list()
  ys <- list()

  for (shape in shapes) {
    for (sp in shape$subpaths) {
      px <- sp$x0
      py <- sp$y0
      xs[[length(xs) + 1]] <- px
      ys[[length(ys) + 1]] <- py

      for (seg in sp$segs) {
        if (seg$type == "L") {
          xs[[length(xs) + 1]] <- seg$x
          ys[[length(ys) + 1]] <- seg$y
        } else {
          xs[[length(xs) + 1]] <- cubic_extent_1d(px, seg$x1, seg$x2, seg$x)
          ys[[length(ys) + 1]] <- cubic_extent_1d(py, seg$y1, seg$y2, seg$y)
        }
        px <- seg$x
        py <- seg$y
      }
    }
  }

  list(xr = range(unlist(xs)), yr = range(unlist(ys)))
}
