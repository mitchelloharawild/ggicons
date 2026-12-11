# Builds the grob for a whole geom_icon() layer, one row per element of the vectors below
# (also used with length-1 vectors for a single icon).
# Each row's icon is drawn from its cached local geometry (still curves, not yet flattened)
# with as few pathGrob() calls as the icons' fill rules require, typically just one per layer.
#
# size is in an absolute unit, but this runs before the real panel viewport exists,
# so converting to npc here isn't safe. That conversion is deferred to a lazy "iconpath"
# grob, resolved once real drawing starts - which is also where curves get flattened to a
# polyline, since the resolution that needs depends on the real output device (see
# makeContent.iconpath() below).
icon_grob <- function(path, x, y, size, colour, fill, alpha, angle,
                       size.unit = "mm", offset_x = 0, offset_y = 0, auto_fit = NULL) {
  # path is a plain character vector of SVG file paths, already resolved from the icon aesthetic.
  n <- max(
    length(path), length(x), length(y), length(size),
    length(colour), length(fill), length(alpha), length(angle),
    length(offset_x), length(offset_y)
  )
  path <- rep_len(path, n)
  x <- rep_len(x, n)
  y <- rep_len(y, n)
  size <- rep_len(size, n)
  angle <- rep_len(angle, n)
  offset_x <- rep_len(offset_x, n)
  offset_y <- rep_len(offset_y, n)

  colour <- rep_len(colour, n)
  fill <- rep_len(fill, n)
  fill_colour <- ifelse(is.na(fill), colour, fill)
  fill_colour <- rep_len(scales::alpha(fill_colour, alpha), n)

  geoms <- lapply(path, get_icon_geometry)
  # A NA size is normally an invalid row (nothing to draw), but under auto_fit it's a
  # not-yet-resolved "auto" size instead - keep it in, makeContent.iconpath() resolves it later.
  valid <- !is.na(path) & !is.na(x) & !is.na(y) & (!is.na(size) | !is.null(auto_fit)) &
    !vapply(geoms, is.null, logical(1))
  if (!any(valid)) {
    return(grid::nullGrob())
  }

  vpath <- path[valid]
  vx <- x[valid]
  vy <- y[valid]
  vsize <- size[valid]
  vangle <- angle[valid]
  voffset_x <- offset_x[valid]
  voffset_y <- offset_y[valid]
  vfill <- fill_colour[valid]
  vgeoms <- geoms[valid]

  # rule applies per pathGrob() call, so icons with different fill rules need separate calls; usually just one.
  rules <- vapply(vgeoms, `[[`, character(1), "rule")
  shape_grobs <- lapply(split(seq_along(vgeoms), rules), function(idx) {
    iconpath_grob(
      path = vpath[idx], angle = vangle[idx],
      pos_x = vx[idx], pos_y = vy[idx],
      offset_x = voffset_x[idx], offset_y = voffset_y[idx],
      size = vsize[idx], size.unit = size.unit,
      rule = vgeoms[[idx[[1]]]]$rule,
      gp = grid::gpar(fill = vfill[idx], col = NA),
      auto_fit = auto_fit
    )
  })

  ggname("geom_icon", grid::gTree(children = do.call(grid::gList, shape_grobs)))
}

# Defers icon sizing (and, since it depends on the resolved size, curve flattening) to draw
# time: `path`/`angle` identify each instance's still-curved local geometry, resolved into a
# single pathGrob once the real viewport (and output device) exist.
iconpath_grob <- function(path, angle, pos_x, pos_y, size, size.unit,
                           rule, gp, offset_x = 0, offset_y = 0, auto_fit = NULL) {
  grid::gTree(
    path = path, angle = angle, pos_x = pos_x, pos_y = pos_y,
    offset_x = offset_x, offset_y = offset_y,
    size = size, size.unit = size.unit, auto_fit = auto_fit,
    rule = rule, gp = gp, cl = "iconpath"
  )
}

