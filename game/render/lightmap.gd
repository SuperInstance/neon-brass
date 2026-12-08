class_name LightMap
extends RefCounted
## CPU-baked light + occlusion texture for the street (#49), after the idea of Hollowcore's
## world lightmap (MIT, Kevin Ngo; no code copied): PX texels per tile, RGB = coloured light
## arriving at the ground (HDR, half float), A = openness (1 = open street, lower next to
## walls and building footprints). Sampled by the ground, city and mist shaders, so light
## pools, contact darkening and tinted mist cost one texture read each and no real lights.
##
## Static part (neon signs, street lamps, vents, city blocks) is baked once at match start;
## buildings and brass nodes are stamped on top whenever that set changes (compose()).

const PX := 2

var W := 64
var H := 64
var texture: ImageTexture
var _blocked := PackedByteArray()     # W*H, 1 = city block
var _lights: Array = []               # [Vector2 tile pos, Color, radius, energy]
var _light := PackedFloat32Array()    # static RGB per texel
var _open := PackedFloat32Array()     # static openness per texel
var _img: Image
## Baked moon shadows: ground offset toward the light per unit of height, and the roof
## height of each blocked tile (W*H). Zero offset = no baked shadows.
var sun_offset := Vector2.ZERO
var heights := PackedFloat32Array()
const SHADOW_FLOOR := 0.5     # openness inside a baked moon shadow

func setup(w: int, h: int, blocked: PackedByteArray) -> void:
	W = w
	H = h
	_blocked = blocked

func add_light(pos: Vector2, color: Color, radius: float, energy: float) -> void:
	_lights.append([pos, color, radius, energy])

func _is_blocked(x: float, y: float) -> bool:
	var ix := int(x)
	var iy := int(y)
	if ix < 0 or iy < 0 or ix >= W or iy >= H:
		return false
	return _blocked[iy * W + ix] != 0

## Smooth falloff that reaches 0 at the radius (no hard pool edge).
static func _falloff(d: float, r: float) -> float:
	var t := clampf(1.0 - d / r, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t) * (0.35 + 0.65 * t)

func _stamp(rgb: PackedFloat32Array, pos: Vector2, c: Color, radius: float, energy: float, shadows: bool) -> void:
	var tw := W * PX
	var th := H * PX
	var x0 := maxi(0, int((pos.x - radius) * PX))
	var x1 := mini(tw - 1, int((pos.x + radius) * PX))
	var y0 := maxi(0, int((pos.y - radius) * PX))
	var y1 := mini(th - 1, int((pos.y + radius) * PX))
	for py in range(y0, y1 + 1):
		for px in range(x0, x1 + 1):
			var t := Vector2((px + 0.5) / PX, (py + 0.5) / PX)
			var d := t.distance_to(pos)
			if d >= radius:
				continue
			var k := _falloff(d, radius) * energy
			if shadows and d > 0.6:
				# walk from the light to the texel; a city block in between shadows it
				var steps := int(ceil(d * 2.0))
				var hit := false
				for s in range(1, steps):
					var q := pos.lerp(t, float(s) / steps)
					if _is_blocked(q.x, q.y):
						hit = true
						break
				if hit:
					k *= 0.12
			var i := (py * tw + px) * 3
			rgb[i] += c.r * k
			rgb[i + 1] += c.g * k
			rgb[i + 2] += c.b * k

