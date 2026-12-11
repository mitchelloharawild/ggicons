# Cubic Bezier helpers shared by icon geometry building (exact bounding boxes) and icon
# drawing (adaptive flattening to a polyline at render time).

# Exact min/max that a single cubic Bezier axis reaches over t in [0, 1], found by solving
# for the roots of its derivative (a quadratic) rather than sampling - needed so an icon's
# normalisation bounding box isn't underestimated when a curve bulges past its endpoints.
cubic_extent_1d <- function(p0, p1, p2, p3) {
  vals <- c(p0, p3)

  a <- -p0 + 3 * p1 - 3 * p2 + p3
  b <- 2 * (p0 - 2 * p1 + p2)
  c <- p1 - p0

  roots <- if (abs(a) < 1e-9) {
    if (abs(b) < 1e-9) numeric(0) else -c / b
  } else {
    disc <- b^2 - 4 * a * c
    if (disc < 0) numeric(0) else (-b + c(1, -1) * sqrt(disc)) / (2 * a)
  }
  roots <- roots[roots > 0 & roots < 1]

  for (t in roots) {
    mt <- 1 - t
    vals <- c(vals, mt^3 * p0 + 3 * mt^2 * t * p1 + 3 * mt * t^2 * p2 + t^3 * p3)
  }
  range(vals)
}

# Rotates every anchor/control point of a set of (unflattened) subpaths about the origin.
# Safe to apply before flattening since affine transforms commute with Bezier evaluation:
# rotating control points and then flattening gives the same result as flattening then
# rotating the resulting polyline.
rotate_subpaths <- function(subpaths, cosA, sinA) {
  rot_x <- function(x, y) x * cosA - y * sinA
  rot_y <- function(x, y) x * sinA + y * cosA

  lapply(subpaths, function(sp) {
    segs <- lapply(sp$segs, function(seg) {
      if (seg$type == "L") {
        list(type = "L", x = rot_x(seg$x, seg$y), y = rot_y(seg$x, seg$y))
      } else {
        list(
          type = "C",
          x1 = rot_x(seg$x1, seg$y1), y1 = rot_y(seg$x1, seg$y1),
          x2 = rot_x(seg$x2, seg$y2), y2 = rot_y(seg$x2, seg$y2),
          x = rot_x(seg$x, seg$y), y = rot_y(seg$x, seg$y)
        )
      }
    })
    list(x0 = rot_x(sp$x0, sp$y0), y0 = rot_y(sp$x0, sp$y0), segs = segs)
  })
}

# How many straight segments to flatten one cubic Bezier into, given how many device pixels
# it will actually span when drawn (px_per_unit = rendered size in pixels of one local
# coordinate unit). Aims for roughly one segment per `target_px` of on-screen control-polygon
# length - the standard flatness heuristic - so smoothness scales with the real output
# resolution instead of a fixed, size-independent guess.
bezier_n_points <- function(x0, y0, x1, y1, x2, y2, x3, y3, px_per_unit,
                             target_px = 1.5, min_n = 4L, max_n = 64L) {
  poly_len <- sqrt((x1 - x0)^2 + (y1 - y0)^2) +
    sqrt((x2 - x1)^2 + (y2 - y1)^2) +
    sqrt((x3 - x2)^2 + (y3 - y2)^2)
  n <- ceiling(poly_len * px_per_unit / target_px)
  as.integer(max(min_n, min(max_n, n)))
}

# Flattens one subpath (anchors + line/curve segments) into a single polyline, subdividing
# each curve to a resolution appropriate for px_per_unit (see bezier_n_points()).
flatten_subpath <- function(sp, px_per_unit) {
  xs <- list(sp$x0)
  ys <- list(sp$y0)
  px <- sp$x0
  py <- sp$y0

  for (seg in sp$segs) {
    if (seg$type == "L") {
      xs[[length(xs) + 1]] <- seg$x
      ys[[length(ys) + 1]] <- seg$y
      px <- seg$x
      py <- seg$y
    } else {
      n <- bezier_n_points(px, py, seg$x1, seg$y1, seg$x2, seg$y2, seg$x, seg$y, px_per_unit)
      t <- seq_len(n) / n
      mt <- 1 - t
      xs[[length(xs) + 1]] <- mt^3 * px + 3 * mt^2 * t * seg$x1 + 3 * mt * t^2 * seg$x2 + t^3 * seg$x
      ys[[length(ys) + 1]] <- mt^3 * py + 3 * mt^2 * t * seg$y1 + 3 * mt * t^2 * seg$y2 + t^3 * seg$y
      px <- seg$x
      py <- seg$y
    }
  }

  list(x = unlist(xs), y = unlist(ys))
}

# Flattens every subpath of one icon instance, returning the concatenated points plus each
# subpath's point count (id.lengths), which pathGrob() needs to tell separate fill loops
# (e.g. an icon's outer ring and its hole) apart.
flatten_subpaths <- function(subpaths, px_per_unit) {
  flattened <- lapply(subpaths, flatten_subpath, px_per_unit = px_per_unit)
  list(
    x = unlist(lapply(flattened, `[[`, "x")),
    y = unlist(lapply(flattened, `[[`, "y")),
    id.lengths = vapply(flattened, function(f) length(f$x), integer(1))
  )
}
