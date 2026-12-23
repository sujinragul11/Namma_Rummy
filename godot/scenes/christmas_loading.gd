class_name ChristmasLoading
extends Control
## The loading screen's Christmas look, for 25 December only (`is_on`): a night sky with a moon
## and twinkling stars, Santa's sleigh and reindeer crossing it, a string of lights along the
## top, snowy hills with a lit village, a decorated tree, a cosy house with a snowman, snow
## falling in three depths, the logo in a Santa hat, "Merry Christmas!" and a candy-cane
## loading bar.
##
## How the loading screen uses it (the same as NewYearLoading, so either can be plugged in):
## `is_on()` says whether today is the day; the loading screen then lays this over its own logo
## and suits, keeps all of its own work (asking the server, "Try again"), and calls
## `set_progress()` as it gets further and `finish()` when it is done.
##
## Everything is drawn in code, like the cards: no pictures to load, nothing to license, and
## nothing of it exists on any other day. It is kept light, because a phone is loading the game
## meanwhile: the sky and the land never move, so they are painted once into one picture (and
## again only if the screen changes size); Santa and his reindeer are made into meshes once and
## only moved; every dot, glow and twinkle is one small picture made at the start. (In Godot 4.7
## a polygon or a smooth outline drawn anew costs some 40 to 70 microseconds, a mesh or a
## picture about one, and a still layer of shapes is still redrawn by the engine every frame.)
##
## The bar follows `set_progress` smoothly; `status` is the line above it.
## tests/christmas_preview shows it on its own.

const LOGO := preload("res://assets/logo.png")
## The logo picture's own size: the hat is placed in its pixels
const LOGO_PIXELS := Vector2(760, 623)
const LOGO_HEIGHT := 210.0
const LOGO_CENTER_Y := 290.0
## The engine's boot splash, which this takes over from at the start (as LoadingScreen does):
## project.godot's boot_splash/bg_color, and the logo's height on it
const BOOT_COLOR := Color(0.0705882, 0.247059, 0.0901961)
const BOOT_LOGO_HEIGHT := 428.0
## How long the splash takes to open into the Christmas night
const INTRO_SECONDS := 1.0

const SKY_TOP := Color("08122e")
const SKY_MID := Color("17255a")
const SKY_LOW := Color("3b3b7c")
const HORIZON := Color("7a5f9e")
const MOON := Color("fff4d6")
const SNOW := Color("eef4ff")
const SNOW_SHADE := Color("bccbe8")
const RED := Color("d62828")
const DARK_RED := Color("8e1b1b")
const GOLD := Color("ffcf4a")
const DEEP_GOLD := Color("e09a1c")
const PINE := Color("1b5e36")
const PINE_LIGHT := Color("2f8550")
const WARM_WINDOW := Color("ffd27a")
const FUR := Color("8a5a3a")
const FUR_DARK := Color("5c3a24")
const FUR_LIGHT := Color("c99a6e")
const BULB_COLORS := [Color("ff4b4b"), Color("ffd23f"), Color("3ddc84"), Color("4fb3ff"), Color("ff7ad9")]

const GREETING := "Merry Christmas!"
const SUBTITLE := "Warm wishes from Namma Rummy"
## One crossing of the sky by Santa, and the pause before the next one
const SLEIGH_SECONDS := 9.0
const SLEIGH_PAUSE := 2.0
const TEAM_SCALE := 1.1
const BAR_WIDTH := 480.0
const BAR_Y := 556.0

## How far the game has loaded, 0 to 1. The bar moves there smoothly.
var progress := 0.0
## What is being done, shown above the bar ("Loading"); dots are added while it lasts
var status := "Loading"
## False at the app's start: it begins as the boot splash and opens into the night. True right
## after logging in: no splash to take over from, it starts settled. Set before adding it.
var after_login := false

var _time := 0.0
var _shown_progress := 0.0
var _stars: Array[Dictionary] = []
var _snow: Array[Dictionary] = []
var _sparks: Array[Dictionary] = []  # the sleigh's trail
var _spark_due := 0.0
var _tree_lights: Array[Dictionary] = []  # where the tree's bulbs are; set when the land is drawn
var _rng := RandomNumberGenerator.new()

# Small pictures made once at the start
var _dot: ImageTexture  # a round dot with a smooth edge
var _soft: ImageTexture  # a round soft light
var _glint: ImageTexture  # a four-pointed twinkle
var _stripes: ImageTexture  # the candy cane's stripes, repeating
# Santa's team, made into meshes once
var _reindeer_mesh: ArrayMesh
var _sleigh_back: ArrayMesh  # runners, the sack and the presents
var _santa_mesh: ArrayMesh
var _sleigh_front: ArrayMesh  # the sleigh's body, in front of Santa

var _painter: SubViewport  # paints the sky and the land once, into `_backdrop`
var _backdrop: TextureRect  # that painting
var _sky: Control  # (painted once) the sky and the moon
var _sky_life: Control  # stars, a shooting star, the far snow, Santa and his trail
var _land: Control  # (painted once) hills, the village, the house, the tree, the snowman
var _land_life: Control  # smoke, the tree's lights and star, the snowman's arm, the middle snow
var _wire: Control  # still: the string the lights hang on
var _track: Control  # still: the bar's frame and holly
var _bar_fill: Control  # the candy-cane fill (its stripes repeat)
var _front: Control  # the lights glowing, the greeting, the bar's words, the near snow
var _cover: ColorRect  # the boot splash's green, fading away at the start
var _logo: TextureRect
var _hat: Control  # the Santa hat on the logo's Jack, and a sprig of holly


## True on 25 December 2026 by the phone's own calendar, and on no other day (the user asked
## for that Christmas only). Pass a date ({year, month, day}) to ask about another one.
static func is_on(date: Dictionary = {}) -> bool:
	if date.is_empty():
		date = Time.get_date_dict_from_system()
	return int(date.get("year", 0)) == 2026 and int(date.get("month", 0)) == 12 and int(date.get("day", 0)) == 25


## How far the game has loaded, 0 to 1. The bar never goes back.
func set_progress(value: float) -> void:
	progress = maxf(progress, clampf(value, 0.0, 1.0))


## The game has loaded: the bar runs to the end and says "Ready!".
func finish() -> void:
	progress = 1.0


## Starts everything again from the boot splash (the preview loops through it).
func replay() -> void:
	_time = 0.0
	_shown_progress = 0.0
	progress = 0.0
	_sparks.clear()


## How far the bar has got on screen (it trails `progress` a little).
func shown_progress() -> float:
	return _shown_progress


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rng.seed = 1225  # the same sky every time
	_dot = _picture(64, _dot_alpha)
	_soft = _picture(64, _soft_alpha)
	_glint = _picture(64, _glint_alpha)
	_stripes = _make_stripes()
	_make_team()
	_painter = SubViewport.new()
	_painter.name = "Painter"
	_painter.disable_3d = true
	_painter.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_painter)
	_sky = _painted_layer("Sky", _draw_sky)
	_land = _painted_layer("Land", _draw_land)
	_backdrop = TextureRect.new()
	_backdrop.name = "Backdrop"
	_backdrop.texture = _painter.get_texture()
	_backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_backdrop.stretch_mode = TextureRect.STRETCH_SCALE
	_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.visible = false  # until the first painting is done
	add_child(_backdrop)
	_sky_life = _layer("SkyLife", _draw_sky_life)
	_land_life = _layer("LandLife", _draw_land_life)
	_wire = _layer("Wire", _draw_wire)
	_track = _layer("Track", _draw_track)
	_bar_fill = _layer("BarFill", _draw_bar_fill)
	_bar_fill.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	_front = _layer("Front", _draw_front)
	_cover = ColorRect.new()
	_cover.name = "BootCover"
	_cover.color = BOOT_COLOR
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_cover)
	_logo = TextureRect.new()
	_logo.name = "ChristmasLogo"
	_logo.texture = LOGO
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.stretch_mode = TextureRect.STRETCH_SCALE
	_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_logo)
	_hat = Control.new()
	_hat.name = "SantaHat"
	_hat.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hat.draw.connect(_draw_hat)
	_logo.add_child(_hat)
	_make_stars()
	_make_snow()
	resized.connect(_on_resized)
	_on_resized()


# A layer painted once into the backdrop
func _painted_layer(layer_name: String, painter: Callable) -> Control:
	var layer := Control.new()
	layer.name = layer_name
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.draw.connect(painter)
	_painter.add_child(layer)
	return layer


func _layer(layer_name: String, painter: Callable) -> Control:
	var layer := Control.new()
	layer.name = layer_name
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.draw.connect(painter)
	add_child(layer)
	return layer


func _on_resized() -> void:
	for still in [_wire, _track]:
		still.queue_redraw()
	_paint_backdrop()