## Bake the static layer. Call once after add_light() for every fixed source.
func bake() -> void:
	var tw := W * PX
	var th := H * PX
	_light = PackedFloat32Array()
	_light.resize(tw * th * 3)
	for l in _lights:
		_stamp(_light, l[0], l[1], l[2], l[3], true)
	# openness: blurred city-block mask (about one tile wide), read as contact darkening
	var m := PackedFloat32Array()
	m.resize(tw * th)
	for py in th:
		for px in tw:
			m[py * tw + px] = 1.0 if _blocked[(py / PX) * W + px / PX] != 0 else 0.0
	for pass_i in 2:
		var o := PackedFloat32Array()
		o.resize(tw * th)
		for py in th:
			for px in tw:
				var acc := 0.0
				for k in range(-PX, PX + 1):
					if pass_i == 0:
						acc += m[py * tw + clampi(px + k, 0, tw - 1)]
					else:
						acc += m[clampi(py + k, 0, th - 1) * tw + px]
				o[py * tw + px] = acc / (2 * PX + 1)
		m = o
	_open = PackedFloat32Array()
	_open.resize(tw * th)
	for i in tw * th:
		_open[i] = 1.0 - clampf(m[i] * 1.7, 0.0, 1.0)
	# moon shadows of the city blocks: walk from the texel toward the light; a block tall
	# enough at that distance shadows it
	if sun_offset != Vector2.ZERO and heights.size() == W * H:
		var per_tile := sun_offset.length()          # ground distance per unit of height
		var dir := sun_offset / per_tile
		for py in th:
			for px in tw:
				var t := Vector2((px + 0.5) / PX, (py + 0.5) / PX)
				if _is_blocked(t.x, t.y):
					continue
				var sh := 0.0
				var d := 0.25
				while d < 6.0:
					var q := t + dir * d
					var ix := int(q.x)
					var iy := int(q.y)
					if q.x >= 0.0 and q.y >= 0.0 and ix < W and iy < H and _blocked[iy * W + ix] != 0:
						# soft edge: full shadow well under the roof line, fading out at its tip
						sh = maxf(sh, clampf((heights[iy * W + ix] * per_tile - d) / 0.6, 0.0, 1.0))
						if sh >= 1.0:
							break
					d += 0.25
				var i := py * tw + px
				_open[i] = minf(_open[i], lerpf(1.0, SHADOW_FLOOR, sh))
	compose([], [])

## Static layer + dynamic stamps. `rects`: [Rect2 footprint (tiles), Color, energy, height] per
## building (darkens its base, pools its team colour); `points`: [Vector2, Color, radius,
## energy] for small sources (brass nodes).
func compose(rects: Array, points: Array) -> void:
	var tw := W * PX
	var th := H * PX
	var rgb := _light.duplicate()
	var open := _open.duplicate()
	for p in points:
		_stamp(rgb, p[0], p[1], p[2], p[3], false)
	for r in rects:
		var rect: Rect2 = r[0]
		var c: Color = r[1]
		var e: float = r[2]
		var reach := 2.6
		var bh: float = r[3] if r.size() > 3 else 0.0
		var cast := sun_offset * bh                  # roof corner -> shadow tip
		var cast_len := cast.length()
		var g := rect.grow(reach).merge(Rect2(rect.position - cast, rect.size).grow(0.5))
		for py in range(maxi(0, int(g.position.y * PX)), mini(th, int(g.end.y * PX) + 1)):
			for px in range(maxi(0, int(g.position.x * PX)), mini(tw, int(g.end.x * PX) + 1)):
				var t := Vector2((px + 0.5) / PX, (py + 0.5) / PX)
				var dx := maxf(maxf(rect.position.x - t.x, t.x - rect.end.x), 0.0)
				var dy := maxf(maxf(rect.position.y - t.y, t.y - rect.end.y), 0.0)
				var d := sqrt(dx * dx + dy * dy)
				var i := py * tw + px
				if cast_len > 0.01 and d > 0.0:
					# inside the footprint swept away from the light?
					var sh := 0.0
					var steps := int(ceil(cast_len * 3.0))
					for k in range(1, steps + 1):
						var f := float(k) / steps
						if rect.has_point(t + cast * f):
							sh = clampf((1.0 - f) * cast_len / 0.6 + 0.4, 0.0, 1.0)
							break
					open[i] = minf(open[i], lerpf(1.0, SHADOW_FLOOR, sh))
				if d >= reach:
					continue
				open[i] = minf(open[i], clampf(0.25 + d / 0.9, 0.0, 1.0))
				var k := _falloff(d, reach) * e
				rgb[i * 3] += c.r * k
				rgb[i * 3 + 1] += c.g * k
				rgb[i * 3 + 2] += c.b * k
	var data := PackedFloat32Array()
	data.resize(tw * th * 4)
	for i in tw * th:
		data[i * 4] = rgb[i * 3]
		data[i * 4 + 1] = rgb[i * 3 + 1]
		data[i * 4 + 2] = rgb[i * 3 + 2]
		data[i * 4 + 3] = open[i]
	_img = Image.create_from_data(tw, th, false, Image.FORMAT_RGBAF, data.to_byte_array())
	_img.convert(Image.FORMAT_RGBAH)
	if texture == null:
		texture = ImageTexture.create_from_image(_img)
	else:
		texture.update(_img)
