# Draws the ggicons hex sticker. Run from the package root.

out_file <- "hex/ggicons.svg"

# ---- Canvas and palette (the ggplot2 sticker's frame) ------------------------

W <- 520; H <- 600
CX <- 260; CY <- 300; R <- 292

# The frame follows ggplot2's own sticker: a #424242 band (20.7/520 of the
# width), a #F2F2F2 panel, white grid lines every 111.5px and a #424242 name.
R_out <- R + 6; R_in <- R_out - 20

pal <- list(
  edge = "#424242", panel = "#f2f2f2", grid = "#ffffff",
  lo = "#56b1f7", hi = "#132b43", # scale_colour_continuous()'s default gradient
  gold = "#e6b35a"
)

# ---- SVG helpers -------------------------------------------------------------

fmt <- function(v) sub("\\.?0+$", "", sprintf("%.2f", v))
pts <- function(x, y) paste0(fmt(x), ",", fmt(y), collapse = " ")
hexagon <- function(r) {
  a <- seq(0, 300, by = 60) * pi / 180
  pts(CX + r * sin(a), CY - r * cos(a))
}
line <- function(x1, y1, x2, y2, col, width) {
  sprintf('<path d="M%s,%s L%s,%s" stroke="%s" stroke-width="%s"/>',
          fmt(x1), fmt(y1), fmt(x2), fmt(y2), col, fmt(width))
}
place <- function(content, x, y, s = 1, rot = 0) {
  sprintf('<g transform="translate(%s %s) rotate(%s) scale(%s)">%s</g>',
          fmt(x), fmt(y), fmt(rot), fmt(s), paste(content, collapse = ""))
}

# Distance from (x, y) to the nearest edge of the hexagon of radius r
hex_margin <- function(x, y, r) {
  dx <- abs(x - CX); dy <- abs(y - CY)
  r * sqrt(3) / 2 - pmax(dx, dx / 2 + dy * sqrt(3) / 2)
}

# ---- Icons, on a 24 x 24 box centred on the origin ---------------------------

star <- function(col) {
  a <- (0:9) * pi / 5
  r <- rep(c(12, 5), 5)
  sprintf('<path d="M%sZ" fill="%s" stroke="%s" stroke-width="1.6" stroke-linejoin="round"/>',
          pts(r * sin(a), -r * cos(a) + 1), col, col)
}
rocket <- function(body, fin, flame, window) paste0(
  sprintf('<path d="M-3.2,6 L0,13 L3.2,6Z" fill="%s"/>', flame),
  sprintf('<path d="M-4.6,-1 L-9.5,7.5 L-4.6,6Z M4.6,-1 L9.5,7.5 L4.6,6Z" fill="%s"/>', fin),
  sprintf('<path d="M0,-12.5 C5.5,-8.5 6.4,-1.5 5,6.5 L-5,6.5 C-6.4,-1.5 -5.5,-8.5 0,-12.5Z" fill="%s"/>', body),
  sprintf('<circle cy="-3" r="2.4" fill="%s"/>', window)
)

# ---- Wordmark: flat and centred, where ggplot2 puts its name -----------------

# In ggplot2.svg the name spans 343/520 of the width, baseline 424/600 down.
# 3.82 em: advance width of "ggicons" in Lexend Regular
word_width <- 343; word_base <- 424
wordmark <- sprintf(
  paste0('<text x="%s" y="%s" text-anchor="middle" font-family="Lexend, \'Helvetica Neue\', Arial, sans-serif" ',
         'font-weight="400" font-size="%s" textLength="%s" lengthAdjust="spacingAndGlyphs" fill="%s">ggicons</text>'),
  CX, word_base, fmt(word_width / 3.82), word_width, pal$edge
)
word_box <- c(x0 = CX - word_width / 2 - 6, x1 = CX + word_width / 2 + 6, y0 = 340, y1 = 448)

# ---- The flight: geom_line() + geom_point(), then geom_icon() ----------------

# A quadratic Bezier sweeping up from the left edge
p0 <- c(44, 318); p1 <- c(200, 320); p2 <- c(268, 234)
bezier <- function(t) {
  cbind((1 - t)^2 * p0[1] + 2 * (1 - t) * t * p1[1] + t^2 * p2[1],
        (1 - t)^2 * p0[2] + 2 * (1 - t) * t * p1[2] + t^2 * p2[2])
}

