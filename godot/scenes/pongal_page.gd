class_name PongalPage
extends Control
## The Pongal page: Tamil Nadu's harvest festival, 14 and 15 January 2027. It shows when the game
## is opened during the festival (by the phone's calendar, see is_on), after the loading screen
## and before the menu: the sun rising over the paddy fields, the Pongal pot boiling over on its
## hearth in front of two crossed sugarcanes, a kolam drawing itself on the ground round it, mango
## leaves and marigolds strung across the top, petals in the air, and "HAPPY PONGAL 2027!"
## dropping in letter by letter.
##
## The festival's coins come as a card over it (PongalReward, through `show_reward`); closing
## the card sends `reward_closed`. "Let's Play" closes the page and `done` comes.
##
## Everything is drawn in code, like the cards: no pictures, and no text beyond plain letters,
## so nothing can come out as an empty box on a phone. What never moves is drawn once, in still
## layers, for each size of the screen. What moves is drawn every frame from shapes made once
## (meshes, see Shapes), placed and turned as they go: a polygon worked out afresh every frame
## costs tens of microseconds, a mesh put somewhere about one. That took the page from 45 to
## several hundred frames a second on the PC.

signal done
## The coins card was closed: `festival` is the gift's id, so the server can stop sending it.
signal reward_closed(festival: String)

const GREETING := "HAPPY PONGAL 2027!"
const CHANT := "Pongalo Pongal!"
const SUBTITLE := "Celebrate the harvest with Namma Rummy"

# A Pongal morning
const SKY_TOP := Color("f26b00")
const SKY_MID := Color("ffa22e")
const SKY_LOW := Color("ffe3a8")
const SUN := Color("fff6cf")
const SUN_GLOW := Color("ffd54f")
const TEMPLE := Color(0.78, 0.45, 0.22, 0.5)
const FIELD_FAR := Color("a5c95a")
const FIELD := Color("7cb342")
const FIELD_DARK := Color("4f7d28")
const PALM := Color("2f5e22")
const PALM_TRUNK := Color("6d4c41")
const CLAY := Color("c4602c")
const CLAY_DARK := Color("86361a")
const CLAY_LIGHT := Color("e58650")
const RICE := Color("fffbf2")
const RICE_SHADE := Color("e6d9c2")
const CANE := Color("5b2245")
const CANE_LIGHT := Color("94457a")
const CANE_NODE := Color("2e0f27")
const LEAF := Color("4caf50")
const LEAF_DARK := Color("2e7d32")
const MANGO_LEAF := Color("2e7d32")
const MANGO_LEAF_LIGHT := Color("5aa83e")
const MARIGOLD := Color("ff9100")
const MARIGOLD_YELLOW := Color("ffc400")
const TURMERIC := Color("ffcf26")
const TURMERIC_ROOT := Color("c58b12")
const TWINE := Color("8d6e63")
const KOLAM := Color("fffdf6")
const KOLAM_COLORS: Array[Color] = [Color("e53935"), Color("ffb300"), Color("d81b60"), Color("43a047"), Color("8e24aa"), Color("1e88e5")]
const FLAME := Color("ff6d00")
const FLAME_CORE := Color("ffe94d")
const STONE := Color("8f7d6b")
const STONE_DARK := Color("5f5045")
const TITLE := Color("ffe680")
const TITLE_EDGE := Color("7a1c00")
const PETAL_COLORS: Array[Color] = [Color("ff9100"), Color("ffc400"), Color("ff6d00"), Color("ffd740"), Color("e53935")]

const LETTER_START := 0.5  # the first letter of the greeting starts to drop
const LETTER_GAP := 0.07  # and each next one this much later
const LETTER_FALL := 0.5
const CHANT_AT := 1.9
const SUBTITLE_AT := 2.2
const KOLAM_START := 0.3
const KOLAM_SECONDS := 3.4  # the kolam takes this long to draw itself
const BUTTON_AT := 2.6  # "Let's Play" comes
const REWARD_AT := 3.8  # a gift that arrives sooner waits until the page has been seen
const PETALS := 46
const TITLE_SIZE := 80

var _time := 0.0
var _rng := RandomNumberGenerator.new()
var _petals: Array[Dictionary] = []
var _grains: Array[Dictionary] = []  # rice jumping out of the pot
var _grain_due := 0.6
var _landed := false  # the whole greeting is down
var _closing := false
var _kolam_drawn := false  # the kolam is complete: its layer is still from then on
var _pending_gift: Dictionary = {}
var _reward: PongalReward
var _title_width := -1.0  # the greeting's width at TITLE_SIZE, measured once
var _built_for := Vector2.ZERO  # the size of the screen the shapes below were made for

# Shapes made once by _build. The white ones are tinted when drawn.
var _rays: ArrayMesh
var _round: ArrayMesh  # a white circle of radius 1
var _petal: ArrayMesh  # a white petal of radius 1
var _flame: ArrayMesh  # a white flame 2 wide and 1 high, standing on the origin
var _spark: ArrayMesh  # a white four-pointed star of radius 1
var _grain: ArrayMesh
var _mango_leaves: Array[ArrayMesh] = []  # hanging along +x from the origin, two shades
var _marigolds: Array[ArrayMesh] = []  # radius 1: orange, yellow
var _cane_leaves: Array[Dictionary] = []  # {mesh, at, phase}: each sugarcane leaf, swaying from `at`

var _still: Array[Control] = []  # drawn once for each size of the screen
var _sun: Control  # the rays turning
var _kolam: Control  # drawn each frame only while the kolam draws itself
var _leaves: Control  # sugarcane leaves in the wind
var _fire: Control
var _boil: Control  # the pot boiling over, steam, rice jumping
var _garland: Control  # mango leaves and marigolds
var _front: Control  # the greeting and the petals
var _button: Button