func _notification(what: int) -> void:
	# A phone may drop what was painted while the app was in the background: paint it again
	if (what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_APPLICATION_FOCUS_IN) and is_node_ready():
		_paint_backdrop()


# Paints the sky and the land at the screen's own sharpness, once, and shows the painting
func _paint_backdrop() -> void:
	if not _laid_out():
		return
	var sharpness := clampf(get_viewport().get_final_transform().get_scale().y, 0.5, 2.0)
	_painter.size = Vector2i((size * sharpness).ceil())
	_painter.canvas_transform = Transform2D().scaled(Vector2.ONE * sharpness)
	for layer in [_sky, _land]:
		layer.size = size
		layer.queue_redraw()
	_painter.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	if is_instance_valid(_backdrop):
		_backdrop.visible = true


func _process(delta: float) -> void:
	_time += delta
	# The bar eases towards the progress it is given and never passes it
	_shown_progress = minf(progress, lerpf(_shown_progress, progress, minf(1.0, delta * 3.5)) + delta * 0.02)
	_shown_progress = clampf(_shown_progress, 0.0, 1.0)
	var appear := clampf((_since_open() - 0.2) / 0.5, 0.0, 1.0)
	_track.modulate.a = appear
	_bar_fill.modulate.a = appear
	_place_logo()
	_move_snow(delta)
	_move_sparks(delta)
	_sky_life.queue_redraw()
	_land_life.queue_redraw()
	_bar_fill.queue_redraw()
	_front.queue_redraw()


# How far the boot splash has opened into the night: 0 still the splash, 1 settled
func _intro() -> float:
	if after_login:
		return 1.0
	return _smooth(clampf((_time - 0.15) / INTRO_SECONDS, 0.0, 1.0))


# Seconds since the night appeared: the greeting and the bar come in after the splash opens
func _since_open() -> float:
	return _time if after_login else _time - 0.15 - INTRO_SECONDS * 0.7


func _smooth(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)


# The logo starts where and as big as the boot splash has it, then rises to its place
func _place_logo() -> void:
	var intro := _intro()
	var height := lerpf(BOOT_LOGO_HEIGHT, LOGO_HEIGHT, intro)
	var logo_size := Vector2(height * LOGO_PIXELS.x / LOGO_PIXELS.y, height)
	if not logo_size.is_equal_approx(_logo.size):
		_logo.size = logo_size
		_hat.size = logo_size
		_hat.queue_redraw()
	_logo.pivot_offset = logo_size / 2.0
	var settled := Vector2(size.x / 2.0, _middle() + LOGO_CENTER_Y + sin(_time * 1.6) * 4.0)
	_logo.position = (size / 2.0).lerp(settled, intro) - logo_size / 2.0
	_logo.rotation = sin(_time * 0.9) * 0.012 * intro
	_hat.modulate.a = intro
	var fade := _smooth(clampf((_time - 0.25) / (INTRO_SECONDS * 0.8), 0.0, 1.0))
	_cover.color.a = 0.0 if after_login else 1.0 - fade


# The middle column (logo, greeting, bar) is laid out for a 720-unit-tall screen and centred
# on a taller one; the lights stay at the top and the land at the bottom.
func _middle() -> float:
	return (size.y - 720.0) / 2.0


func _laid_out() -> bool:
	return size.x >= 1.0 and size.y >= 1.0


# ---------- small pictures ----------

func _picture(side: int, alpha_at: Callable) -> ImageTexture:
	var image := Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
	for y in side:
		for x in side:
			# -1 to 1 across the picture, measured at the pixel's middle
			var at := (Vector2(x, y) + Vector2(0.5, 0.5)) / (side / 2.0) - Vector2.ONE
			var alpha: float = alpha_at.call(at, side)
			image.set_pixel(x, y, Color(1, 1, 1, clampf(alpha, 0.0, 1.0)))
	return ImageTexture.create_from_image(image)


func _dot_alpha(at: Vector2, side: int) -> float:
	return (1.0 - at.length()) * side / 2.0 / 1.5  # solid, with an edge 1.5 pixels soft


func _soft_alpha(at: Vector2, _side: int) -> float:
	return pow(maxf(0.0, 1.0 - at.length()), 1.7)


func _glint_alpha(at: Vector2, _side: int) -> float:
	var x := absf(at.x)
	var y := absf(at.y)
	var arms := maxf(1.0 - (x + y * 4.5), 1.0 - (y + x * 4.5)) * 10.0
	var core := (0.3 - at.length()) * 6.0
	return maxf(arms, core)


# Red and white bands across the diagonal; repeats every 64 pixels each way
func _make_stripes() -> ImageTexture:
	var side := 64
	var image := Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
	for y in side:
		for x in side:
			var band := fposmod((x + y) / 32.0, 1.0)  # two red and two white bands per picture
			var white := clampf((0.5 - absf(band - 0.5)) * 32.0 - 7.0, 0.0, 1.0)
			image.set_pixel(x, y, RED.lerp(Color.WHITE, white))
	return ImageTexture.create_from_image(image)


# ---------- drawing helpers ----------

func _ellipse(center: Vector2, radius: Vector2, angle := 0.0, points := 28) -> PackedVector2Array:
	var shape := PackedVector2Array()
	for i in points:
		var a := TAU * i / points
		shape.append(center + Vector2(cos(a) * radius.x, sin(a) * radius.y).rotated(angle))
	return shape


func _rounded_rect(rect: Rect2, radius: float, steps := 5) -> PackedVector2Array:
	var r := minf(radius, minf(rect.size.x, rect.size.y) / 2.0)
	var shape := PackedVector2Array()
	var corners := [
		[rect.position + Vector2(rect.size.x - r, r), -PI / 2.0],
		[rect.end - Vector2(r, r), 0.0],
		[rect.position + Vector2(r, rect.size.y - r), PI / 2.0],
		[rect.position + Vector2(r, r), PI],
	]
	for corner in corners:
		for s in steps + 1:
			var a: float = corner[1] + PI / 2.0 * s / steps
			var point: Vector2 = corner[0] + Vector2(cos(a), sin(a)) * r
			# Corners that meet (a side as short as the rounding) share a point: keep one
			if shape.is_empty() or point.distance_to(shape[shape.size() - 1]) > 0.01:
				shape.append(point)
	if shape.size() > 1 and shape[0].distance_to(shape[shape.size() - 1]) <= 0.01:
		shape.remove_at(shape.size() - 1)
	return shape


func _star(center: Vector2, outer: float, inner: float, tips := 5, angle := -PI / 2.0) -> PackedVector2Array:
	var shape := PackedVector2Array()
	for i in tips * 2:
		var a := angle + PI * i / tips
		shape.append(center + Vector2(cos(a), sin(a)) * (outer if i % 2 == 0 else inner))
	return shape


# A filled shape with a smooth edge, for the still layers (drawn once; costly every frame)
func _fill(canvas: CanvasItem, shape: PackedVector2Array, color: Color, edge := Color(0, 0, 0, 0), width := 1.5) -> void:
	canvas.draw_colored_polygon(shape, color)
	var closed := shape.duplicate()
	closed.append(shape[0])
	canvas.draw_polyline(closed, edge if edge.a > 0.0 else color, width, true)


# A round dot, cheap enough for every frame
func _disc(canvas: CanvasItem, center: Vector2, radius: float, color: Color) -> void:
	canvas.draw_texture_rect(_dot, Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0), false, color)


# A soft light, bright in the middle and fading smoothly to nothing at `radius`
func _glow(canvas: CanvasItem, center: Vector2, radius: float, color: Color, strength := 1.0) -> void:
	var rect := Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
	canvas.draw_texture_rect(_soft, rect, false, Color(color, clampf(color.a * strength, 0.0, 1.0)))


# A four-pointed twinkle
func _sparkle(canvas: CanvasItem, center: Vector2, length: float, color: Color, angle := 0.0) -> void:
	if angle == 0.0:
		canvas.draw_texture_rect(_glint, Rect2(center - Vector2(length, length), Vector2(length, length) * 2.0), false, color)
		return
	canvas.draw_set_transform(center, angle)
	canvas.draw_texture_rect(_glint, Rect2(-length, -length, length * 2.0, length * 2.0), false, color)
	canvas.draw_set_transform(Vector2.ZERO)


# ---------- meshes: shapes made once, drawn every frame for almost nothing ----------