# Equal time steps under acceleration, so the gaps widen towards the rocket;
# the points grow and darken along the default continuous colour scale
n <- 8; k <- seq_len(n) / n
t <- k^1.6
xy <- bezier(t)
size <- 4.5 + (15 - 4.5) * k
colour <- grDevices::colorRampPalette(c(pal$lo, pal$hi))(n)
curve <- bezier(seq(t[1], 1, length.out = 60))

# The rocket flies on along the curve's final heading, its flame clear of the
# last point, and the whole of it inside the panel
s <- 4.8; reach <- 13.5 * s
heading <- atan2(p2[2] - p1[2], p2[1] - p1[1])
offset <- 13 * s + max(size) + 7
rx <- p2[1] + cos(heading) * offset; ry <- p2[2] + sin(heading) * offset
stopifnot(hex_margin(rx, ry, R_in) - reach > 6, ry + reach < word_box[["y0"]])

flight <- c(
  sprintf('<path d="M%s" fill="none" stroke="%s" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>',
          pts(curve[, 1], curve[, 2]), pal$edge),
  sprintf('<circle cx="%s" cy="%s" r="%s" fill="%s"/>', fmt(xy[, 1]), fmt(xy[, 2]), fmt(size), colour),
  place(rocket(pal$hi, pal$lo, pal$gold, pal$panel), rx, ry, s, heading * 180 / pi + 90)
)

# ---- Stars: a jittered grid, kept clear of everything else and each other ----

set.seed(3)
g <- expand.grid(x = seq(40, 480, 62), y = seq(40, 560, 62))
g$x <- g$x + runif(nrow(g), -22, 22); g$y <- g$y + runif(nrow(g), -22, 22)
g$s <- sample(c(.5, .65, .8, 1), nrow(g), replace = TRUE, prob = c(.35, .3, .2, .15))
g$rot <- runif(nrow(g), -18, 18)
g <- g[sample(nrow(g)), ]

avoid <- rbind(data.frame(x = curve[, 1], y = curve[, 2], r = 18),
               data.frame(x = xy[, 1], y = xy[, 2], r = size + 6),
               data.frame(x = rx, y = ry, r = reach + 8))
ok <- hex_margin(g$x, g$y, R_in) > 14 * g$s + 10 &
  !(g$x > word_box[["x0"]] & g$x < word_box[["x1"]] & g$y > word_box[["y0"]] & g$y < word_box[["y1"]])
for (i in seq_len(nrow(avoid))) {
  ok <- ok & sqrt((g$x - avoid$x[i])^2 + (g$y - avoid$y[i])^2) > avoid$r[i] + 14 * g$s + 10
}
g <- g[ok, ]
keep <- c()
for (i in seq_len(nrow(g))) {
  if (length(keep) >= 15) break
  d <- sqrt((g$x[keep] - g$x[i])^2 + (g$y[keep] - g$y[i])^2)
  if (all(d > 58)) keep <- c(keep, i)
}
g <- g[keep, ]
stars <- mapply(function(x, y, s, rot) place(star(pal$gold), x, y, s, rot), g$x, g$y, g$s, g$rot)

# ---- Sticker -------------------------------------------------------------------

grid <- c(line(CX + (-3:3) * 111.5, 0, CX + (-3:3) * 111.5, H, pal$grid, 2.5),
          line(0, CY - 45.7 + (-3:3) * 111.5, W, CY - 45.7 + (-3:3) * 111.5, pal$grid, 2.5))
body <- c(grid, stars, flight, wordmark)
svg <- paste0(
  sprintf('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %s %s" role="img" aria-label="ggicons hex sticker">', W, H),
  sprintf('<defs><clipPath id="hex"><polygon points="%s"/></clipPath></defs>', hexagon(R_in)),
  sprintf('<polygon points="%s" fill="%s"/>', hexagon(R_out), pal$edge),
  sprintf('<polygon points="%s" fill="%s"/>', hexagon(R_in), pal$panel),
  sprintf('<g clip-path="url(#hex)">%s</g></svg>', paste(body, collapse = ""))
)
writeLines(svg, out_file)