func _init() -> void:
	name = "PongalPage"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_still.append(_layer("Sky", _draw_sky))
	_sun = _layer("Sun", _draw_sun)
	_still.append(_layer("SunDisc", _draw_sun_disc))
	_still.append(_layer("Land", _draw_land))
	_kolam = _layer("Kolam", _draw_kolam)
	_still.append(_layer("Canes", _draw_canes))
	_leaves = _layer("CaneLeaves", _draw_cane_leaves)
	_still.append(_layer("HearthBack", _draw_hearth_back))
	_fire = _layer("Fire", _draw_fire)
	_still.append(_layer("Pot", _draw_pot))
	_boil = _layer("Boil", _draw_boil)
	_still.append(_layer("HearthFront", _draw_hearth_front))
	_still.append(_layer("Rope", _draw_rope))
	_garland = _layer("Garland", _draw_garland)
	_front = _layer("Front", _draw_front)

	_button = Button.new()
	_button.name = "LetsPlayButton"
	_button.text = "LET'S PLAY"
	_button.anchor_left = 1.0
	_button.anchor_right = 1.0
	_button.anchor_top = 1.0
	_button.anchor_bottom = 1.0
	_button.offset_left = -290.0
	_button.offset_right = -40.0
	_button.offset_top = -100.0
	_button.offset_bottom = -32.0
	_button.visible = false
	_button.pressed.connect(close)
	add_child(_button)


func _ready() -> void:
	_rng.randomize()
	_button.add_theme_font_override("font", Ui.bold_font)
	_button.add_theme_font_size_override("font_size", 30)
	Ui.tint_button(_button, Ui.ORANGE)
	for i in PETALS:
		_petals.append(_new_petal(true))
	Sound.play("whoosh")


## True on 14 and 15 January 2027 by the phone's calendar (`date` as Time.get_date_dict_from_system
## gives it; empty for today), the same question ChristmasLoading.is_on answers. The coins go by
## the server's clock (Indian time), so their gift can come on another day by the phone's: then
## it gets its card alone (PongalReward.from_gift), not the page.
static func is_on(date: Dictionary = {}) -> bool:
	var day := date if not date.is_empty() else Time.get_date_dict_from_system()
	return int(day.get("year", 0)) == 2027 and int(day.get("month", 0)) == 1 and int(day.get("day", 0)) in [14, 15]


## Shows the card with the festival's coins: `gift` as the server sent it, with festival, coins,
## balance, title and message. One that comes before the greeting is down waits for it; one that
## comes while the card is up is that gift again, told on a new connection. False when the page
## is already going (Let's Play was pressed): the gift needs a page of its own.
func show_reward(gift: Dictionary) -> bool:
	if _closing:
		return false
	if not is_instance_valid(_reward):
		_pending_gift = gift
	return true


## True while the coins card is up.
func showing_reward() -> bool:
	return is_instance_valid(_reward)


## Fades the page out; `done` comes when it has gone.
func close() -> void:
	if _closing or is_instance_valid(_reward):
		return
	_closing = true
	_button.disabled = true
	Sound.play("whoosh")
	var tween := create_tween()
	tween.tween_property(self, "modulate:a", 0.0, 0.35)
	tween.tween_callback(done.emit)


func _process(delta: float) -> void:
	if size != _built_for and size.x > 0.0 and size.y > 0.0:
		_build()
	_time += delta
	_move_petals(delta)
	_move_grains(delta)
	if not _landed and _time >= LETTER_START + (GREETING.length() - 1) * LETTER_GAP + LETTER_FALL:
		_landed = true
		Sound.play("sparkle")
	if not _button.visible and _time >= BUTTON_AT and not _closing:
		_button.visible = true
		Ui.pop_in(_button)
	if not _pending_gift.is_empty() and _time >= REWARD_AT and not _closing:  # not as it fades out
		_open_reward(_pending_gift)
		_pending_gift = {}
	if not _kolam_drawn:
		_kolam.queue_redraw()
		_kolam_drawn = _time >= KOLAM_START + KOLAM_SECONDS  # this last drawing is the whole kolam
	for layer: Control in [_sun, _leaves, _fire, _boil, _garland, _front]:
		layer.queue_redraw()


func _open_reward(gift: Dictionary) -> void:
	_reward = PongalReward.from_gift(gift)
	_reward.collected.connect(_on_reward_collected.bind(_reward.festival))
	add_child(_reward)


func _on_reward_collected(festival: String) -> void:
	reward_closed.emit(festival)


# A layer the size of the page that draws with `painter`.
func _layer(layer_name: String, painter: Callable) -> Control:
	var layer := Control.new()
	layer.name = layer_name
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.draw.connect(painter.bind(layer))
	add_child(layer)
	return layer


# The shapes that move, made for this size of the screen; the still layers are drawn again.
func _build() -> void:
	_built_for = size
	_round = Shapes.new().polygon(ellipse(Vector2.ZERO, 1.0, 1.0, 20), Color.WHITE).build()
	_petal = Shapes.new().polygon(ellipse(Vector2.ZERO, 1.0, 0.55, 10), Color.WHITE).build()
	_flame = Shapes.new().polygon(PackedVector2Array([
		Vector2(-1.0, 0.0), Vector2(-0.6, -0.45), Vector2(0.0, -1.0), Vector2(0.6, -0.45), Vector2(1.0, 0.0),
	]), Color.WHITE).build()
	_spark = Shapes.new().polygon(sparkle(Vector2.ZERO, 1.0), Color.WHITE).build()
	_grain = Shapes.new().polygon(ellipse(Vector2.ZERO, 3.6, 2.0, 8), RICE).build()

	var rays := Shapes.new()
	var reach := size.y * 0.8
	for i in 20:
		var angle := TAU * i / 20.0
		var length := reach * (1.0 if i % 2 == 0 else 0.7)
		rays.triangle(
			PackedVector2Array([Vector2.ZERO, Vector2.from_angle(angle - 0.055) * length, Vector2.from_angle(angle + 0.055) * length]),
			PackedColorArray([Color(SUN_GLOW, 0.34), Color(SUN_GLOW, 0.0), Color(SUN_GLOW, 0.0)]))
	_rays = rays.build()

	_mango_leaves.clear()
	for shade: Color in [MANGO_LEAF, MANGO_LEAF_LIGHT]:
		_mango_leaves.append(Shapes.new()
			.polygon(leaf_polygon(Vector2.ZERO, 0.0, 64.0, 22.0), shade)
			.strip(PackedVector2Array([Vector2.ZERO, Vector2(54.0, 0.0)]), PackedFloat32Array([1.6, 0.6]), Color(0.9, 1.0, 0.75, 0.45))
			.build())
	_marigolds.clear()
	for color: Color in [MARIGOLD, MARIGOLD_YELLOW]:
		var flower := Shapes.new().polygon(ellipse(Vector2.ZERO, 1.0, 1.0, 16), color.darkened(0.28))
		for k in 8:
			flower.polygon(ellipse(Vector2.from_angle(TAU * k / 8.0 + 0.2) * 0.55, 0.48, 0.48, 12), color)
		flower.polygon(ellipse(Vector2.ZERO, 0.45, 0.45, 12), color.lightened(0.18))
		flower.polygon(ellipse(Vector2.ZERO, 0.16, 0.16, 8), color.darkened(0.4))
		_marigolds.append(flower.build())

	_cane_leaves.clear()
	for cane in _canes():
		_add_cane_leaves(cane)

	for layer in _still:
		layer.queue_redraw()
	_kolam.queue_redraw()