# The device's pixel density, used to decide how finely to flatten an icon's curves (see
# bezier_n_points()) so smoothness matches the actual output resolution instead of a fixed,
# size-independent guess. Falls back to a plausible screen density if no device is open yet,
# or if the current device doesn't report a sensible physical size (e.g. a metafile device).
device_dpi <- function() {
  if (is.null(grDevices::dev.list())) {
    return(96)
  }
  size_in <- grDevices::dev.size("in")
  size_px <- tryCatch(grDevices::dev.size("px"), error = function(e) NA_real_)
  if (any(!is.finite(size_in)) || any(size_in <= 0) ||
    any(!is.finite(size_px)) || any(size_px <= 0)) {
    return(96)
  }
  mean(size_px / size_in)
}

#' @exportS3Method grid::makeContent
makeContent.iconpath <- function(x) {
  size <- x$size
  if (!is.null(x$auto_fit) && anyNA(size)) {
    af <- x$auto_fit
    avail_w <- grid::convertWidth(grid::unit(af$avail_w_npc, "npc"), x$size.unit, valueOnly = TRUE)
    avail_h <- grid::convertHeight(grid::unit(af$avail_h_npc, "npc"), x$size.unit, valueOnly = TRUE)
    auto_size <- min(avail_w / af$grid_w_units, avail_h / af$grid_h_units)
    size <- ifelse(is.na(size), auto_size, size)
  }
  # Convert size separately per axis so icons keep their proportions regardless of panel aspect ratio.
  size_npc_x <- grid::convertWidth(grid::unit(size, x$size.unit), "npc", valueOnly = TRUE)
  size_npc_y <- grid::convertHeight(grid::unit(size, x$size.unit), "npc", valueOnly = TRUE)
  # Icons render at the same physical size on both axes (see above), so a single absolute
  # size-in-pixels figure is enough to decide curve resolution for both.
  size_in <- grid::convertWidth(grid::unit(size, x$size.unit), "in", valueOnly = TRUE)
  px_per_unit <- size_in * device_dpi()

  n <- length(x$path)
  # Rotating and flattening is identical for any two rows drawing the same icon at the same
  # angle and (rounded) pixel size, which is the common case (a layer-wide constant size and
  # angle=0); cache within this single draw so repeats aren't recomputed.
  cache <- new.env(parent = emptyenv())
  flat <- vector("list", n)
  for (i in seq_len(n)) {
    key <- paste(x$path[[i]], x$angle[[i]], round(px_per_unit[[i]], 1), sep = "|")
    cached <- cache[[key]]
    if (is.null(cached)) {
      subpaths <- get_icon_geometry(x$path[[i]])$subpaths
      a <- x$angle[[i]]
      if (a != 0) {
        rad <- a * pi / 180
        subpaths <- rotate_subpaths(subpaths, cos(rad), sin(rad))
      }
      cached <- flatten_subpaths(subpaths, px_per_unit[[i]])
      cache[[key]] <- cached
    }
    flat[[i]] <- cached
  }

  id.lengths <- unlist(lapply(flat, `[[`, "id.lengths"))
  pathId.lengths <- vapply(flat, function(f) sum(f$id.lengths), integer(1))
  local_x <- unlist(lapply(flat, `[[`, "x"))
  local_y <- unlist(lapply(flat, `[[`, "y"))

  pos_x <- rep(x$pos_x, pathId.lengths)
  pos_y <- rep(x$pos_y, pathId.lengths)
  offset_x <- rep(x$offset_x, pathId.lengths)
  offset_y <- rep(x$offset_y, pathId.lengths)
  size_npc_x <- rep(size_npc_x, pathId.lengths)
  size_npc_y <- rep(size_npc_y, pathId.lengths)

  path <- grid::pathGrob(
    pos_x + offset_x * size_npc_x + local_x * size_npc_x,
    pos_y + offset_y * size_npc_y + local_y * size_npc_y,
    id.lengths = id.lengths,
    pathId.lengths = pathId.lengths,
    rule = x$rule,
    default.units = "npc",
    gp = x$gp
  )
  grid::setChildren(x, grid::gList(path))
}