## Collects filled shapes and lines, each with a smooth edge (a band that fades to nothing
## just outside it), into one mesh coloured by its corners.
class ShapeBuilder:
	var points := PackedVector2Array()
	var colors := PackedColorArray()

	func triangle(a: Vector2, b: Vector2, c: Vector2, ca: Color, cb: Color, cc: Color) -> void:
		points.append_array(PackedVector2Array([a, b, c]))
		colors.append_array(PackedColorArray([ca, cb, cc]))

	func quad(a: Vector2, b: Vector2, c: Vector2, d: Vector2, ca: Color, cb: Color, cc: Color, cd: Color) -> void:
		triangle(a, b, c, ca, cb, cc)
		triangle(a, c, d, ca, cc, cd)

	func fill(shape: PackedVector2Array, color: Color, edge := Color(0, 0, 0, 0), width := 0.0) -> void:
		var corners := Geometry2D.triangulate_polygon(shape)
		for i in range(0, corners.size(), 3):
			triangle(shape[corners[i]], shape[corners[i + 1]], shape[corners[i + 2]], color, color, color)
		var rim := edge if edge.a > 0.0 else color
		_rim(shape, rim, width if edge.a > 0.0 else 0.0)

	# The outline: a band `width` wide centred on it, then a soft unit outside
	func _rim(shape: PackedVector2Array, color: Color, width: float) -> void:
		var count := shape.size()
		if count < 3:
			return
		var middle := Vector2.ZERO
		for point in shape:
			middle += point
		middle /= count
		var first_edge := shape[1] - shape[0]
		var outward := 1.0
		if ((shape[0] + shape[1]) / 2.0 - middle).dot(Vector2(first_edge.y, -first_edge.x)) < 0.0:
			outward = -1.0
		var normals := PackedVector2Array()
		for i in count:
			var before := shape[i] - shape[(i - 1 + count) % count]
			var after := shape[(i + 1) % count] - shape[i]
			var n := (Vector2(before.y, -before.x).normalized() + Vector2(after.y, -after.x).normalized()).normalized()
			normals.append(n * outward)
		var clear := Color(color, 0.0)
		for i in count:
			var j := (i + 1) % count
			var inner_i := shape[i] - normals[i] * width / 2.0
			var inner_j := shape[j] - normals[j] * width / 2.0
			var outer_i := shape[i] + normals[i] * width / 2.0
			var outer_j := shape[j] + normals[j] * width / 2.0
			if width > 0.0:
				quad(inner_i, inner_j, outer_j, outer_i, color, color, color, color)
			quad(outer_i, outer_j, outer_j + normals[j], outer_i + normals[i], color, color, clear, clear)

	func line(path: PackedVector2Array, color: Color, width: float) -> void:
		var clear := Color(color, 0.0)
		for i in path.size() - 1:
			var along := (path[i + 1] - path[i]).normalized()
			var side := Vector2(-along.y, along.x)
			var half := side * width / 2.0
			quad(path[i] - half, path[i + 1] - half, path[i + 1] + half, path[i] + half, color, color, color, color)
			quad(path[i] + half, path[i + 1] + half, path[i + 1] + half + side, path[i] + half + side, color, color, clear, clear)
			quad(path[i] - half, path[i + 1] - half, path[i + 1] - half - side, path[i] - half - side, color, color, clear, clear)

	func disc(center: Vector2, radius: float, color: Color) -> void:
		var shape := PackedVector2Array()
		for i in 20:
			shape.append(center + Vector2.from_angle(TAU * i / 20.0) * radius)
		fill(shape, color)

	func build() -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_COLOR] = colors
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh


func _make_team() -> void:
	# A reindeer, standing at its middle; the legs are drawn each frame, as they run
	var deer := ShapeBuilder.new()
	deer.fill(_ellipse(Vector2.ZERO, Vector2(19, 9.5), -0.05), FUR, FUR_DARK, 1.2)
	deer.fill(_ellipse(Vector2(-2, 4), Vector2(12, 4.5)), FUR_LIGHT)
	deer.fill(_ellipse(Vector2(-19, -4), Vector2(4.5, 3.0), -0.6), Color("f3e6d6"))
	deer.fill(PackedVector2Array([Vector2(9, -5), Vector2(17, -17), Vector2(23, -15), Vector2(18, 2)]), FUR, FUR_DARK, 1.0)
	var head := Vector2(22, -18)
	deer.fill(_ellipse(head, Vector2(7.5, 5.5), 0.35), FUR, FUR_DARK, 1.0)
	deer.fill(_ellipse(head + Vector2(6.5, 3.0), Vector2(4.2, 3.2), 0.35), FUR_LIGHT)
	deer.disc(head + Vector2(10, 4.2), 1.8, Color("2b1d12"))
	deer.disc(head + Vector2(1.5, -1.5), 1.1, Color("1a1a1a"))
	deer.fill(PackedVector2Array([head + Vector2(-4, -3), head + Vector2(-9, -7), head + Vector2(-3, -6)]), FUR_DARK)
	var antler := Color("e3c79a")
	var base := head + Vector2(-1, -5)
	deer.line(PackedVector2Array([base, base + Vector2(-4, -9), base + Vector2(-9, -15)]), antler, 2.0)
	deer.line(PackedVector2Array([base + Vector2(-4, -9), base + Vector2(2, -15)]), antler, 1.6)
	deer.line(PackedVector2Array([base + Vector2(-6.5, -12), base + Vector2(-12, -10)]), antler, 1.4)
	deer.line(PackedVector2Array([Vector2(8, -8), Vector2(10, 8)]), RED, 3.0)
	_reindeer_mesh = deer.build()

	# The back of the sleigh: runners, the sack of presents
	var back := ShapeBuilder.new()
	var runner := Color("f0d27a")
	back.line(PackedVector2Array([Vector2(-66, 22), Vector2(40, 22), Vector2(52, 18), Vector2(58, 10), Vector2(56, 3), Vector2(50, 4)]), runner, 3.0)
	for x in [-46.0, -6.0, 26.0]:
		back.line(PackedVector2Array([Vector2(x, 10), Vector2(x, 22)]), runner, 2.4)
	back.fill(PackedVector2Array([Vector2(-66, -10), Vector2(-70, -30), Vector2(-62, -46), Vector2(-50, -50), Vector2(-38, -44), Vector2(-34, -24), Vector2(-40, -10)]), Color("9a6a3a"), Color("5c3a1f"), 1.4)
	back.fill(_rounded_rect(Rect2(-64, -62, 14, 14), 2.0), Color("3ddc84"), Color("1f7a47"), 1.0)
	back.line(PackedVector2Array([Vector2(-57, -62), Vector2(-57, -48)]), RED, 2.0)
	back.fill(_rounded_rect(Rect2(-50, -58, 12, 11), 2.0), Color("4fb3ff"), Color("1f5f9a"), 1.0)
	back.line(PackedVector2Array([Vector2(-50, -52.5), Vector2(-38, -52.5)]), GOLD, 2.0)
	_sleigh_back = back.build()

	# Santa, without the arm he waves and his hat's tip, which move
	var santa := ShapeBuilder.new()
	santa.fill(PackedVector2Array([Vector2(-36, -14), Vector2(-36, -32), Vector2(-28, -44), Vector2(-14, -46), Vector2(-4, -38), Vector2(-2, -14)]), RED, DARK_RED, 1.2)
	santa.fill(PackedVector2Array([Vector2(-36, -26), Vector2(-2, -26), Vector2(-2, -21), Vector2(-36, -21)]), Color("222222"))
	santa.fill(_rounded_rect(Rect2(-22, -27, 7, 7), 1.5), GOLD)
	var face := Vector2(-18, -54)
	santa.disc(face, 10.0, Color("f2c39b"))
	for blob in [[Vector2(-16, -46), 8.0], [Vector2(-11, -43), 6.5], [Vector2(-21, -44), 6.5], [Vector2(-15, -39), 5.5]]:
		santa.disc(blob[0], blob[1], Color("fbfbfb"))
	santa.fill(_ellipse(face + Vector2(5, 2), Vector2(5, 2.2), 0.2), Color("f4f4f4"))
	santa.disc(face + Vector2(8, -0.5), 2.6, Color("e8957a"))
	santa.disc(face + Vector2(4, -3.5), 1.2, Color("222222"))
	santa.disc(face + Vector2(5.5, 1), 2.2, Color("f4a3a3", 0.6))
	santa.fill(PackedVector2Array([Vector2(-29, -60), Vector2(-24, -72), Vector2(-14, -76), Vector2(-4, -64), Vector2(-6, -60)]), RED, DARK_RED, 1.0)
	santa.fill(_rounded_rect(Rect2(-31, -63, 29, 6), 3.0), Color.WHITE)
	_santa_mesh = santa.build()

	# The sleigh's body, in front of Santa's legs
	var front := ShapeBuilder.new()
	front.fill(PackedVector2Array([Vector2(-72, -34), Vector2(-64, -36), Vector2(-56, -14), Vector2(22, -14), Vector2(34, -20), Vector2(42, -34), Vector2(52, -32), Vector2(50, -16), Vector2(40, 4), Vector2(28, 12), Vector2(-56, 12), Vector2(-68, 2)]), RED, DARK_RED, 1.6)
	front.line(PackedVector2Array([Vector2(-62, -2), Vector2(-20, 0), Vector2(30, -2), Vector2(44, -14)]), GOLD, 3.0)
	front.line(PackedVector2Array([Vector2(-64, -30), Vector2(-58, -16), Vector2(22, -16), Vector2(36, -24), Vector2(44, -34)]), Color(GOLD, 0.8), 1.6)
	front.disc(Vector2(47, -34), 4.5, GOLD)
	front.disc(Vector2(47, -34), 2.0, DARK_RED)
	front.disc(Vector2(-14, -4), 4.0, GOLD)
	_sleigh_front = front.build()