# ---------- where things stand, in a screen 720 units high ----------

func _horizon() -> float:
	return size.y * 0.56


func _pot_center() -> Vector2:
	return Vector2(size.x * 0.5, size.y * 0.7)


func _pot_radius() -> float:
	return size.y * 0.1


func _kolam_center() -> Vector2:
	return Vector2(size.x * 0.5, size.y * 0.855)


func _sun_center() -> Vector2:
	return Vector2(size.x * 0.5, _horizon() - size.y * 0.02)


# The sugarcanes: three standing at each side, and two crossed behind the pot
func _canes() -> Array[Dictionary]:
	var canes: Array[Dictionary] = []
	for side: float in [-1.0, 1.0]:
		var foot := size.x * 0.5 + side * size.x * 0.455
		for k in 3:
			canes.append({
				"base": Vector2(foot + side * (k - 1) * 18.0, size.y + 12.0),
				"length": size.y * (0.64 - k * 0.06),
				"lean": side * (-0.1 + k * 0.06),
				"width": 12.0,
			})
	for side: float in [-1.0, 1.0]:
		canes.append({
			"base": Vector2(size.x * 0.5 + side * _pot_radius() * 2.1, _kolam_center().y - 8.0),
			"length": size.y * 0.56,
			"lean": -side * 0.72,
			"width": 15.0,
		})
	return canes


# ---------- the sky, the sun and the land: still ----------

func _draw_sky(c: Control) -> void:
	var w := c.size.x
	var mid := c.size.y * 0.3
	var low := _horizon() + 2.0
	c.draw_polygon(_rect_points(0.0, 0.0, w, mid), PackedColorArray([SKY_TOP, SKY_TOP, SKY_MID, SKY_MID]))
	c.draw_polygon(_rect_points(0.0, mid, w, low), PackedColorArray([SKY_MID, SKY_MID, SKY_LOW, SKY_LOW]))
	# Long thin clouds, lit from below by the rising sun
	for cloud: Vector3 in [Vector3(0.16, 0.41, 1.0), Vector3(0.84, 0.37, 1.3), Vector3(0.62, 0.49, 0.8), Vector3(0.3, 0.51, 0.7)]:
		var at := Vector2(w * cloud.x, c.size.y * cloud.y)
		c.draw_colored_polygon(ellipse(at, 120.0 * cloud.z, 8.0 * cloud.z), Color(1.0, 0.97, 0.86, 0.38))
		c.draw_colored_polygon(ellipse(at + Vector2(40.0, -7.0) * cloud.z, 70.0 * cloud.z, 7.0 * cloud.z), Color(1.0, 0.97, 0.86, 0.32))


func _draw_sun(c: Control) -> void:
	if _rays != null:
		c.draw_mesh(_rays, null, Transform2D(_time * 0.1, _sun_center()))


func _draw_sun_disc(c: Control) -> void:
	var at := _sun_center()
	var radius := c.size.y * 0.14
	for ring: Vector2 in [Vector2(2.1, 0.1), Vector2(1.6, 0.16), Vector2(1.25, 0.28)]:
		c.draw_circle(at, radius * ring.x, Color(SUN_GLOW, ring.y))
	c.draw_circle(at, radius, SUN)
	c.draw_circle(at, radius * 0.8, Color(1.0, 1.0, 0.94, 0.6))


func _draw_land(c: Control) -> void:
	var w := c.size.x
	var h := c.size.y
	var top := _horizon()
	# The far fields, with a soft uneven edge
	var far := PackedVector2Array([Vector2(0.0, h)])
	var x := 0.0
	while x <= w + 40.0:
		far.append(Vector2(x, top - 5.0 - 4.0 * sin(x / 90.0) - 3.0 * sin(x / 37.0)))
		x += 40.0
	far.append(Vector2(x - 40.0, h))
	c.draw_colored_polygon(far, FIELD_FAR)
	# A temple tower far away, and coconut palms
	_draw_gopuram(c, Vector2(w * 0.3, top - 2.0), h * 0.12)
	_draw_palm(c, Vector2(w * 0.13, top + 4.0), h * 0.2, -0.12)
	_draw_palm(c, Vector2(w * 0.2, top + 2.0), h * 0.14, 0.1)
	_draw_palm(c, Vector2(w * 0.8, top + 3.0), h * 0.18, 0.14)
	_draw_palm(c, Vector2(w * 0.88, top + 5.0), h * 0.22, -0.08)
	# The near fields: paddy rows running to the horizon, bunds across them
	var near_top := top + h * 0.035
	c.draw_rect(Rect2(0.0, near_top, w, h - near_top), FIELD)
	var vanish := Vector2(w * 0.5, top - h * 0.05)
	for k in range(-24, 25):
		var foot := Vector2(w * 0.5 + k * 150.0, h)
		var head := vanish.lerp(foot, (near_top - vanish.y) / (h - vanish.y))
		c.draw_line(head, foot, Color(FIELD_DARK, 0.42), 3.0)
	for j in range(1, 9):
		var y := near_top + (h - near_top) * pow(j / 9.0, 1.8)
		c.draw_line(Vector2(0.0, y), Vector2(w, y), Color(FIELD_DARK, 0.18), 2.0)
	c.draw_line(Vector2(0.0, near_top), Vector2(w, near_top), Color(FIELD_DARK, 0.5), 3.0)


