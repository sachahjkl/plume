package plumetool

// logo: plume's mark, drawn by the toolkit's paint package (the same bytes on every system). A quill: a long feather
// leaning to the right, its vane split twice where the barbs part, blue from the ink at its base to the sky at its tip,
// a shade on one side of the shaft, the shaft pale, the quill's point below it. Nothing is cut out and nothing is
// outlined: the mark reads the same on a light and on a dark background. toolbox.write_logo writes assets/logo*.png,
// plume.ico and .project/image.png from logo_draw.

import "core:math"
import paint "gt:paint"
import toolbox "gt:toolbox"

LOGO_DIR       :: "assets"
LOGO_MASTER    :: 1024
LOGO_SIZES     :: [?]int{16, 32, 64, 128, 256}
LOGO_ICO       :: "assets/plume.ico"
LOGO_UNITS     :: 512.0
LOGO_DRAW_SIZE :: 512
LOGO_MARGIN    :: 12.0

// The lean of the feather, in turns (clockwise).
LEAN :: 38.0 / 360

VANE_TIP  :: 0x9fd8ff
VANE_MID  :: 0x4f95ee
VANE_BASE :: 0x2a4fb8
SHADE     :: 0x10235e
SHAFT     :: 0xf4efe2
NIB       :: 0x1b2440

@(private = "file")
Point :: struct {
	at:    [2]f32,
	sharp: bool,
}

// The vane in the feather's own frame: the shaft on x = 0, the tip up at y = -236, the vane's base at y = 150. Its left
// side is the wider; two notches where the barbs part.
@(private = "file")
vane :: proc() -> []Point {
	@(static) points := [?]Point{
		{{0, -236}, true},             // the tip
		{{40, -190}, false},
		{{70, -110}, false},
		{{74, -40}, true},             // a notch on the right
		{{48, -30}, true},
		{{80, 10}, false},
		{{76, 90}, false},
		{{30, 150}, false},
		{{4, 168}, true},              // the base, at the shaft
		{{-36, 150}, false},
		{{-86, 80}, false},
		{{-92, -10}, true},            // a notch on the left
		{{-62, -36}, true},
		{{-86, -80}, false},
		{{-62, -170}, false},
	}
	return points[:]
}

@(private = "file")
outline_path :: proc(p: ^paint.Path, points: []Point) {
	n := len(points)
	paint.move_to(p, points[0].at.x, points[0].at.y)
	for i := 1; i <= n; {
		q := points[i % n]
		if q.sharp {
			paint.line_to(p, q.at.x, q.at.y)
			i += 1
			continue
		}
		next := points[(i + 1) % n]
		if next.sharp {
			paint.quad_to(p, q.at.x, q.at.y, next.at.x, next.at.y)
			i += 2
		} else {
			mid := (q.at + next.at) * 0.5
			paint.quad_to(p, q.at.x, q.at.y, mid.x, mid.y)
			i += 1
		}
	}
	paint.close(p)
}

// The picture "pixels" wide, with the detail it keeps once shrunk to "size" (small sizes drop the notches' shade).
logo_draw :: proc(pixels, size: int) -> paint.Canvas {
	small := size <= 24
	c := paint.canvas_make(pixels, pixels)
	k := f32(pixels) / LOGO_UNITS
	lean := paint.rotate_at(paint.IDENTITY, LEAN, 0, 0)
	place :: proc(m: paint.Matrix, p: [2]f32) -> [2]f32 { return paint.apply(m, p) }
	// as large as the square holds
	lo, hi := [2]f32{max(f32), max(f32)}, [2]f32{min(f32), min(f32)}
	grow :: proc(lo, hi: ^[2]f32, p: [2]f32, r: f32 = 0) {
		lo^ = {min(lo.x, p.x - r), min(lo.y, p.y - r)}
		hi^ = {max(hi.x, p.x + r), max(hi.y, p.y + r)}
	}
	for p in vane() { grow(&lo, &hi, place(lean, p.at)) }
	grow(&lo, &hi, place(lean, {0, 250}), 10)
	fit := (LOGO_UNITS - 2 * LOGO_MARGIN) / max(hi.x - lo.x, hi.y - lo.y)
	centre := (lo + hi) * 0.5
	c.transform = paint.scale(paint.IDENTITY, k, k)
	c.transform = paint.translate(c.transform, LOGO_UNITS / 2, LOGO_UNITS / 2)
	c.transform = paint.scale(c.transform, fit, fit)
	c.transform = paint.translate(c.transform, -centre.x, -centre.y)

	// the quill below the vane, to its point
	nib: paint.Path
	defer paint.path_destroy(&nib)
	paint.polygon(&nib, {{-9, 150}, {9, 150}, {4, 236}, {0, 252}, {-4, 236}})
	paint.path_transform(&nib, lean)
	paint.fill(&c, nib, paint.solid(paint.hex(NIB)))

	// the vane, from the ink to the sky
	v: paint.Path
	defer paint.path_destroy(&v)
	outline_path(&v, vane())
	paint.path_transform(&v, lean)
	face := paint.linear(place(lean, {0, -236}), place(lean, {0, 168}), {}, {})
	paint.set_stops(&face, {{0, paint.hex(VANE_TIP)}, {0.45, paint.hex(VANE_MID)}, {1, paint.hex(VANE_BASE)}})
	paint.fill(&c, v, face)

	// the shade right of the shaft, fading outward
	paint.set_clip(&c, v)
	half: paint.Path
	defer paint.path_destroy(&half)
	paint.polygon(&half, {{0, -300}, {200, -300}, {200, 300}, {0, 300}})
	paint.path_transform(&half, lean)
	paint.fill(&c, half, paint.linear(place(lean, {0, 0}), place(lean, {90, 0}), paint.hex(SHADE, small ? 60 : 90), paint.hex(SHADE, 10)))
	paint.reset_clip(&c)

	// the shaft, from the quill to near the tip, thinning
	shaft: paint.Path
	defer paint.path_destroy(&shaft)
	w: f32 = small ? 14 : 9
	paint.polygon(&shaft, {{-w / 2, 160}, {w / 2, 160}, {1, -200}, {-1, -200}})
	paint.path_transform(&shaft, lean)
	paint.fill(&c, shaft, paint.solid(paint.hex(SHAFT, 235)))
	_ = math.PI
	return c
}

logo :: proc() -> toolbox.Logo {
	@(static) sizes := LOGO_SIZES
	return {
		draw = proc(pixels, size: int, _: rawptr) -> paint.Canvas { return logo_draw(pixels, size) },
		draw_size = LOGO_DRAW_SIZE,
		dir = LOGO_DIR, master = LOGO_MASTER, sizes = sizes[:], ico = LOGO_ICO, project_image = true,
	}
}