# ---------- the sky ----------

func _draw_sky() -> void:
	if not _laid_out():
		return
	var w := size.x
	var h := size.y
	var bands := [[0.0, SKY_TOP], [h * 0.42, SKY_MID], [h * 0.72, SKY_LOW], [h, HORIZON]]
	for i in bands.size() - 1:
		var top: float = bands[i][0]
		var bottom: float = bands[i + 1][0]
		_sky.draw_polygon(
			PackedVector2Array([Vector2(0, top), Vector2(w, top), Vector2(w, bottom), Vector2(0, bottom)]),
			PackedColorArray([bands[i][1], bands[i][1], bands[i + 1][1], bands[i + 1][1]]))
	var moon := _moon_center()
	_glow(_sky, moon, 170.0, MOON, 0.55)
	_glow(_sky, moon, 80.0, MOON, 0.6)
	_sky.draw_circle(moon, 46.0, MOON, true, -1.0, true)
	for crater in [[Vector2(-14, -10), 9.0], [Vector2(12, 8), 12.0], [Vector2(-6, 18), 6.0], [Vector2(18, -16), 5.0]]:
		_sky.draw_circle(moon + crater[0], crater[1], Color("e8dcb8", 0.55), true, -1.0, true)


func _moon_center() -> Vector2:
	return Vector2(size.x - maxf(170.0, size.x * 0.13), 118.0)


func _make_stars() -> void:
	for i in 120:
		_stars.append({
			"at": Vector2(_rng.randf(), _rng.randf_range(0.02, 0.62)),
			"size": _rng.randf_range(0.7, 2.0),
			"speed": _rng.randf_range(1.0, 3.2),
			"phase": _rng.randf() * TAU,
			"bright": i < 14,
		})


func _draw_sky_life() -> void:
	if not _laid_out():
		return
	var moon := _moon_center()
	var tree := Rect2(_tree_x() - 130.0, _tree_star().y - 40.0, 260.0, size.y)
	# The dots, then the bright ones' twinkles: alike things one after another draw together
	for star in _stars:
		var at: Vector2 = star.at * size
		if at.distance_to(moon) < 70.0 or tree.has_point(at):
			continue
		var twinkle: float = 0.55 + 0.45 * sin(_time * star.speed + star.phase)
		_disc(_sky_life, at, star.size, Color(1, 1, 1, 0.25 + 0.7 * twinkle))
	for star in _stars:
		var at: Vector2 = star.at * size
		if not star.bright or at.distance_to(moon) < 70.0 or tree.has_point(at):
			continue
		var twinkle: float = 0.55 + 0.45 * sin(_time * star.speed + star.phase)
		_sparkle(_sky_life, at, 6.0 + 3.0 * twinkle, Color(1, 1, 0.92, 0.35 + 0.6 * twinkle))
	_draw_shooting_star()
	_draw_snow_layer(_sky_life, 0)
	_draw_sleigh_trail()
	_draw_santa()


# Now and then a star shoots across the top of the sky
func _draw_shooting_star() -> void:
	var cycle := fmod(_time + 3.0, 7.0)
	if cycle > 0.9:
		return
	var p := cycle / 0.9
	var start := Vector2(size.x * 0.22, 40.0)
	var head := start + Vector2(size.x * 0.28, 90.0) * p
	var tail := head - Vector2(110, 36) * (0.4 + 0.6 * sin(p * PI))
	var alpha := sin(p * PI)
	var pieces := 10
	for i in pieces:
		var f := float(i) / pieces
		_sky_life.draw_line(tail.lerp(head, f), tail.lerp(head, f + 1.0 / pieces), Color(1, 0.97, 0.85, alpha * f), 1.0 + 2.0 * f, true)
	_disc(_sky_life, head, 2.4, Color(1, 1, 1, alpha))


# ---------- Santa ----------

# Where the sleigh is, and how it leans, in its current crossing (null while between them)
func _sleigh_pose() -> Variant:
	var cycle := fmod(_time + 1.0, SLEIGH_SECONDS + SLEIGH_PAUSE)
	if cycle > SLEIGH_SECONDS:
		return null
	var p := cycle / SLEIGH_SECONDS
	var left := -330.0 * TEAM_SCALE
	var right := size.x + 90.0 * TEAM_SCALE
	var x := lerpf(left, right, p)
	var y := 205.0 - sin(p * PI) * 65.0 + sin(_time * 2.4) * 5.0
	var slope := -cos(p * PI) * PI * 65.0 / (right - left)
	return {"at": Vector2(x, y), "angle": atan(slope) * 0.9}


func _deer_at(i: int) -> Vector2:
	return Vector2(98.0 + i * 58.0, -4.0 + sin(_time * 7.0 + i * 0.9) * 3.0)


func _draw_santa() -> void:
	var pose: Variant = _sleigh_pose()
	if pose == null:
		return
	var c := _sky_life
	c.draw_set_transform(pose.at, pose.angle, Vector2.ONE * TEAM_SCALE)
	# Reins, from Santa's hand past every reindeer
	var reins := PackedVector2Array([Vector2(-4, -36), Vector2(46, -20)])
	for i in 4:
		reins.append(_deer_at(i) + Vector2(14, -2))
	for i in reins.size() - 1:
		c.draw_line(reins[i], reins[i + 1], Color("5a3a22"), 1.5, true)
	_draw_reindeer()
	c.draw_mesh(_sleigh_back, null)
	# The tip of his hat, flopping in the wind
	var flop := sin(_time * 5.0) * 2.0
	c.draw_primitive(PackedVector2Array([Vector2(-24, -72), Vector2(-36, -70 + flop), Vector2(-40, -64 + flop), Vector2(-28, -66)]), PackedColorArray([RED, RED, DARK_RED, RED]), PackedVector2Array())
	_disc(c, Vector2(-41, -63 + flop), 4.0, Color.WHITE)
	c.draw_mesh(_santa_mesh, null)
	# The arm he waves with
	var shoulder := Vector2(-8, -38)
	var hand := shoulder + Vector2.from_angle(-1.25 + sin(_time * 6.0) * 0.45) * 17.0
	c.draw_line(shoulder, hand, RED, 6.5, true)
	_disc(c, hand, 3.6, Color.WHITE)
	_disc(c, hand + (hand - shoulder).normalized() * 3.5, 3.8, Color("2a2a2a"))
	c.draw_mesh(_sleigh_front, null)
	c.draw_set_transform(Vector2.ZERO)


# The four reindeer, each part of all of them together (they never overlap one another)
func _draw_reindeer() -> void:
	var c := _sky_life
	var hooves := []
	for i in 4:
		var at := _deer_at(i)
		var gallop := sin(_time * 9.0 + i * 1.3)
		# Legs stretched out front and back, as in a flying leap, swinging a little
		for leg in [[Vector2(10, 5), 0.55 + gallop * 0.25, -0.6], [Vector2(5, 6), 0.85 + gallop * 0.25, -0.6],
				[Vector2(-12, 5), 2.45 - gallop * 0.25, 0.6], [Vector2(-16, 4), 2.75 - gallop * 0.25, 0.6]]:
			var hip: Vector2 = at + leg[0]
			var knee: Vector2 = hip + Vector2.from_angle(leg[1]) * 11.0
			var hoof: Vector2 = knee + Vector2.from_angle(leg[1] + leg[2]) * 10.0
			c.draw_line(hip, knee, FUR_DARK, 3.0, true)
			c.draw_line(knee, hoof, FUR_DARK, 3.0, true)
			hooves.append(hoof)
	for hoof in hooves:
		c.draw_rect(Rect2(hoof - Vector2(2, 2), Vector2(4, 4)), Color("2b1d12"))
	for i in 4:
		c.draw_mesh(_reindeer_mesh, null, Transform2D(0.0, _deer_at(i)))
	# Bells that swing
	for i in 4:
		var bell := _deer_at(i) + Vector2(13, 9) + Vector2(sin(_time * 11.0 + i) * 1.5, 0)
		_disc(c, bell, 2.6, GOLD)
		_disc(c, bell + Vector2(-0.8, -0.8), 0.9, Color(1, 1, 1, 0.8))