func _draw_gopuram(c: Control, base: Vector2, height: float) -> void:
	var width := height * 0.62
	var tiers := 5
	var tier_height := height * 0.78 / tiers
	var y := base.y
	for i in tiers:
		var below := width * (1.0 - i * 0.13)
		var above := width * (1.0 - (i + 1) * 0.13)
		c.draw_colored_polygon(PackedVector2Array([
			Vector2(base.x - below * 0.5, y), Vector2(base.x + below * 0.5, y),
			Vector2(base.x + above * 0.5, y - tier_height), Vector2(base.x - above * 0.5, y - tier_height),
		]), TEMPLE)
		y -= tier_height
		c.draw_line(Vector2(base.x - above * 0.5 - 2.0, y), Vector2(base.x + above * 0.5 + 2.0, y), Color(TEMPLE, 0.7), 2.0)
	var crown := width * (1.0 - tiers * 0.13)
	c.draw_colored_polygon(ellipse(Vector2(base.x, y - height * 0.04), crown * 0.62, height * 0.06), TEMPLE)
	for f in 3:
		var finial := base.x + (f - 1) * crown * 0.32
		c.draw_line(Vector2(finial, y - height * 0.08), Vector2(finial, y - height * 0.17), TEMPLE, 2.0)
		c.draw_circle(Vector2(finial, y - height * 0.17), 2.5, TEMPLE)


func _draw_palm(c: Control, base: Vector2, height: float, lean: float) -> void:
	var top := base + Vector2(lean * height, -height)
	var bend := base.lerp(top, 0.5) + Vector2(-lean * height * 0.4, 0.0)
	var trunk := PackedVector2Array()
	for i in 9:
		trunk.append(bezier(base, bend, top, i / 8.0))
	c.draw_polyline(trunk, PALM_TRUNK, maxf(3.0, height * 0.055), true)
	for f in 8:
		var angle := -PI * 0.5 + (f - 3.5) * 0.44
		var length := height * (0.42 if f in [0, 7] else 0.5)
		var points := PackedVector2Array()
		var widths := PackedFloat32Array()
		for i in 7:
			var s := i / 6.0
			points.append(top + Vector2.from_angle(angle) * length * s + Vector2(0.0, length * 0.6 * s * s))
			widths.append(length * 0.16 * sin(PI * minf(s * 1.15, 1.0)))
		_strip(c, points, widths, PALM)
	c.draw_circle(top + Vector2(-3.0, 3.0), height * 0.035, Color("4e342e"))
	c.draw_circle(top + Vector2(4.0, 4.0), height * 0.035, Color("5d4037"))


# ---------- the kolam: drawn every frame only while it draws itself ----------

func _draw_kolam(c: Control) -> void:
	var progress := clampf((_time - KOLAM_START) / KOLAM_SECONDS, 0.0, 1.0)
	if progress <= 0.0 or _round == null:
		return
	var center := _kolam_center()
	var rx := c.size.y * 0.46
	var ry := c.size.y * 0.1

	# The outer wavy line, traced round from the front
	var traced := clampf(progress / 0.32, 0.0, 1.0)
	var line := PackedVector2Array()
	for i in int(120 * traced) + 1:
		var a := PI * 0.5 + TAU * i / 120.0
		var reach := 1.0 + 0.045 * sin(a * 16.0)
		line.append(center + Vector2(cos(a) * reach * rx, sin(a) * reach * ry))
	if line.size() >= 2:
		c.draw_polyline(line, KOLAM, 3.0, true)

	# Twelve lotus petals, filled with colour one after the other. Each grows from a fifth of its
	# size, never from nothing: a petal of no size cannot be filled.
	for i in 12:
		var shown := clampf((progress - 0.26 - i * 0.034) / 0.16, 0.0, 1.0)
		if shown <= 0.0:
			continue
		var angle := TAU * i / 12.0 + PI * 0.5
		var heart := polar(0.71, angle)
		var grow := lerpf(0.2, 1.0, shown)
		var inner := polar(0.5, angle)
		var outer := polar(0.92, angle)
		var petal := PackedVector2Array()
		for s in 9:
			petal.append(bezier(inner, polar(0.71, angle - 0.27), outer, s / 8.0))
		for s in range(1, 8):
			petal.append(bezier(outer, polar(0.71, angle + 0.27), inner, s / 8.0))
		var on_ground := PackedVector2Array()
		for p in petal:
			var q := heart + (p - heart) * grow
			on_ground.append(center + Vector2(q.x * rx, q.y * ry))
		c.draw_colored_polygon(on_ground, Color(KOLAM_COLORS[i % KOLAM_COLORS.size()], shown))
		on_ground.append(on_ground[0])
		c.draw_polyline(on_ground, Color(KOLAM, shown), 2.0, true)
		# A dot between this petal and the next
		var dot := polar(0.84, angle + PI / 12.0)
		c.draw_mesh(_round, null, Transform2D(0.0, Vector2(4.0, 2.2), 0.0, center + Vector2(dot.x * rx, dot.y * ry)), Color(KOLAM, shown))

	# An eight-pointed star in the middle
	var star_shown := clampf((progress - 0.66) / 0.18, 0.0, 1.0)
	if star_shown > 0.0:
		var star := PackedVector2Array()
		for k in 16:
			var reach := (0.42 if k % 2 == 0 else 0.22) * lerpf(0.2, 1.0, star_shown)
			var p := polar(reach, TAU * k / 16.0)
			star.append(center + Vector2(p.x * rx, p.y * ry))
		c.draw_colored_polygon(star, Color(KOLAM_COLORS[1], star_shown))
		star.append(star[0])
		c.draw_polyline(star, Color(KOLAM, star_shown), 2.0, true)

	# A ring of dots outside it all, the last thing put down
	var dots_shown := clampf((progress - 0.82) / 0.18, 0.0, 1.0)
	for k in int(32 * dots_shown):
		var p := polar(1.13, PI * 0.5 + TAU * k / 32.0)
		c.draw_mesh(_round, null, Transform2D(0.0, Vector2(4.5, 2.4), 0.0, center + Vector2(p.x * rx, p.y * ry)), KOLAM)


# ---------- the sugarcanes ----------

func _draw_canes(c: Control) -> void:
	for cane in _canes():
		var base: Vector2 = cane.base
		var width: float = cane.width
		var direction := Vector2.from_angle(-PI * 0.5 + float(cane.lean))
		var top := base + direction * float(cane.length)
		c.draw_line(base, top, CANE, width)
		var across := direction.orthogonal()
		c.draw_line(base + across * width * 0.22, top + across * width * 0.22, Color(CANE_LIGHT, 0.75), width * 0.22)
		for j in range(1, int(float(cane.length) / 38.0) + 1):
			var at := base + direction * (j * 38.0)
			c.draw_line(at - across * width * 0.62, at + across * width * 0.62, CANE_NODE, 3.0)
			c.draw_line(at - across * width * 0.5 - direction * 3.0, at + across * width * 0.5 - direction * 3.0, Color(CANE_LIGHT, 0.5), 1.5)


# The long leaves of a cane, four from its top and one each side from the joint below, each
# made as it hangs at rest; in the wind they turn a little about where they grow.
func _add_cane_leaves(cane: Dictionary) -> void:
	var base: Vector2 = cane.base
	var length: float = cane.length
	var lean: float = cane.lean
	var width: float = cane.width
	var direction := Vector2.from_angle(-PI * 0.5 + lean)
	var top := base + direction * length
	for k in 6:
		var start := top if k < 4 else top - direction * 30.0
		var spread := (k - 1.5) * 0.5 if k < 4 else (-1.0 if k == 4 else 1.0) * 1.1
		var angle := -PI * 0.5 + lean + spread
		var leaf_length := length * (0.32 if k < 4 else 0.26)
		var points := PackedVector2Array()
		var widths := PackedFloat32Array()
		for i in 9:
			var s := i / 8.0
			points.append(Vector2.from_angle(angle) * leaf_length * s + Vector2(0.0, leaf_length * 0.55 * s * s))
			widths.append(width * 0.75 * sin(PI * minf(0.15 + s, 1.0)) * (1.0 - s * 0.6))
		_cane_leaves.append({
			"mesh": Shapes.new().strip(points, widths, LEAF if k % 2 == 0 else LEAF_DARK).build(),
			"at": start,
			"phase": k * 0.9 + base.x * 0.01,
		})


func _draw_cane_leaves(c: Control) -> void:
	for leaf in _cane_leaves:
		c.draw_mesh(leaf.mesh, null, Transform2D(sin(_time * 1.8 + float(leaf.phase)) * 0.1, leaf.at))


# ---------- the hearth, the fire and the pot ----------

func _draw_hearth_back(c: Control) -> void:
	var pot := _pot_center()
	var r := _pot_radius()
	c.draw_colored_polygon(ellipse(pot + Vector2(0.0, r * 1.28), r * 1.6, r * 0.24), Color(0.0, 0.0, 0.0, 0.22))
	_stone(c, pot + Vector2(0.0, r * 0.95), Vector2(r * 0.5, r * 0.28), STONE_DARK)


func _draw_hearth_front(c: Control) -> void:
	var pot := _pot_center()
	var r := _pot_radius()
	_stone(c, pot + Vector2(-r * 0.86, r * 1.06), Vector2(r * 0.42, r * 0.32), STONE)
	_stone(c, pot + Vector2(r * 0.86, r * 1.06), Vector2(r * 0.42, r * 0.32), STONE)


func _stone(c: Control, at: Vector2, half: Vector2, color: Color) -> void:
	c.draw_colored_polygon(ellipse(at, half.x, half.y), color.darkened(0.25))
	c.draw_colored_polygon(ellipse(at - Vector2(half.x * 0.08, half.y * 0.12), half.x * 0.9, half.y * 0.82), color)
	c.draw_colored_polygon(ellipse(at - Vector2(half.x * 0.35, half.y * 0.4), half.x * 0.3, half.y * 0.22), color.lightened(0.25))


func _draw_fire(c: Control) -> void:
	if _flame == null:
		return
	var r := _pot_radius()
	var base := _pot_center() + Vector2(0.0, r * 1.24)
	c.draw_mesh(_round, null, Transform2D(0.0, Vector2.ONE * r * 0.8, 0.0, base + Vector2(0.0, -r * 0.2)),
		Color(1.0, 0.55, 0.1, 0.16 + 0.06 * sin(_time * 9.0)))
	for k in 5:
		var at := base + Vector2((k - 2) * r * 0.24, 0.0)
		var height := r * (0.62 + 0.18 * sin(_time * 7.0 + k * 1.9) + 0.1 * sin(_time * 13.0 + k))
		var sway := sin(_time * 5.0 + k) * 0.12
		c.draw_mesh(_flame, null, Transform2D(0.0, Vector2(r * 0.14, height), sway, at), FLAME)
		c.draw_mesh(_flame, null, Transform2D(0.0, Vector2(r * 0.077, height * 0.55), sway, at), FLAME_CORE)