# A trail of gold dust behind the sleigh
func _move_sparks(delta: float) -> void:
	var pose: Variant = _sleigh_pose()
	if pose != null:
		_spark_due += delta * 60.0
		while _spark_due >= 1.0:
			_spark_due -= 1.0
			var back: Vector2 = Vector2(-66, 18 + _rng.randf_range(-6, 6)).rotated(pose.angle) * TEAM_SCALE
			_sparks.append({
				"at": pose.at + back,
				"drift": Vector2(_rng.randf_range(-12, 4), _rng.randf_range(4, 22)),
				"age": 0.0,
				"life": _rng.randf_range(0.9, 1.8),
				"size": _rng.randf_range(3.0, 7.0),
				"gold": _rng.randf() < 0.7,
				"spin": _rng.randf() * TAU,
			})
	for spark in _sparks:
		spark.age += delta
		spark.at += spark.drift * delta
	_sparks = _sparks.filter(func(spark: Dictionary) -> bool: return spark.age < spark.life)


func _draw_sleigh_trail() -> void:
	# The glows first, then the twinkles: alike things one after another draw together
	for spark in _sparks:
		if spark.gold:
			var left: float = 1.0 - spark.age / spark.life
			_glow(_sky_life, spark.at, spark.size * 2.6, GOLD, left * 0.7)
	for spark in _sparks:
		var left: float = 1.0 - spark.age / spark.life
		var color := Color(GOLD, left) if spark.gold else Color(1, 1, 1, left * 0.9)
		_sparkle(_sky_life, spark.at, spark.size * (0.5 + 0.5 * left), color)


# ---------- the land ----------

func _ground_y(x: float, base: float, height: float, waves: Array) -> float:
	var y := base
	for wave in waves:
		y -= sin(x / size.x * TAU * wave[0] + wave[1]) * height * wave[2]
	return y


func _hill(canvas: CanvasItem, base: float, height: float, waves: Array, color: Color, rim := Color(0, 0, 0, 0)) -> void:
	var shape := PackedVector2Array([Vector2(size.x, size.y), Vector2(0, size.y)])
	var steps := 48
	for i in steps + 1:
		var x := size.x * i / steps
		shape.append(Vector2(x, _ground_y(x, base, height, waves)))
	canvas.draw_colored_polygon(shape, color)
	if rim.a > 0.0:
		canvas.draw_polyline(shape.slice(2), rim, 2.0, true)


const FAR_WAVES := [[1.3, 0.4, 0.6], [3.1, 1.7, 0.4]]
const MID_WAVES := [[0.9, 2.2, 0.7], [2.4, 0.3, 0.3]]
const NEAR_WAVES := [[0.7, 4.0, 0.6], [1.9, 1.1, 0.4]]


func _draw_land() -> void:
	if not _laid_out():
		return
	var h := size.y
	# The far hills, with a village on them
	_hill(_land, h - 140.0, 26.0, FAR_WAVES, Color("7d8fc2"), Color("a9b8e0"))
	for spot in [0.27, 0.33, 0.6, 0.66, 0.72]:
		_draw_far_house(size.x * spot, _ground_y(size.x * spot, h - 140.0, 26.0, FAR_WAVES), spot)
	_draw_church(size.x * 0.3 + 34.0, _ground_y(size.x * 0.3 + 34.0, h - 140.0, 26.0, FAR_WAVES))
	_hill(_land, h - 95.0, 22.0, MID_WAVES, SNOW_SHADE, Color("dbe5f6"))
	for spot in [0.22, 0.25, 0.4, 0.43, 0.55, 0.78, 0.8]:
		var x: float = size.x * spot
		_draw_pine(_land, Vector2(x, _ground_y(x, h - 95.0, 22.0, MID_WAVES) + 4.0), 26.0 + fmod(spot * 97.0, 12.0))
	_hill(_land, h - 48.0, 14.0, NEAR_WAVES, SNOW, Color.WHITE)
	_draw_house(Vector2(_house_x(), h - 52.0))
	_draw_tree(Vector2(_tree_x(), h - 40.0))
	_draw_snowman(_snowman_foot())


func _draw_far_house(x: float, ground: float, seed_value: float) -> void:
	var width := 22.0 + fmod(seed_value * 53.0, 10.0)
	var height := 16.0 + fmod(seed_value * 31.0, 8.0)
	var body := Rect2(x - width / 2.0, ground - height, width, height + 4.0)
	_land.draw_rect(body, Color("3a3f6e"))
	_fill(_land, PackedVector2Array([Vector2(body.position.x - 3, body.position.y), Vector2(x, body.position.y - 10), Vector2(body.end.x + 3, body.position.y)]), Color("e6eefc"))
	_land.draw_rect(Rect2(x - 5, ground - height + 5, 4, 4), WARM_WINDOW)
	_land.draw_rect(Rect2(x + 3, ground - height + 5, 4, 4), Color(WARM_WINDOW, 0.7))


func _draw_church(x: float, ground: float) -> void:
	_land.draw_rect(Rect2(x - 12, ground - 26, 24, 30), Color("353a66"))
	_land.draw_rect(Rect2(x - 5, ground - 44, 10, 20), Color("353a66"))
	_fill(_land, PackedVector2Array([Vector2(x - 7, ground - 44), Vector2(x, ground - 62), Vector2(x + 7, ground - 44)]), Color("e6eefc"))
	_land.draw_line(Vector2(x, ground - 62), Vector2(x, ground - 70), Color("e6eefc"), 1.5, true)
	_land.draw_line(Vector2(x - 3, ground - 67), Vector2(x + 3, ground - 67), Color("e6eefc"), 1.5, true)
	_land.draw_rect(Rect2(x - 3, ground - 20, 6, 9), WARM_WINDOW)


func _draw_pine(canvas: CanvasItem, foot: Vector2, height: float) -> void:
	canvas.draw_rect(Rect2(foot.x - 2, foot.y - 5, 4, 6), Color("4a3a33"))
	for tier in 3:
		var bottom := foot.y - 4.0 - tier * height * 0.26
		var half := height * (0.42 - tier * 0.1)
		var top := bottom - height * 0.5
		_fill(canvas, PackedVector2Array([Vector2(foot.x - half, bottom), Vector2(foot.x, top), Vector2(foot.x + half, bottom)]), Color("2c5a5a"), Color("234a4c"), 1.0)
		canvas.draw_line(Vector2(foot.x - half * 0.9, bottom - 1), Vector2(foot.x + half * 0.9, bottom - 1), Color(1, 1, 1, 0.85), 2.0, true)


func _house_x() -> float:
	return size.x - maxf(205.0, size.x * 0.15)


func _draw_house(foot: Vector2) -> void:
	var c := _land
	var x := foot.x
	var base := foot.y
	# Warm light spilling from the windows onto the snow
	for wx in [-43.0, 43.0]:
		_glow(c, Vector2(x + wx, base - 64), 70.0, WARM_WINDOW, 0.22)
	c.draw_rect(Rect2(x + 40, base - 182, 24, 50), Color("8a3a2e"))
	_fill(c, _rounded_rect(Rect2(x + 36, base - 190, 32, 10), 5.0), SNOW)
	var walls := Rect2(x - 92, base - 112, 184, 116)
	c.draw_rect(walls, Color("7c3b2c"))
	for row in 6:
		c.draw_line(Vector2(walls.position.x, walls.position.y + 18 + row * 18), Vector2(walls.end.x, walls.position.y + 18 + row * 18), Color(0, 0, 0, 0.18), 2.0)
	_fill(c, PackedVector2Array([Vector2(x - 112, base - 108), Vector2(x, base - 178), Vector2(x + 112, base - 108)]), Color("3c2d4f"), Color("2a1f3a"), 2.0)
	# Snow on the roof
	c.draw_polyline(PackedVector2Array([Vector2(x - 114, base - 106), Vector2(x, base - 180), Vector2(x + 114, base - 106)]), SNOW, 13.0, true)
	for drop in [[-104.0, -100.0, 7.0], [-60.0, -128.0, 6.0], [62.0, -126.0, 6.5], [100.0, -102.0, 7.5]]:
		_disc(c, Vector2(x + drop[0], base + drop[1]), drop[2], SNOW)
	# Windows
	for wx in [-60.0, 26.0]:
		var pane := Rect2(x + wx, base - 82, 34, 34)
		c.draw_rect(pane.grow(3.0), Color("4a2a20"))
		c.draw_rect(pane, WARM_WINDOW)
		c.draw_rect(Rect2(pane.position, Vector2(pane.size.x, pane.size.y * 0.5)), Color(1, 0.95, 0.75, 0.35))
		c.draw_line(Vector2(pane.get_center().x, pane.position.y), Vector2(pane.get_center().x, pane.end.y), Color("4a2a20"), 3.0)
		c.draw_line(Vector2(pane.position.x, pane.get_center().y), Vector2(pane.end.x, pane.get_center().y), Color("4a2a20"), 3.0)
		_fill(c, _rounded_rect(Rect2(pane.position.x - 4, pane.end.y + 2, pane.size.x + 8, 6), 3.0), SNOW)
	# The door with a wreath
	c.draw_rect(Rect2(x - 15, base - 72, 30, 74), Color("2e5e3a"))
	_disc(c, Vector2(x + 8, base - 34), 2.2, GOLD)
	c.draw_arc(Vector2(x, base - 54), 9.0, 0.0, TAU, 24, Color("1f7a3f"), 5.0, true)
	for berry in [Vector2(-5, -6), Vector2(6, -4), Vector2(-7, 5), Vector2(4, 7)]:
		_disc(c, Vector2(x, base - 54) + berry, 1.8, RED)
	_fill(c, _ellipse(Vector2(x, base - 44), Vector2(5, 3)), RED)
	# Drifts against the wall
	_fill(c, _ellipse(Vector2(x - 70, base + 2), Vector2(46, 12)), SNOW)
	_fill(c, _ellipse(Vector2(x + 80, base + 4), Vector2(38, 10)), SNOW)