func _draw_pot(c: Control) -> void:
	var at := _pot_center()
	var r := _pot_radius()
	# The round clay body, darker towards its right and bottom
	c.draw_circle(at, r, CLAY_DARK)
	c.draw_circle(at + Vector2(-r * 0.1, -r * 0.08), r * 0.9, CLAY)
	c.draw_colored_polygon(ellipse(at + Vector2(-r * 0.44, -r * 0.3), r * 0.15, r * 0.3), Color(CLAY_LIGHT, 0.75))

	# The painted band: a kolam line round the belly, white dots and red kumkum dots
	var band := PackedVector2Array()
	for i in 41:
		var a := PI * i / 40.0
		band.append(at + Vector2(cos(a) * r * 0.97, r * 0.05 + sin(a) * r * 0.2 + sin(a * 14.0) * r * 0.045))
	c.draw_polyline(band, RICE, 3.0, true)
	for i in 9:
		var a := PI * (i + 0.5) / 9.0
		var dot := at + Vector2(cos(a) * r * 0.86, r * 0.2 + sin(a) * r * 0.2)
		c.draw_circle(dot, r * 0.045, RICE)
		c.draw_circle(dot + Vector2(0.0, -r * 0.3), r * 0.035, Color("d50000"))
	var shoulder := PackedVector2Array()
	for i in 31:
		var a := PI * i / 30.0
		shoulder.append(at + Vector2(cos(a) * r * 0.78, -r * 0.55 + sin(a) * r * 0.12))
	c.draw_polyline(shoulder, Color(RICE, 0.85), 2.0, true)

	# The neck and the rim
	var neck_low := at.y - r * 0.8
	var neck_high := at.y - r * 1.0
	c.draw_colored_polygon(PackedVector2Array([
		Vector2(at.x - r * 0.62, neck_low), Vector2(at.x + r * 0.62, neck_low),
		Vector2(at.x + r * 0.5, neck_high), Vector2(at.x - r * 0.5, neck_high),
	]), CLAY)
	c.draw_colored_polygon(ellipse(Vector2(at.x, neck_high), r * 0.66, r * 0.14), CLAY_LIGHT)

	# A turmeric plant tied round the neck, its leaves out to the left
	var tie := PackedVector2Array()
	for i in 21:
		var a := PI * i / 20.0
		tie.append(Vector2(at.x + cos(a) * r * 0.6, neck_low - r * 0.06 + sin(a) * r * 0.08))
	c.draw_polyline(tie, TURMERIC, 4.0, true)
	var knot := Vector2(at.x - r * 0.52, neck_low - r * 0.02)
	for k in 3:
		var angle := PI + 0.55 - k * 0.42
		c.draw_colored_polygon(leaf_polygon(knot, angle, r * (1.05 - k * 0.12), r * 0.3), LEAF if k != 1 else LEAF_DARK)
		c.draw_line(knot, knot + Vector2.from_angle(angle) * r * (0.9 - k * 0.12), Color(TURMERIC, 0.55), 1.5)
	c.draw_circle(knot + Vector2(4.0, 5.0), r * 0.09, TURMERIC_ROOT)
	c.draw_circle(knot + Vector2(11.0, 7.0), r * 0.07, TURMERIC_ROOT.lightened(0.15))


# The rice and milk boiling up over the rim and running down the pot: "Pongalo Pongal!"
func _draw_boil(c: Control) -> void:
	if _round == null:
		return
	var r := _pot_radius()
	var rim := Vector2(_pot_center().x, _pot_center().y - r)
	var swell := 0.5 + 0.5 * sin(_time * 1.1)
	var height := r * (0.22 + 0.3 * swell)
	var spill := fposmod(_time * 0.3, 1.0)
	var run := r * 0.95 * smoothstep(0.05, 0.7, spill)
	var fade := 1.0 - smoothstep(0.86, 1.0, spill)
	for drip: Vector3 in [Vector3(-0.56, 0.0, -1.0), Vector3(-0.2, 0.35, 0.0), Vector3(0.3, 0.15, 0.0), Vector3(0.58, 0.55, 1.0)]:
		var length := run * (1.0 - drip.y * 0.6)
		if length < 2.0:
			continue
		var top := rim + Vector2(drip.x * r, r * 0.06)
		var points := PackedVector2Array()
		for i in 5:
			var s := i / 4.0
			points.append(top + Vector2(drip.z * r * 0.22 * s * s, length * s))
		c.draw_polyline(points, Color(RICE_SHADE, fade), 9.0)
		c.draw_polyline(points, Color(RICE, fade), 6.0)
		c.draw_mesh(_round, null, Transform2D(0.0, Vector2.ONE * 5.0, 0.0, points[points.size() - 1] + Vector2(0.0, 2.0)), Color(RICE, fade))
	for shade_pass in 2:
		for k in 9:
			var bump := 1.0 - pow((k - 4) / 4.6, 2.0)
			var bubble := r * (0.19 + 0.05 * sin(_time * 4.0 + k * 1.7)) * (0.7 + 0.3 * bump)
			var at := rim + Vector2((k - 4) * r * 0.15, -height * bump)
			if shade_pass == 0:
				c.draw_mesh(_round, null, Transform2D(0.0, Vector2.ONE * bubble, 0.0, at + Vector2(2.0, 3.0)), RICE_SHADE)
			else:
				c.draw_mesh(_round, null, Transform2D(0.0, Vector2.ONE * bubble, 0.0, at), RICE)
	# Steam rising off it
	for k in 3:
		var phase := fposmod(_time * 0.32 + k / 3.0, 1.0)
		var at := rim + Vector2((k - 1) * r * 0.3 + sin(phase * 6.0 + k) * r * 0.2, -height - r * 0.25 - phase * r * 1.7)
		c.draw_mesh(_round, null, Transform2D(0.0, Vector2.ONE * r * (0.12 + phase * 0.34), 0.0, at),
			Color(1.0, 1.0, 1.0, 0.3 * (1.0 - phase) * minf(phase * 5.0, 1.0)))
	for grain in _grains:
		c.draw_mesh(_grain, null, Transform2D(float(grain.turn), grain.at))


# ---------- mango leaves and marigolds across the top ----------

func _draw_rope(c: Control) -> void:
	var w := c.size.x
	var rope := PackedVector2Array()
	for i in 41:
		var x := w * i / 40.0
		rope.append(Vector2(x, _rope_y(x, w)))
	c.draw_polyline(rope, TWINE, 3.0, true)


func _draw_garland(c: Control) -> void:
	if _marigolds.is_empty():
		return
	var w := c.size.x
	# The strings of marigolds hanging down both sides
	for side: float in [0.0, 1.0]:
		var x := 16.0 if side == 0.0 else w - 16.0
		var top := Vector2(x, _rope_y(x, w))
		for k in 10:
			var swing := sin(_time * 1.2 + k * 0.25 + side) * 3.0 * k / 10.0
			c.draw_mesh(_marigolds[k % 2], null, Transform2D(0.0, Vector2.ONE * 12.0, 0.0, top + Vector2(swing, 16.0 + k * 27.0)))
	# Mango leaves along the rope, a marigold after every fourth
	var count := int(w / 44.0) + 1
	for i in count:
		var x := 22.0 + i * 44.0
		var at := Vector2(x, _rope_y(x, w))
		c.draw_mesh(_mango_leaves[i % 2], null, Transform2D(PI * 0.5 + sin(_time * 1.4 + i * 0.6) * 0.1, at))
		if i % 4 == 2:
			var hang := at + Vector2(sin(_time * 1.4 + i) * 2.0, 30.0)
			c.draw_line(at, hang, TWINE, 1.5)
			c.draw_mesh(_marigolds[0 if i % 8 == 2 else 1], null, Transform2D(0.0, Vector2.ONE * 15.0, 0.0, hang + Vector2(0.0, 12.0)))


func _rope_y(x: float, w: float) -> float:
	var off := (x - w * 0.5) / (w * 0.5)
	return 12.0 + 22.0 * (1.0 - off * off)


# ---------- the greeting and the petals ----------

func _draw_front(c: Control) -> void:
	_draw_greeting(c)
	if _petal == null:
		return
	for petal in _petals:
		var radius: float = petal.radius
		c.draw_mesh(_petal, null, Transform2D(float(petal.turn), Vector2(radius, radius * absf(cos(float(petal.flip)))), 0.0, petal.at), petal.color)


func _draw_greeting(c: Control) -> void:
	var font: Font = Ui.bold_font
	if _title_width < 0.0:
		_title_width = font.get_string_size(GREETING, HORIZONTAL_ALIGNMENT_LEFT, -1, TITLE_SIZE).x
	var font_size := TITLE_SIZE
	if _title_width > c.size.x * 0.88:
		font_size = int(TITLE_SIZE * c.size.x * 0.88 / _title_width)
	var width := _title_width * font_size / TITLE_SIZE
	var baseline := c.size.y * 0.235
	var x := (c.size.x - width) * 0.5
	var settled := clampf((_time - LETTER_START - GREETING.length() * LETTER_GAP - LETTER_FALL) / 0.6, 0.0, 1.0)
	var shine_at := fposmod(_time * 0.45, 1.6) - 0.3  # a band of light crosses the letters now and then
	for i in GREETING.length():
		var letter := GREETING[i]
		var advance := font.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var fallen := clampf((_time - LETTER_START - i * LETTER_GAP) / LETTER_FALL, 0.0, 1.0)
		if fallen > 0.0 and letter != " ":
			var bounce := _ease_out_back(fallen)
			var middle := Vector2(x + advance * 0.5, baseline - font_size * 0.35)
			middle.y += -110.0 * (1.0 - bounce) + sin(_time * 2.2 - i * 0.5) * 4.0 * settled
			var grow := lerpf(0.3, 1.0, bounce)
			var light := clampf(1.0 - absf((x + advance * 0.5) / c.size.x - shine_at) * 9.0, 0.0, 1.0)
			var fill := TITLE.lerp(Color.WHITE, light * 0.7)
			var alpha := minf(fallen * 3.0, 1.0)
			var spot := Vector2(-advance * 0.5, font_size * 0.35)
			c.draw_set_transform(middle, sin(i * 1.7) * 0.06 * (1.0 - fallen), Vector2(grow, grow))
			c.draw_string_outline(font, spot + Vector2(3.0, 5.0), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 16, Color(0.0, 0.0, 0.0, 0.3 * alpha))
			c.draw_string_outline(font, spot, letter, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 14, Color(TITLE_EDGE, alpha))
			c.draw_string(font, spot, letter, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(fill, alpha))
		x += advance
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Sparkles round the greeting once it is down
	if settled > 0.0 and _spark != null:
		for k in 6:
			var twinkle := pow(maxf(0.0, sin(_time * 2.6 + k * 1.9)), 3.0) * settled
			if twinkle <= 0.02:
				continue
			var at := Vector2(c.size.x * 0.5 + (k - 2.5) * width * 0.21, baseline - font_size * (0.95 if k % 2 == 0 else -0.1))
			c.draw_mesh(_spark, null, Transform2D(0.0, Vector2.ONE * 12.0 * twinkle, 0.0, at), Color(1.0, 1.0, 0.9, twinkle))

	# "Pongalo Pongal!" and the line under it
	var chant := clampf((_time - CHANT_AT) / 0.5, 0.0, 1.0)
	if chant > 0.0:
		_centred_text(c, CHANT, c.size.y * 0.302, 40, Color(1.0, 1.0, 1.0, chant), Color(TITLE_EDGE, chant), 10, lerpf(0.85, 1.0, _ease_out_back(chant)))
	var line := clampf((_time - SUBTITLE_AT) / 0.5, 0.0, 1.0)
	if line > 0.0:
		_centred_text(c, SUBTITLE, c.size.y * 0.345, 22, Color(1.0, 0.98, 0.9, line), Color(TITLE_EDGE, line * 0.85), 6, 1.0)