func _tree_x() -> float:
	return maxf(170.0, size.x * 0.13)


func _tree_star() -> Vector2:
	return Vector2(_tree_x(), size.y - 40.0 - 268.0 - 92.0 - 6.0)


# The tree as it stands: tiers, snow, baubles, presents and the star. Its bulbs are only
# placed here (`_tree_lights`); they shine on the layer above.
func _draw_tree(foot: Vector2) -> void:
	var c := _land
	var x := foot.x
	_draw_present(Rect2(x - 92, foot.y - 34, 40, 34), Color("d62828"), GOLD)
	_draw_present(Rect2(x + 46, foot.y - 28, 34, 28), Color("2a9d5c"), Color("ff5a5a"))
	_draw_present(Rect2(x + 72, foot.y - 20, 26, 20), Color("4f7bff"), Color.WHITE)
	c.draw_rect(Rect2(x - 13, foot.y - 46, 26, 40), Color("6b4226"))
	var tiers := [[foot.y - 40.0, 150.0, 118.0], [foot.y - 128.0, 128.0, 94.0], [foot.y - 205.0, 108.0, 72.0], [foot.y - 268.0, 92.0, 50.0]]
	_tree_lights.clear()
	for t in tiers.size():
		var bottom: float = tiers[t][0]
		var height: float = tiers[t][1]
		var half: float = tiers[t][2]
		var apex := Vector2(x, bottom - height)
		var shape := PackedVector2Array([apex, Vector2(x + half, bottom)])
		var scallops := 4
		for s in range(1, scallops):
			var sx := x + half - half * 2.0 * s / scallops
			shape.append(Vector2(sx + half / scallops, bottom + 7.0))
			shape.append(Vector2(sx, bottom))
		shape.append(Vector2(x - half + half / scallops, bottom + 7.0))
		shape.append(Vector2(x - half, bottom))
		_fill(c, shape, PINE, Color("134a2a"), 1.5)
		_fill(c, PackedVector2Array([apex, Vector2(x - half, bottom), Vector2(x - half * 0.15, bottom + 3.0)]), Color(PINE_LIGHT, 0.55))
		c.draw_polyline(shape.slice(1), Color(1, 1, 1, 0.92), 4.5, true)  # snow along the edge
		# A string of lights across the tier
		var left := Vector2(x - half * 0.82, bottom - height * 0.18)
		var right := Vector2(x + half * 0.78, bottom - height * 0.42)
		var bulbs := 7 - t
		for b in bulbs + 1:
			var f := float(b) / bulbs
			_tree_lights.append({"at": left.lerp(right, f) + Vector2(0, sin(f * PI) * 14.0), "color": _tree_lights.size()})
	var baubles := [[-58.0, -70.0, RED], [52.0, -88.0, GOLD], [-12.0, -100.0, Color("4fb3ff")], [70.0, -52.0, Color("b06cff")],
		[-40.0, -160.0, GOLD], [36.0, -150.0, RED], [-6.0, -180.0, Color("b06cff")], [-28.0, -232.0, RED], [24.0, -240.0, Color("4fb3ff")], [-4.0, -292.0, GOLD]]
	for bauble in baubles:
		var at: Vector2 = foot + Vector2(bauble[0], bauble[1])
		c.draw_rect(Rect2(at.x - 2, at.y - 10, 4, 3), Color("d9d9d9"))
		c.draw_circle(at, 7.5, bauble[2], true, -1.0, true)
		c.draw_arc(at, 7.5, 0.0, TAU, 20, Color(bauble[2]).darkened(0.35), 1.2, true)
		_disc(c, at + Vector2(-2.5, -2.5), 2.2, Color(1, 1, 1, 0.75))
	var top := _tree_star()
	_fill(c, _star(top, 22.0, 9.5), GOLD, DEEP_GOLD, 2.0)
	_fill(c, _star(top + Vector2(-1.5, -1.5), 9.0, 4.0), Color(1, 0.97, 0.8))


func _draw_present(box: Rect2, color: Color, ribbon: Color) -> void:
	var c := _land
	_fill(c, _rounded_rect(box, 3.0), color, color.darkened(0.35), 1.2)
	c.draw_rect(Rect2(box.get_center().x - 3, box.position.y, 6, box.size.y), ribbon)
	c.draw_rect(Rect2(box.position.x, box.position.y + box.size.y * 0.35, box.size.x, 5), ribbon)
	var bow := Vector2(box.get_center().x, box.position.y)
	_fill(c, _ellipse(bow + Vector2(-6, -4), Vector2(7, 4), -0.5), ribbon)
	_fill(c, _ellipse(bow + Vector2(6, -4), Vector2(7, 4), 0.5), ribbon)
	_disc(c, bow + Vector2(0, -2), 3.0, ribbon.darkened(0.2))


func _snowman_foot() -> Vector2:
	return Vector2(maxf(_house_x() - 150.0, size.x / 2.0 + BAR_WIDTH / 2.0 + 55.0), size.y - 32.0)


# The snowman as he stands; his waving arm and his scarf's end move on the layer above
func _draw_snowman(foot: Vector2) -> void:
	var c := _land
	c.draw_set_transform(foot, 0.0, Vector2.ONE * 0.86)
	_fill(c, _ellipse(Vector2(0, -26), Vector2(30, 27)), SNOW, SNOW_SHADE, 1.5)
	_fill(c, _ellipse(Vector2(0, -70), Vector2(22, 21)), SNOW, SNOW_SHADE, 1.5)
	_fill(c, _ellipse(Vector2(0, -104), Vector2(16, 15)), SNOW, SNOW_SHADE, 1.5)
	c.draw_polyline(PackedVector2Array([Vector2(-20, -74), Vector2(-42, -86), Vector2(-50, -84)]), Color("5c3a24"), 2.6, true)
	for button in [-80.0, -68.0, -56.0]:
		_disc(c, Vector2(0, button), 2.4, Color("2a2a2a"))
	_disc(c, Vector2(-6, -108), 2.2, Color("2a2a2a"))
	_disc(c, Vector2(6, -108), 2.2, Color("2a2a2a"))
	_fill(c, PackedVector2Array([Vector2(-1, -103), Vector2(17, -100), Vector2(-1, -99)]), Color("ff8c2a"))
	_fill(c, _rounded_rect(Rect2(-17, -93, 34, 8), 4.0), RED)
	c.draw_rect(Rect2(-17, -121, 34, 5), Color("1f1f1f"))
	c.draw_rect(Rect2(-11, -143, 22, 23), Color("1f1f1f"))
	c.draw_rect(Rect2(-11, -127, 22, 4), RED)
	c.draw_set_transform(Vector2.ZERO)