func _centred_text(c: Control, text: String, baseline: float, font_size: int, color: Color, edge: Color, outline: int, grow: float) -> void:
	var font: Font = Ui.bold_font
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	c.draw_set_transform(Vector2(c.size.x * 0.5, baseline - font_size * 0.35), 0.0, Vector2(grow, grow))
	var spot := Vector2(-width * 0.5, font_size * 0.35)
	c.draw_string_outline(font, spot, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, outline, edge)
	c.draw_string(font, spot, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _new_petal(anywhere: bool) -> Dictionary:
	return {
		"at": Vector2(_rng.randf_range(0.0, maxf(size.x, 1280.0)), _rng.randf_range(-720.0, 0.0) if anywhere else -20.0),
		"fall": _rng.randf_range(38.0, 80.0),
		"drift": _rng.randf_range(-14.0, 22.0),
		"turn": _rng.randf_range(0.0, TAU),
		"spin": _rng.randf_range(-2.4, 2.4),
		"flip": _rng.randf_range(0.0, TAU),
		"radius": _rng.randf_range(5.0, 9.0),
		"phase": _rng.randf_range(0.0, TAU),
		"color": PETAL_COLORS[_rng.randi() % PETAL_COLORS.size()],
	}


func _move_petals(delta: float) -> void:
	for i in _petals.size():
		var petal := _petals[i]
		var at: Vector2 = petal.at
		at.y += float(petal.fall) * delta
		at.x += (float(petal.drift) + sin(_time * 1.1 + float(petal.phase)) * 26.0) * delta
		petal.at = at
		petal.turn = float(petal.turn) + float(petal.spin) * delta
		petal.flip = float(petal.flip) + delta * 2.0
		if at.y > size.y + 20.0 or at.x < -40.0 or at.x > size.x + 40.0:
			_petals[i] = _new_petal(false)


func _move_grains(delta: float) -> void:
	if _time >= _grain_due:
		_grain_due = _time + _rng.randf_range(0.18, 0.45)
		var rim := _pot_center() - Vector2(0.0, _pot_radius() * 1.2)
		_grains.append({
			"at": rim + Vector2(_rng.randf_range(-20.0, 20.0), 0.0),
			"speed": Vector2(_rng.randf_range(-70.0, 70.0), _rng.randf_range(-230.0, -150.0)),
			"turn": _rng.randf_range(0.0, TAU),
			"floor": rim.y + _pot_radius() * 0.5,
		})
	var still: Array[Dictionary] = []
	for grain in _grains:
		var speed: Vector2 = grain.speed
		speed.y += 520.0 * delta
		grain.speed = speed
		var at: Vector2 = grain.at
		at += speed * delta
		grain.at = at
		grain.turn = float(grain.turn) + 6.0 * delta
		if at.y < float(grain.floor):
			still.append(grain)
	_grains = still


func _ease_out_back(s: float) -> float:
	var c1 := 1.70158
	var c3 := c1 + 1.0
	return 1.0 + c3 * pow(s - 1.0, 3.0) + c1 * pow(s - 1.0, 2.0)


func _rect_points(left: float, top: float, right: float, bottom: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(left, top), Vector2(right, top), Vector2(right, bottom), Vector2(left, bottom)])


# A band through `points`, `widths[i]` wide at each, drawn as quads so that a band narrowing to
# nothing, or bending sharply, never trips the polygon triangulation. For the still layers.
func _strip(c: Control, points: PackedVector2Array, widths: PackedFloat32Array, color: Color) -> void:
	var colors := PackedColorArray([color, color, color, color])
	for i in points.size() - 1:
		var a := points[i]
		var b := points[i + 1]
		var normal := (b - a).orthogonal().normalized()
		c.draw_primitive(PackedVector2Array([
			a + normal * widths[i] * 0.5, b + normal * widths[i + 1] * 0.5,
			b - normal * widths[i + 1] * 0.5, a - normal * widths[i] * 0.5,
		]), colors, PackedVector2Array())


# ---------- shapes (also used by PongalReward) ----------

static func ellipse(at: Vector2, rx: float, ry: float, points: int = 24) -> PackedVector2Array:
	var shape := PackedVector2Array()
	for i in points:
		var a := TAU * i / points
		shape.append(at + Vector2(cos(a) * rx, sin(a) * ry))
	return shape


static func polar(reach: float, angle: float) -> Vector2:
	return Vector2(cos(angle), sin(angle)) * reach


static func bezier(a: Vector2, control: Vector2, b: Vector2, s: float) -> Vector2:
	return a.lerp(control, s).lerp(control.lerp(b, s), s)


## A four-pointed star of radius `reach`.
static func sparkle(at: Vector2, reach: float) -> PackedVector2Array:
	return PackedVector2Array([
		at + Vector2(0.0, -reach), at + Vector2(reach * 0.22, -reach * 0.22), at + Vector2(reach, 0.0),
		at + Vector2(reach * 0.22, reach * 0.22), at + Vector2(0.0, reach), at + Vector2(-reach * 0.22, reach * 0.22),
		at + Vector2(-reach, 0.0), at + Vector2(-reach * 0.22, -reach * 0.22),
	])


## A pointed leaf from `base` towards `angle`.
static func leaf_polygon(base: Vector2, angle: float, length: float, width: float) -> PackedVector2Array:
	var along := Vector2.from_angle(angle)
	var side := along.orthogonal()
	var shape := PackedVector2Array([base])
	for i in range(1, 8):
		var s := i / 8.0
		shape.append(base + along * length * s + side * width * 0.5 * pow(sin(PI * s), 0.75))
	shape.append(base + along * length)
	for i in range(7, 0, -1):
		var s := i / 8.0
		shape.append(base + along * length * s - side * width * 0.5 * pow(sin(PI * s), 0.75))
	return shape


## Filled shapes put together once into a mesh, which then costs one cheap draw call wherever
## and however often it is drawn (CanvasItem.draw_mesh, with a transform and a tint).
class Shapes:
	var _points := PackedVector2Array()
	var _colors := PackedColorArray()
	var _indices := PackedInt32Array()

	## A polygon that does not cross itself; one that cannot be filled is left out.
	func polygon(points: PackedVector2Array, color: Color) -> Shapes:
		var triangles := Geometry2D.triangulate_polygon(points)
		if triangles.is_empty():
			return self
		var first := _points.size()
		_points.append_array(points)
		for i in points.size():
			_colors.append(color)
		for index in triangles:
			_indices.append(first + index)
		return self

	## One triangle, a colour at each corner.
	func triangle(corners: PackedVector2Array, colors: PackedColorArray) -> Shapes:
		var first := _points.size()
		for i in 3:
			_points.append(corners[i])
			_colors.append(colors[i])
			_indices.append(first + i)
		return self

	## A band through `points`, `widths[i]` wide at each.
	func strip(points: PackedVector2Array, widths: PackedFloat32Array, color: Color) -> Shapes:
		for i in points.size() - 1:
			var a := points[i]
			var b := points[i + 1]
			var normal := (b - a).orthogonal().normalized()
			var first := _points.size()
			_points.append_array(PackedVector2Array([
				a + normal * widths[i] * 0.5, b + normal * widths[i + 1] * 0.5,
				b - normal * widths[i + 1] * 0.5, a - normal * widths[i] * 0.5,
			]))
			for k in 4:
				_colors.append(color)
			_indices.append_array(PackedInt32Array([first, first + 1, first + 2, first, first + 2, first + 3]))
		return self

	func build() -> ArrayMesh:
		var mesh := ArrayMesh.new()
		if _indices.is_empty():
			return mesh
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _points
		arrays[Mesh.ARRAY_COLOR] = _colors
		arrays[Mesh.ARRAY_INDEX] = _indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_2D_VERTICES)
		return mesh