func _draw_land_life() -> void:
	if not _laid_out():
		return
	var c := _land_life
	# Smoke from the chimney
	var chimney := Vector2(_house_x() + 52.0, size.y - 52.0 - 192.0)
	for i in 7:
		var age := fmod(_time * 0.28 + i / 7.0, 1.0)
		var at := chimney + Vector2(age * 34.0 + sin(age * 7.0 + i) * 6.0, -age * 110.0)
		_disc(c, at, 6.0 + age * 16.0, Color(0.85, 0.88, 0.97, 0.32 * (1.0 - age)))
	# The tree's lights and star
	for light in _tree_lights:
		var color: Color = BULB_COLORS[light.color % BULB_COLORS.size()]
		var lit: float = 0.5 + 0.5 * sin(_time * 3.4 + light.color * 1.9)
		_glow(c, light.at, 13.0, color, 0.35 + lit * 0.9)
	for light in _tree_lights:
		var color: Color = BULB_COLORS[light.color % BULB_COLORS.size()]
		var lit: float = 0.5 + 0.5 * sin(_time * 3.4 + light.color * 1.9)
		_disc(c, light.at, 3.3, color.lerp(Color.WHITE, lit * 0.45))
	var top := _tree_star()
	var pulse := 0.5 + 0.5 * sin(_time * 2.6)
	_glow(c, top, 46.0 + pulse * 10.0, GOLD, 0.6 + pulse * 0.5)
	for ray in 8:
		var a := _time * 0.35 + TAU * ray / 8.0
		c.draw_line(top + Vector2.from_angle(a) * 24.0, top + Vector2.from_angle(a) * (40.0 + pulse * 10.0), Color(1, 0.92, 0.6, 0.35), 2.0, true)
	# The snowman waves, and his scarf's end blows about
	c.draw_set_transform(_snowman_foot(), 0.0, Vector2.ONE * 0.86)
	var wave := sin(_time * 3.0) * 0.3
	var shoulder := Vector2(20, -74)
	var elbow := shoulder + Vector2.from_angle(-0.7 + wave) * 22.0
	c.draw_line(shoulder, elbow, Color("5c3a24"), 2.6, true)
	c.draw_line(elbow, elbow + Vector2.from_angle(-1.2 + wave) * 10.0, Color("5c3a24"), 2.6, true)
	var flutter := sin(_time * 4.0) * 3.0
	c.draw_primitive(PackedVector2Array([Vector2(8, -88), Vector2(14, -70 + flutter), Vector2(22, -72 + flutter), Vector2(16, -88)]), PackedColorArray([RED]), PackedVector2Array())
	c.draw_line(Vector2(13, -76 + flutter * 0.6), Vector2(20, -77 + flutter * 0.6), Color.WHITE, 2.0)
	c.draw_set_transform(Vector2.ZERO)
	_draw_snow_layer(c, 1)


# ---------- snow ----------

const SNOW_LAYERS := [
	{"count": 70, "size": [1.0, 1.8], "speed": [18.0, 32.0], "alpha": 0.55},
	{"count": 55, "size": [2.0, 3.0], "speed": [32.0, 55.0], "alpha": 0.8},
	{"count": 26, "size": [3.2, 5.0], "speed": [55.0, 85.0], "alpha": 0.92},
]


func _make_snow() -> void:
	for layer in SNOW_LAYERS.size():
		var spec: Dictionary = SNOW_LAYERS[layer]
		for i in spec.count:
			_snow.append({
				"layer": layer,
				"at": Vector2(_rng.randf(), _rng.randf()),
				"size": _rng.randf_range(spec.size[0], spec.size[1]),
				"speed": _rng.randf_range(spec.speed[0], spec.speed[1]),
				"sway": _rng.randf_range(0.6, 1.6),
				"phase": _rng.randf() * TAU,
				"crystal": layer == 2 and i % 3 == 0,
			})


func _move_snow(delta: float) -> void:
	if not _laid_out():
		return
	for flake in _snow:
		var at: Vector2 = flake.at
		at.y += flake.speed * delta / size.y
		at.x += (sin(_time * flake.sway + flake.phase) * 14.0 + 6.0) * delta / size.x
		if at.y > 1.02:
			at = Vector2(_rng.randf(), -0.02)
		at.x = fposmod(at.x, 1.0)
		flake.at = at


func _draw_snow_layer(canvas: CanvasItem, layer: int) -> void:
	var alpha: float = SNOW_LAYERS[layer].alpha
	if layer == 2:
		for flake in _snow:
			if flake.layer == 2 and not flake.crystal:
				_glow(canvas, flake.at * size, flake.size * 2.4, Color(1, 1, 1, 0.45))
	for flake in _snow:
		if flake.layer != layer:
			continue
		var at: Vector2 = flake.at * size
		if flake.crystal:
			var spin: float = _time * 0.8 + flake.phase
			var arm: float = flake.size * 1.8
			for k in 3:
				var direction := Vector2.from_angle(spin + PI * k / 3.0) * arm
				canvas.draw_line(at - direction, at + direction, Color(1, 1, 1, alpha), 1.4, true)
		_disc(canvas, at, 1.4 if flake.crystal else flake.size, Color(1, 1, 1, alpha))


# ---------- the logo's hat ----------

func _draw_hat() -> void:
	if _hat.size.x < 1.0:
		return
	var c := _hat
	c.draw_set_transform(Vector2.ZERO, 0.0, _hat.size / LOGO_PIXELS)
	# On the Jack's head, over his own red cap
	var cone := PackedVector2Array([Vector2(578, 212), Vector2(606, 150), Vector2(650, 118), Vector2(712, 124), Vector2(742, 160), Vector2(724, 176), Vector2(688, 156), Vector2(668, 196)])
	_fill(c, cone, RED, DARK_RED, 4.0)
	_fill(c, PackedVector2Array([Vector2(612, 158), Vector2(650, 128), Vector2(700, 132), Vector2(660, 146)]), Color(1, 1, 1, 0.18))
	c.draw_circle(Vector2(738, 178), 20.0, Color.WHITE, true, -1.0, true)
	c.draw_circle(Vector2(732, 172), 7.0, Color(0.9, 0.93, 1.0), true, -1.0, true)
	_fill(c, _rounded_rect(Rect2(566, 194, 118, 30), 15.0), Color.WHITE, Color("d9e1f0"), 3.0)
	# Holly on the banner's corner
	var holly := Vector2(62, 452)
	for leaf in [[Vector2(-20, -6), -0.5], [Vector2(18, -8), 0.6]]:
		_fill(c, _ellipse(holly + leaf[0], Vector2(26, 11), leaf[1]), Color("1f8a46"), Color("125c2e"), 3.0)
	for berry in [Vector2(-6, -14), Vector2(6, -16), Vector2(0, -4)]:
		c.draw_circle(holly + berry, 8.0, Color("e01e1e"), true, -1.0, true)
		c.draw_circle(holly + berry + Vector2(-2.5, -2.5), 2.5, Color(1, 1, 1, 0.7), true, -1.0, true)
	c.draw_set_transform(Vector2.ZERO)


# ---------- the string of lights ----------

# The lights hang from hooks along the top; the wire sags between them
func _bulbs() -> Array[Dictionary]:
	var bulbs: Array[Dictionary] = []
	var hooks := maxi(4, int(size.x / 230.0))
	var span := size.x / hooks
	for hook in hooks:
		for b in 5:
			var f := (b + 0.5) / 5.0
			var at := Vector2(span * (hook + f), 6.0 + sin(f * PI) * 30.0)
			var angle := Vector2(span / PI, 30.0 * cos(f * PI)).angle()
			bulbs.append({"at": at, "angle": angle, "center": at + Vector2(0, 11.0).rotated(angle), "index": bulbs.size()})
	return bulbs


func _draw_wire() -> void:
	if not _laid_out():
		return
	var c := _wire
	var hooks := maxi(4, int(size.x / 230.0))
	var span := size.x / hooks
	var wire := PackedVector2Array()
	for hook in hooks:
		for s in 19:
			var f := float(s) / 18.0
			wire.append(Vector2(span * (hook + f), 6.0 + sin(f * PI) * 30.0))
	c.draw_polyline(wire, Color("0f2a17"), 2.6, true)
	for bulb in _bulbs():
		var color: Color = BULB_COLORS[bulb.index % BULB_COLORS.size()]
		c.draw_set_transform(bulb.at, bulb.angle)
		c.draw_rect(Rect2(-3, 0, 6, 5), Color("2b3b2e"))
		_fill(c, _ellipse(Vector2(0, 11), Vector2(5.0, 8.0)), color.darkened(0.45), color.darkened(0.6), 1.0)
		c.draw_set_transform(Vector2.ZERO)


# ---------- the greeting, the bar and the lights shining ----------

func _bar_rect() -> Rect2:
	return Rect2(size.x / 2.0 - BAR_WIDTH / 2.0, _middle() + BAR_Y, BAR_WIDTH, 24.0)


# The bar's frame and the holly at its start: they never move
func _draw_track() -> void:
	if not _laid_out():
		return
	var c := _track
	var track := _bar_rect()
	_fill(c, _rounded_rect(track.grow(3.0), 15.0), Color(0.04, 0.07, 0.2, 0.78), Color(1, 1, 1, 0.75), 2.0)
	var holly := Vector2(track.position.x - 6.0, track.get_center().y)
	for leaf in [[Vector2(-10, -4), -0.6], [Vector2(-8, 9), 0.5]]:
		_fill(c, _ellipse(holly + leaf[0], Vector2(12, 5), leaf[1]), Color(0.12, 0.55, 0.27), Color(0.07, 0.36, 0.18), 1.2)
	for berry in [Vector2(0, -2), Vector2(4, 5), Vector2(-4, 4)]:
		c.draw_circle(holly + berry, 3.6, Color(0.88, 0.12, 0.12), true, -1.0, true)


# The candy-cane fill: one shape, its stripes a repeating picture that slides along
func _draw_bar_fill() -> void:
	if not _laid_out():
		return
	var track := _bar_rect()
	var filled := track.size.x * _shown_progress
	if filled <= 2.0:
		return
	var rect := Rect2(track.position, Vector2(maxf(filled, track.size.y), track.size.y))
	var shape := _rounded_rect(rect, 12.0, 4)
	var slide := _time * 38.0
	var uvs := PackedVector2Array()
	for point in shape:
		uvs.append((point - track.position - Vector2(slide, 0)) / 44.0)
	_bar_fill.draw_polygon(shape, PackedColorArray([Color.WHITE]), uvs, _stripes)
	if rect.size.x > 16.0:
		_bar_fill.draw_rect(Rect2(rect.position + Vector2(6, 3), Vector2(rect.size.x - 12, 6)), Color(1, 1, 1, 0.25))


func _draw_front() -> void:
	if not _laid_out():
		return
	_draw_lights_shining()
	_draw_greeting()
	_draw_bar_words()
	_draw_snow_layer(_front, 2)


# The bulbs light in turn along the string
func _draw_lights_shining() -> void:
	var c := _front
	var bulbs := _bulbs()
	for bulb in bulbs:
		var color: Color = BULB_COLORS[bulb.index % BULB_COLORS.size()]
		var lit := clampf(0.5 + 0.8 * sin(_time * 3.0 - bulb.index * 0.55), 0.0, 1.0)
		_glow(c, bulb.center, 22.0, color, lit * 1.1)
	for bulb in bulbs:
		var color: Color = BULB_COLORS[bulb.index % BULB_COLORS.size()]
		var lit := clampf(0.5 + 0.8 * sin(_time * 3.0 - bulb.index * 0.55), 0.0, 1.0)
		if lit > 0.05:
			_disc(c, bulb.center, 5.2, Color(color.lightened(0.25), lit))
	for bulb in bulbs:
		var lit := clampf(0.5 + 0.8 * sin(_time * 3.0 - bulb.index * 0.55), 0.0, 1.0)
		if lit > 0.05:
			_disc(c, bulb.center + Vector2(-1.6, -3).rotated(bulb.angle), 1.6, Color(1, 1, 1, 0.35 + 0.5 * lit))


func _draw_greeting() -> void:
	var c := _front
	var font: Font = Ui.bold_font
	var font_size := 66
	var widths: Array[float] = []
	var total := 0.0
	for i in GREETING.length():
		var w := font.get_char_size(GREETING.unicode_at(i), font_size).x
		widths.append(w)
		total += w
	var baseline := _middle() + 466.0
	var shimmer := fmod(_time * 0.45, 1.6) - 0.3  # a band of light crossing the words
	var since := _since_open()
	var landed := since > 0.4 + GREETING.length() * 0.065 + 0.6
	# Where each letter is and how it looks: dropping in with a bounce, then floating on a wave
	var letters: Array[Dictionary] = []
	var x := size.x / 2.0 - total / 2.0
	for i in GREETING.length():
		var t := clampf((since - 0.4 - i * 0.065) / 0.55, 0.0, 1.0)
		var drop := (1.0 - _bounce(t)) * -70.0
		var wave := sin(_time * 2.2 - i * 0.38) * 4.0 * t
		var light := clampf(1.0 - absf(float(i) / GREETING.length() - shimmer) * 5.0, 0.0, 1.0)
		letters.append({"letter": GREETING.substr(i, 1), "x": x, "width": widths[i], "y": baseline + drop + wave, "t": t, "light": light, "index": i})
		x += widths[i]
	if landed:
		# Every letter in: three passes, each drawn in one go
		for l in letters:
			c.draw_char_outline(font, Vector2(l.x, l.y), l.letter, font_size, 22, Color(1, 0.8, 0.3, 0.18))
		for l in letters:
			c.draw_char_outline(font, Vector2(l.x, l.y), l.letter, font_size, 11, DARK_RED)
		for l in letters:
			c.draw_char(font, Vector2(l.x, l.y), l.letter, font_size, GOLD.lerp(Color(1, 0.98, 0.88), l.light))
	else:
		for l in letters:
			if l.t <= 0.0:
				continue
			var pop: float = 0.6 + 0.4 * _back_out(l.t)
			c.draw_set_transform(Vector2(l.x + l.width / 2.0, l.y), sin(_time * 1.7 - l.index * 0.5) * 0.04 * (1.0 - l.t), Vector2.ONE * pop)
			var at := Vector2(-l.width / 2.0, 0)
			c.draw_char_outline(font, at, l.letter, font_size, 22, Color(1, 0.8, 0.3, 0.18 * l.t))
			c.draw_char_outline(font, at, l.letter, font_size, 11, Color(DARK_RED, l.t))
			c.draw_char(font, at, l.letter, font_size, Color(GOLD.lerp(Color(1, 0.98, 0.88), l.light), l.t))
		c.draw_set_transform(Vector2.ZERO)
	# Twinkles round the words once they are in
	var shown := clampf((since - 1.6) / 0.6, 0.0, 1.0)
	if shown > 0.0:
		for k in 6:
			var phase := _time * 1.3 + k * 1.7
			var at := Vector2(size.x / 2.0 + cos(k * 2.4) * (total * 0.55), baseline - 30.0 + sin(k * 1.9) * 42.0)
			var glint := maxf(0.0, sin(phase))
			_sparkle(c, at, 5.0 + 8.0 * glint, Color(1, 1, 0.9, glint * shown))
	var subtitle_alpha := clampf((since - 1.7) / 0.8, 0.0, 1.0)
	if subtitle_alpha > 0.0:
		var subtitle_at := Vector2(0, baseline + 36.0)
		c.draw_string_outline(font, subtitle_at, SUBTITLE, HORIZONTAL_ALIGNMENT_CENTER, size.x, 22, 6, Color(0.05, 0.08, 0.2, 0.7 * subtitle_alpha))
		c.draw_string(font, subtitle_at, SUBTITLE, HORIZONTAL_ALIGNMENT_CENTER, size.x, 22, Color(1, 1, 1, 0.92 * subtitle_alpha))


func _bounce(t: float) -> float:
	# Falls and bounces twice before it rests (easeOutBounce)
	if t < 1.0 / 2.75:
		return 7.5625 * t * t
	if t < 2.0 / 2.75:
		t -= 1.5 / 2.75
		return 7.5625 * t * t + 0.75
	if t < 2.5 / 2.75:
		t -= 2.25 / 2.75
		return 7.5625 * t * t + 0.9375
	t -= 2.625 / 2.75
	return 7.5625 * t * t + 0.984375


func _back_out(t: float) -> float:
	var s := 1.70158
	t -= 1.0
	return t * t * ((s + 1.0) * t + s) + 1.0


# What is happening, how far, and a twinkle riding the end of the bar
func _draw_bar_words() -> void:
	var c := _front
	var font: Font = Ui.bold_font
	var appear := clampf((_since_open() - 0.2) / 0.5, 0.0, 1.0)
	if appear <= 0.0:
		return
	var track := _bar_rect()
	var label := "Ready!" if _shown_progress >= 0.999 else status + ".".repeat(1 + int(_time * 2.5) % 3)
	var label_at := Vector2(track.position.x + 4.0, track.position.y - 12.0)
	var shadow := Color(0.03, 0.05, 0.16, 0.75 * appear)
	c.draw_string_outline(font, label_at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 21, 6, shadow)
	c.draw_string(font, label_at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 21, Color(1, 1, 1, appear))
	var percent := "%d%%" % roundi(_shown_progress * 100.0)
	c.draw_string_outline(font, Vector2(track.position.x, label_at.y), percent, HORIZONTAL_ALIGNMENT_RIGHT, BAR_WIDTH - 4.0, 21, 6, shadow)
	c.draw_string(font, Vector2(track.position.x, label_at.y), percent, HORIZONTAL_ALIGNMENT_RIGHT, BAR_WIDTH - 4.0, 21, Color(GOLD, appear))
	var filled := track.size.x * _shown_progress
	if filled > 2.0:
		var tip := Vector2(track.position.x + filled, track.get_center().y)
		_glow(c, tip, 24.0, GOLD, 0.9 * appear)
		_sparkle(c, tip, 14.0 + 3.0 * sin(_time * 8.0), Color(1, 0.96, 0.7, appear), _time * 2.0)
