class_name NewYearLoading
extends Control
## The loading screen's New Year look, for 1 to 3 January 2027 by the phone's own calendar: a
## night sky over a sleeping town, the year 2026 turning into 2027 in a burst of light,
## fireworks, confetti, "HAPPY NEW YEAR 2027!", and a golden bar that fills while the game
## connects.
##
## LoadingScreen lays it over its own pieces while `is_on()` and goes on doing the connecting:
## it passes its words in `status`, moves the bar on with `set_progress`, calls `finish` when
## the game is ready, and `set_trouble` while its "can't reach the server" box is up. It stays
## at least `min_seconds()`, so the new year is seen to come. Left alone, the bar still creeps
## on by itself and never stands still.
##
## At the start of the app it takes over from the engine's boot splash, like LoadingScreen: the
## first frame is the splash's colour and logo, then night falls and the logo rises to the top.
## Everything but the logo is drawn in code, like the cards.

const FxScript := preload("res://autoload/fx.gd")
const LOGO := preload("res://assets/logo.png")

## The days it shows, both included, as year * 10000 + month * 100 + day
const FIRST_DAY := 20270101
const LAST_DAY := 20270103
const OLD_YEAR := "2026"
const NEW_YEAR := "2027"
const GREETING := "HAPPY NEW YEAR 2027!"

## Seconds from the start of the app: the old year is gathering light from TURN_AT - 0.65,
## turns at TURN_AT, and the greeting is all there by INTRO_SECONDS. After a login there is
## no intro: 2027 is up from the first frame.
const TURN_AT := 2.6
const INTRO_SECONDS := 4.6
const AFTER_LOGIN_SECONDS := 1.4

## Where things are, as shares of the height (a 720-unit-high screen), and how big
const LOGO_Y := 0.115
const LOGO_HEIGHT := 112.0
const YEAR_Y := 0.4
const YEAR_FONT := 196
const GREETING_Y := 0.585
const GREETING_FONT := 54
const BAR_Y := 0.71
const BAR_SIZE := Vector2(540, 24)

const GOLD := Color("ffca28")
const CREAM := Color("fff4dc")
const SKY_COLORS: Array[Color] = [Color("03051a"), Color("0b1140"), Color("26145a"), Color("5a2259")]
const SKY_OFFSETS: Array[float] = [0.0, 0.42, 0.74, 1.0]
const FIREWORK_COLORS: Array[Color] = [
	Color("ffd54f"), Color("ff5c8a"), Color("4fc3f7"), Color("69f0ae"), Color("e040fb"), Color("ffab40"), Color("ffffff"),
]
const CONFETTI_COLORS: Array[Color] = [
	Color("ffd54f"), Color("fff8e1"), Color("ff5c8a"), Color("4fc3f7"), Color("b388ff"), Color("ffab40"), Color("69f0ae"),
]

## The year's metal: silver for the old year, gold for the new one, a light that runs across
## it now and then, and the edge where silver turns to gold as the new year comes in.
## `gold_edge` and `shine_x` are canvas x positions; the colours run from `glyph_top` to
## `glyph_bottom`, in the digit's own units.
const YEAR_SHADER := """
shader_type canvas_item;
uniform float glyph_top = 0.0;
uniform float glyph_bottom = 1.0;
uniform float gold_edge = -100000.0;
uniform float shine_x = -100000.0;
varying vec2 canvas;
varying float local_y;

void vertex() {
	canvas = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	local_y = VERTEX.y;
}

void fragment() {
	float t = clamp((local_y - glyph_top) / (glyph_bottom - glyph_top), 0.0, 1.0);
	// pale at the top, rich in the middle, deep under a bright line, warm again at the foot
	vec3 gold = t < 0.52 ? mix(vec3(1.0, 0.97, 0.76), vec3(1.0, 0.74, 0.16), t / 0.52)
		: mix(vec3(0.82, 0.45, 0.03), vec3(1.0, 0.83, 0.36), (t - 0.52) / 0.48);
	vec3 silver = t < 0.52 ? mix(vec3(1.0), vec3(0.76, 0.81, 0.9), t / 0.52)
		: mix(vec3(0.5, 0.56, 0.68), vec3(0.86, 0.89, 0.96), (t - 0.52) / 0.48);
	float golden = smoothstep(gold_edge + 26.0, gold_edge - 26.0, canvas.x);
	vec3 color = mix(silver, gold, golden);
	// the passing edge burns bright
	color += vec3(1.0, 0.88, 0.55) * (1.0 - smoothstep(0.0, 16.0, abs(canvas.x - gold_edge))) * 0.9;
	float band = 1.0 - smoothstep(0.0, 24.0, abs(canvas.x + (local_y - glyph_top) * 0.35 - shine_x));
	COLOR.rgb = mix(color, vec3(1.0), band * 0.7);
}
"""

## True when shown right after logging in, rather than when the app starts.
var after_login := false

## The line under the bar, e.g. "Connecting to the game server". Dots come and go after it while
## the game connects, as on ChristmasLoading; words that end in "!" stand as they are.
var status := "":
	set(value):
		status = value
		_show_status()

var _elapsed := 0.0
var _progress := 0.0  # what set_progress asked for; never goes back
var _shown := 0.0  # how full the bar is drawn
var _finishing := false
var _finished_burst := false
var _turned := false  # 2027 is up
var _trouble := false
var _ambient := 0  # fireworks: 0 none yet, 1 a few far ones (the old year), 2 the celebration
var _until_rocket := 0.4
var _until_shine := 1.4
var _until_bar_spark := 0.0
var _until_rain := 0.0
var _raining := false
var _rockets: Array[Dictionary] = []  # {piece, left, at, kind, color, scale, loud}
var _shake := 0.0  # how far the words shake, dying away
var _year_light := 0.0  # extra light behind the year, at the turn
var _logo_center := Vector2.ZERO
var _logo_scale := 1.0
var _float_time := 0.0
var _content_tween: Tween

var _halo: GradientTexture2D  # a soft round light, for everything that glows
var _sky: NightSky
var _glows: Glows
var _sky_fx: FxScript.Layer  # rockets and their bursts
var _town: Town
var _year: Control
var _digits: Array[DigitView] = []
var _old_digit: DigitView  # the 6 on its way out
var _sparks: FxScript.Layer  # the old year bursting, the bar's sparks
var _greeting: Greeting
var _bar: GlowBar
var _percent: Label
var _status_label: Label
var _confetti: FxScript.Layer
var _flash: ColorRect
var _cover: ColorRect
var _logo: TextureRect
var _logo_shine: ShaderMaterial
var _year_shader: Shader


## True on the days this look is for. An empty date means today, by the phone's calendar.
static func is_on(date: Dictionary = {}) -> bool:
	if date.is_empty():
		date = Time.get_date_dict_from_system()
	var day := int(date.get("year", 0)) * 10000 + int(date.get("month", 0)) * 100 + int(date.get("day", 0))
	return day >= FIRST_DAY and day <= LAST_DAY


## The shortest time this should stay up, so the new year is seen to come.
func min_seconds() -> float:
	return AFTER_LOGIN_SECONDS if after_login else INTRO_SECONDS


## How far the game has got, 0 to 1. The bar never goes back.
func set_progress(value: float) -> void:
	_progress = maxf(_progress, clampf(value, 0.0, 1.0))


## How full the bar is drawn, 0 to 1 (it trails set_progress, and runs to 1 after finish).
func shown_progress() -> float:
	return _shown


## The game is ready: the bar fills up.
func finish() -> void:
	if _finishing:
		return
	_finishing = true
	_progress = 1.0
	status = "Ready!"


## While the loading screen's "can't reach the server" box is up, the words and the bar make
## room for it; the sky goes on celebrating.
func set_trouble(on: bool) -> void:
	if on == _trouble:
		return
	_trouble = on
	if _content_tween != null:
		_content_tween.kill()
	_content_tween = create_tween().set_parallel()
	for item: CanvasItem in [_year, _greeting, _bar, _percent, _status_label]:
		_content_tween.tween_property(item, "modulate:a", 0.0 if on else 1.0, 0.3)


## The year as it stands now: "2026", then "2027".
func year_text() -> String:
	var text := ""
	for digit in _digits:
		text += digit.character
	return text


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	resized.connect(_layout)
	_layout()
	if after_login:
		_start_settled()
	else:
		_start_from_boot()
	_place()  # laid out for the very first frame, before any _process


func _process(delta: float) -> void:
	_elapsed += delta
	_float_time += delta
	_move_specks(delta)
	_fire_when_due(delta)
	_rain(delta)
	_fill_bar(delta)
	_shake = move_toward(_shake, 0.0, delta * 30.0)
	_year_light = move_toward(_year_light, 0.0, delta * 0.7)
	_until_shine -= delta
	if _until_shine <= 0.0 and _turned:
		_until_shine = 3.2
		_shine_year()
	_show_status()
	_place()


func _show_status() -> void:
	if _status_label == null:
		return
	var words := status.rstrip(".")
	if status.ends_with("!") or words.is_empty():
		_status_label.text = status
	else:
		_status_label.text = words + ".".repeat(1 + int(_elapsed * 2.5) % 3)


# ---------- building ----------

func _build() -> void:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 1))
	gradient.set_color(1, Color(1, 1, 1, 0))
	_halo = GradientTexture2D.new()
	_halo.gradient = gradient
	_halo.width = 128
	_halo.height = 128
	_halo.fill = GradientTexture2D.FILL_RADIAL
	_halo.fill_from = Vector2(0.5, 0.5)
	_halo.fill_to = Vector2(1.0, 0.5)
	_year_shader = Shader.new()
	_year_shader.code = YEAR_SHADER
	var light := CanvasItemMaterial.new()
	light.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD

	_sky = NightSky.new()
	_sky.halo = _halo
	add_child(_sky)
	_glows = Glows.new()
	_glows.halo = _halo
	_glows.material = light
	add_child(_glows)
	_sky_fx = FxScript.Layer.new()
	_sky_fx.material = light
	add_child(_sky_fx)
	_town = Town.new()
	add_child(_town)

	_year = Control.new()
	_year.name = "NewYearDigits"
	_year.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_year)
	for character in OLD_YEAR:
		_digits.append(_add_digit(character, false))

	_sparks = FxScript.Layer.new()
	_sparks.material = light
	add_child(_sparks)

	_greeting = Greeting.new()
	_greeting.name = "NewYearGreeting"
	_greeting.text = GREETING
	_greeting.halo = _halo
	add_child(_greeting)

	_bar = GlowBar.new()
	_bar.name = "NewYearBar"
	_bar.halo = _halo
	add_child(_bar)
	_percent = Label.new()
	_percent.name = "NewYearPercent"
	_percent.add_theme_font_override("font", Ui.bold_font)
	_percent.add_theme_font_size_override("font_size", 20)
	_percent.add_theme_color_override("font_color", GOLD)
	_percent.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_percent.add_theme_constant_override("outline_size", 5)
	add_child(_percent)
	_status_label = Label.new()
	_status_label.name = "NewYearStatus"
	_status_label.text = status
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 22)
	_status_label.add_theme_color_override("font_color", CREAM)
	_status_label.add_theme_color_override("font_outline_color", Color(0.05, 0.02, 0.12, 0.9))
	_status_label.add_theme_constant_override("outline_size", 6)
	add_child(_status_label)

	_confetti = FxScript.Layer.new()
	add_child(_confetti)

	_flash = ColorRect.new()
	_flash.color = Color(1, 0.97, 0.88, 0.0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash)

	# The boot splash's colour, over everything but the logo for the first moment
	_cover = ColorRect.new()
	_cover.color = LoadingScreen.BOOT_COLOR
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.visible = false
	add_child(_cover)

	_logo = TextureRect.new()
	_logo.name = "NewYearLogo"
	_logo.texture = LOGO
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.stretch_mode = TextureRect.STRETCH_SCALE
	_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_logo.size = LOGO.get_size() * (LoadingScreen.BOOT_LOGO_HEIGHT / LOGO.get_size().y)
	_logo.pivot_offset = _logo.size / 2.0
	var shine := Shader.new()
	shine.code = LoadingScreen.SHINE_SHADER
	_logo_shine = ShaderMaterial.new()
	_logo_shine.shader = shine
	_logo.material = _logo_shine
	add_child(_logo)


func _add_digit(character: String, golden: bool) -> DigitView:
	var digit := DigitView.new()
	digit.character = character
	digit.halo = _halo
	digit.warm = 1.0 if golden else 0.0
	var paint := ShaderMaterial.new()
	paint.shader = _year_shader
	paint.set_shader_parameter("gold_edge", 100000.0 if golden else -100000.0)
	digit.paint = paint
	_year.add_child(digit)
	return digit


# ---------- the two ways in ----------

# The first frame is the boot splash; then night falls, the logo rises, and 2026 comes up.
func _start_from_boot() -> void:
	_cover.visible = true
	_logo_center = get_viewport().get_visible_rect().size / 2.0 - global_position
	_logo_scale = 1.0
	for digit in _digits:
		digit.modulate.a = 0.0
		digit.lift = -46.0
	for item: CanvasItem in [_bar, _percent, _status_label]:
		item.modulate.a = 0.0
	var tween := create_tween().set_parallel()
	tween.tween_property(_cover, "modulate:a", 0.0, 0.7).set_delay(0.1)
	tween.tween_property(self, "_logo_center", _logo_home(), 0.85).set_delay(0.15).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(self, "_logo_scale", _logo_home_scale(), 0.85).set_delay(0.15).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	for index in _digits.size():
		var digit := _digits[index]
		tween.tween_property(digit, "modulate:a", 1.0, 0.3).set_delay(0.55 + index * 0.09)
		tween.tween_property(digit, "lift", 0.0, 0.55).set_delay(0.55 + index * 0.09).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	for item: CanvasItem in [_bar, _percent, _status_label]:
		tween.tween_property(item, "modulate:a", 1.0, 0.4).set_delay(0.8)
	tween.tween_callback(_cover.hide).set_delay(0.85)
	tween.tween_callback(func() -> void: _ambient = 1).set_delay(1.0)
	tween.tween_callback(_gather).set_delay(TURN_AT - 0.65)
	tween.tween_callback(_turn).set_delay(TURN_AT)


# Right after logging in: the celebration is already on.
func _start_settled() -> void:
	for index in _digits.size():
		_digits[index].queue_free()
	_digits.clear()
	for character in NEW_YEAR:
		_digits.append(_add_digit(character, true))
	_turned = true
	_ambient = 2
	_raining = true
	_until_rocket = 0.15
	_greeting.show_all()
	_logo_center = _logo_home()
	_logo_scale = _logo_home_scale()
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.25)


# ---------- the turn of the year ----------

# The 6 trembles and draws light into itself.
func _gather() -> void:
	var old := _digits[_digits.size() - 1]
	var tween := create_tween().set_parallel()
	tween.tween_property(old, "glow", 1.0, 0.6).set_trans(Tween.TRANS_SINE)
	tween.tween_property(old, "jitter", 3.5, 0.6)
	var center := _digit_center(old)
	for index in 30:
		var reach := randf_range(150.0, 240.0)
		var start := center + Vector2.from_angle(randf() * TAU) * reach
		var star := _speck(_sparks, FxScript.Kind.STAR, start, 0.55, randf() * 0.25)
		star.velocity = (center - start) / 0.55
		star.size = randf_range(7.0, 13.0)
		star.spin = randf_range(-4.0, 4.0)
		star.color = GOLD.lerp(Color.WHITE, randf() * 0.7)
	Sound.play("sparkle", -2.0)


# 2026 becomes 2027: the 6 flips away and bursts, the 7 springs up in its place in gold, and
# the gold runs across the rest of the year. Then the sky goes up in fireworks.
func _turn() -> void:
	_turned = true
	var last := _digits.size() - 1
	_old_digit = _digits[last]
	var center := _digit_center(_old_digit)
	var out := create_tween()
	out.tween_property(_old_digit, "scale", Vector2(1.18, 0.0), 0.12).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	out.tween_callback(_old_digit.queue_free)

	var new_digit := _add_digit(NEW_YEAR[last], true)
	new_digit.scale = Vector2(1.4, 0.0)
	new_digit.glow = 1.0
	_digits[last] = new_digit
	var tween := create_tween().set_parallel()
	tween.tween_property(new_digit, "scale", Vector2.ONE, 0.6).set_delay(0.1).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(new_digit, "glow", 0.0, 1.3).set_delay(0.4)
	tween.tween_callback(_explode.bind(center)).set_delay(0.1)

	# The gold runs left to right across 202, warming each digit's glow as it passes
	var left := _year.global_position.x - 60.0
	var right := _year.global_position.x + _year.size.x + 60.0
	var run := 0.6
	for index in last:
		var digit := _digits[index]
		var paint := digit.paint
		tween.tween_method(func(x: float) -> void: paint.set_shader_parameter("gold_edge", x), left, right, run).set_delay(0.18)
		var passes := 0.18 + run * (digit.global_position.x + digit.size.x / 2.0 - left) / (right - left)
		tween.tween_property(digit, "warm", 1.0, 0.25).set_delay(passes)
		# and each hops for joy, one after another
		tween.tween_property(digit, "lift", 18.0, 0.16).set_delay(0.2 + index * 0.07).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		tween.tween_property(digit, "lift", 0.0, 0.34).set_delay(0.36 + index * 0.07).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BOUNCE)
	tween.tween_callback(_all_gold).set_delay(0.18 + run + 0.05)

	tween.tween_callback(_volley).set_delay(0.15)
	tween.tween_callback(_cannons).set_delay(0.2)
	tween.tween_callback(func() -> void: _raining = true).set_delay(0.9)
	tween.tween_callback(_greeting.play).set_delay(0.45)
	tween.tween_callback(func() -> void: _ambient = 2).set_delay(1.6)


func _explode(at: Vector2) -> void:
	for index in 150:
		var spark := _speck(_sparks, FxScript.Kind.SPARK, at + _scatter(30.0), randf_range(0.6, 1.3))
		spark.velocity = Vector2.from_angle(randf() * TAU) * randf_range(180.0, 780.0)
		spark.gravity = 380.0
		spark.drag = 2.1
		spark.size = randf_range(2.5, 5.0)
		spark.color = GOLD.lerp(Color.WHITE, randf() * 0.6)
	for index in 36:
		var star := _speck(_sparks, FxScript.Kind.STAR, at + _scatter(60.0), randf_range(0.5, 1.0))
		star.velocity = Vector2.from_angle(randf() * TAU) * randf_range(120.0, 420.0)
		star.drag = 3.0
		star.size = randf_range(10.0, 22.0)
		star.spin = randf_range(-3.0, 3.0)
		star.color = Color.WHITE.lerp(GOLD, randf() * 0.5)
	_ring(_sparks, at, Color.WHITE, 170.0, 0.45)
	_ring(_sparks, at, GOLD, 300.0, 0.75)
	_glows.add(at, GOLD, 460.0, 1.1, 0.8)
	_year_light = 1.0
	_shake = 9.0
	_flash.color.a = 0.35
	create_tween().tween_property(_flash, "color:a", 0.0, 0.5).set_ease(Tween.EASE_OUT)
	Sound.play("firework")


func _all_gold() -> void:
	for digit in _digits:
		digit.paint.set_shader_parameter("gold_edge", 100000.0)


# Four rockets across the sky at once, for the new year.
func _volley() -> void:
	var sky := _sky_rect()
	var spots: Array[Vector2] = [Vector2(0.15, 0.2), Vector2(0.85, 0.22), Vector2(0.32, 0.12), Vector2(0.68, 0.13)]
	var kinds: Array[Burst] = [Burst.PEONY, Burst.RING, Burst.DOUBLE, Burst.WILLOW]
	for index in spots.size():
		var at := sky.position + sky.size * spots[index]
		var color: Color = FIREWORK_COLORS[(index * 2 + randi()) % FIREWORK_COLORS.size()]
		var launch := _launch.bind(at, kinds[index], color, 1.15, true)
		get_tree().create_timer(index * 0.22).timeout.connect(launch)


# Confetti shot up from both bottom corners.
func _cannons() -> void:
	var sky := _sky_rect()
	for side: float in [0.0, 1.0]:
		var mouth := Vector2(sky.position.x + sky.size.x * side, sky.end.y + 10.0)
		var aim := -PI / 3.0 if side == 0.0 else -2.0 * PI / 3.0
		for index in 70:
			var paper := _paper(mouth, 0.0)
			paper.velocity = Vector2.from_angle(aim + randf_range(-0.35, 0.35)) * randf_range(650.0, 1450.0)
			paper.gravity = 950.0
			paper.drag = 1.3
	Sound.play("confetti")


# ---------- fireworks ----------

enum Burst { PEONY, RING, WILLOW, DOUBLE }


func _fire_when_due(delta: float) -> void:
	for rocket: Dictionary in _rockets.duplicate():
		var piece: FxScript.Piece = rocket.piece
		rocket.left -= delta
		# a glittering tail
		var tail := _speck(_sky_fx, FxScript.Kind.SPARK, piece.position, randf_range(0.25, 0.45))
		tail.velocity = Vector2(randf_range(-25.0, 25.0), randf_range(20.0, 70.0))
		tail.size = 1.6
		tail.color = Color(1.0, 0.8, 0.5, 0.8)
		if rocket.left <= 0.0:
			_rockets.erase(rocket)
			_burst(rocket.at, rocket.kind, rocket.color, rocket.scale, rocket.loud)

	if _ambient == 0:
		return
	_until_rocket -= delta
	if _until_rocket > 0.0:
		return
	var sky := _sky_rect()
	var festive := _ambient == 2
	_until_rocket = randf_range(0.5, 1.0) if festive else randf_range(1.0, 1.5)
	var at := sky.position + sky.size * Vector2(randf_range(0.08, 0.92), randf_range(0.08, 0.36))
	var kind: Burst = [Burst.PEONY, Burst.PEONY, Burst.RING, Burst.WILLOW, Burst.DOUBLE][randi() % 5]
	var color: Color = FIREWORK_COLORS[randi() % FIREWORK_COLORS.size()]
	_launch(at, kind, color, randf_range(0.8, 1.15) if festive else randf_range(0.55, 0.75), festive)


# A rocket climbs from the rooftops to `at` and bursts there.
func _launch(at: Vector2, kind: Burst, color: Color, scale_by: float, loud: bool) -> void:
	if not is_inside_tree():
		return
	var climb := randf_range(0.55, 0.75)
	var start := Vector2(at.x + randf_range(-60.0, 60.0), _town.position.y + _town.size.y - Town.TALLEST * 0.5)
	var rocket := _speck(_sky_fx, FxScript.Kind.SPARK, start, climb + 0.05)
	rocket.velocity = (at - start) / climb
	rocket.size = 2.6
	rocket.color = Color(1.0, 0.9, 0.65)
	_rockets.append({"piece": rocket, "left": climb, "at": at, "kind": kind, "color": color, "scale": scale_by, "loud": loud})


func _burst(at: Vector2, kind: Burst, color: Color, scale_by: float, loud: bool) -> void:
	match kind:
		Burst.PEONY:
			_peony(at, color, scale_by, 80, 1.0)
		Burst.DOUBLE:
			_peony(at, color, scale_by, 60, 1.0)
			_peony(at, FIREWORK_COLORS[randi() % FIREWORK_COLORS.size()], scale_by, 36, 0.5)
		Burst.RING:
			# a ring seen at a slant, with a white heart
			var tilt := randf_range(-0.6, 0.6)
			for index in 48:
				var spark := _speck(_sky_fx, FxScript.Kind.SPARK, at, randf_range(1.2, 1.5))
				var around := Vector2(cos(index * TAU / 48.0), sin(index * TAU / 48.0) * 0.55).rotated(tilt)
				spark.velocity = around * 340.0 * scale_by * randf_range(0.97, 1.03)
				spark.gravity = 80.0
				spark.drag = 1.4
				spark.size = randf_range(2.6, 3.6)
				spark.color = color.lerp(Color.WHITE, 0.2)
			_peony(at, Color.WHITE, scale_by, 24, 0.35)
		Burst.WILLOW:
			# long gold trails that droop
			for index in 70:
				var spark := _speck(_sky_fx, FxScript.Kind.SPARK, at, randf_range(2.2, 2.9))
				spark.velocity = Vector2.from_angle(randf() * TAU) * randf_range(120.0, 330.0) * scale_by
				spark.gravity = 115.0
				spark.drag = 0.85
				spark.size = randf_range(1.8, 2.6)
				spark.color = Color("ffcc66").lerp(Color.WHITE, randf() * 0.25)
	# crackling stars once it has opened
	for index in 10:
		var star := _speck(_sky_fx, FxScript.Kind.STAR, at + _scatter(120.0 * scale_by), randf_range(0.35, 0.7), randf_range(0.45, 0.9))
		star.size = randf_range(6.0, 12.0)
		star.color = Color.WHITE
	_glows.add(at, color, 300.0 * scale_by, 0.9, 0.5 if loud else 0.32)
	Sound.play("firework", -6.0 if loud else -16.0, randf_range(0.9, 1.15))


func _peony(at: Vector2, color: Color, scale_by: float, count: int, reach: float) -> void:
	for index in count:
		var spark := _speck(_sky_fx, FxScript.Kind.SPARK, at, randf_range(1.1, 1.7))
		spark.velocity = Vector2.from_angle(randf() * TAU) * randf_range(0.5, 1.0) * 460.0 * scale_by * reach
		spark.gravity = 140.0
		spark.drag = 1.5
		spark.size = randf_range(2.5, 4.0)
		spark.color = color.lerp(Color.WHITE, randf() * 0.35)


func _ring(target: FxScript.Layer, at: Vector2, color: Color, radius: float, seconds: float) -> void:
	var circle := _speck(target, FxScript.Kind.RING, at, seconds)
	circle.size = radius
	circle.color = Color(color, 0.7)


# ---------- confetti and the bar ----------

func _rain(delta: float) -> void:
	if not _raining:
		return
	_until_rain -= delta
	while _until_rain <= 0.0:
		_until_rain += 0.085
		if _confetti.pieces.size() > 160:
			continue
		var sky := _sky_rect()
		var paper := _paper(Vector2(randf_range(sky.position.x, sky.end.x), sky.position.y - 20.0), 0.0)
		paper.life = randf_range(3.6, 4.6)
		paper.velocity = Vector2(randf_range(-50.0, 50.0), randf_range(70.0, 160.0))
		paper.gravity = 110.0
		paper.drag = 0.4


func _paper(at: Vector2, wait: float) -> FxScript.Piece:
	var paper := _speck(_confetti, FxScript.Kind.PAPER, at, randf_range(2.6, 3.8), wait)
	paper.size = randf_range(10.0, 17.0)
	paper.color = CONFETTI_COLORS[randi() % CONFETTI_COLORS.size()]
	paper.angle = randf() * TAU
	paper.spin = randf_range(-8.0, 8.0)
	paper.flutter = randf_range(6.0, 13.0)
	return paper


# The bar creeps on by itself, faster at first and never quite to the end, and goes no slower
# than the loading screen says; `finish` fills it the rest of the way.
func _fill_bar(delta: float) -> void:
	if _finishing:
		# quickly, and no slower than from empty to full in 1.25 s
		_shown = minf(1.0, maxf(lerpf(_shown, 1.0, 1.0 - exp(-delta * 9.0)), _shown + delta * 0.8))
	else:
		var creep := 0.9 * (1.0 - exp(-_elapsed / (min_seconds() * 0.45)))
		_shown = maxf(_shown, lerpf(_shown, maxf(_progress, creep), 1.0 - exp(-delta * 5.0)))
	_bar.value = _shown
	_percent.text = "%d%%" % int(floorf(_shown * 100.0))

	var head := _bar.position + _bar.head()
	_until_bar_spark -= delta
	if _until_bar_spark <= 0.0 and _shown > 0.02 and _shown < 1.0 and _bar.modulate.a > 0.5:
		_until_bar_spark = 0.045
		var spark := _speck(_sparks, FxScript.Kind.SPARK, head, randf_range(0.3, 0.55))
		spark.velocity = Vector2(randf_range(-170.0, -40.0), randf_range(-100.0, 50.0))
		spark.gravity = 240.0
		spark.size = randf_range(1.5, 2.4)
		spark.color = GOLD.lerp(Color.WHITE, randf() * 0.5)
	if _shown >= 1.0 and not _finished_burst:
		_finished_burst = true
		for index in 22:
			var star := _speck(_sparks, FxScript.Kind.STAR, head, randf_range(0.45, 0.8))
			star.velocity = Vector2.from_angle(randf() * TAU) * randf_range(80.0, 300.0)
			star.drag = 3.0
			star.size = randf_range(7.0, 14.0)
			star.color = GOLD.lerp(Color.WHITE, randf() * 0.6)
		_ring(_sparks, head, GOLD, 70.0, 0.4)
		Sound.play("sparkle")


func _shine_year() -> void:
	var left := _year.global_position.x - 120.0
	var right := _year.global_position.x + _year.size.x + 240.0
	create_tween().tween_method(_set_year_shine, left, right, 0.9).set_trans(Tween.TRANS_SINE)
	create_tween().tween_method(_set_logo_shine, -0.2, 1.6, 0.9).set_trans(Tween.TRANS_SINE).set_delay(0.5)


func _set_year_shine(x: float) -> void:
	for digit in _digits:
		digit.paint.set_shader_parameter("shine_x", x)


func _set_logo_shine(sweep: float) -> void:
	_logo_shine.set_shader_parameter("sweep", sweep)


# ---------- specks ----------

func _move_specks(delta: float) -> void:
	for layer: FxScript.Layer in [_sky_fx, _sparks, _confetti]:
		var kept: Array[FxScript.Piece] = []
		for piece in layer.pieces:
			piece.age += delta
			if piece.age >= piece.life:
				continue
			kept.append(piece)
			if piece.age < 0.0:
				continue
			piece.velocity.y += piece.gravity * delta
			piece.velocity *= maxf(0.0, 1.0 - piece.drag * delta)
			piece.position += piece.velocity * delta
			piece.angle += piece.spin * delta
		layer.pieces = kept
		layer.queue_redraw()


# A new speck on `target`, appearing after `wait` seconds and living for `life`.
func _speck(target: FxScript.Layer, kind: FxScript.Kind, at: Vector2, life: float, wait: float = 0.0) -> FxScript.Piece:
	var piece := FxScript.Piece.new()
	piece.kind = kind
	piece.position = at
	piece.life = life
	piece.age = -wait
	target.pieces.append(piece)
	return piece


func _scatter(reach: float) -> Vector2:
	return Vector2(randf_range(-reach, reach), randf_range(-reach, reach))


# ---------- layout ----------

# The window in this screen's units: the sky and the town reach past the safe area to its edges.
func _sky_rect() -> Rect2:
	return Rect2(-global_position, get_viewport().get_visible_rect().size)


func _logo_home() -> Vector2:
	return Vector2(size.x / 2.0, size.y * LOGO_Y)


func _logo_home_scale() -> float:
	return LOGO_HEIGHT / LoadingScreen.BOOT_LOGO_HEIGHT


func _digit_center(digit: DigitView) -> Vector2:
	return _year.position + digit.position + digit.size / 2.0


func _layout() -> void:
	var cell := DigitView.cell_size()
	_year.size = Vector2(cell.x * _digits.size(), cell.y)
	_greeting.size = Vector2(size.x, GREETING_FONT * 2.0)
	_bar.size = Vector2(minf(BAR_SIZE.x, size.x * 0.6), BAR_SIZE.y)


func _place() -> void:
	var sky := _sky_rect()
	for backdrop: Control in [_sky, _glows, _flash, _cover]:
		backdrop.position = sky.position
		backdrop.size = sky.size
	_town.position = Vector2(sky.position.x, sky.end.y - Town.TALLEST)
	_town.size = Vector2(sky.size.x, Town.TALLEST)
	_sky.year_at = Vector2(size.x / 2.0, size.y * YEAR_Y) - sky.position
	_sky.year_light = _year_light

	var shake := Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * _shake
	_year.position = Vector2((size.x - _year.size.x) / 2.0, size.y * YEAR_Y - _year.size.y / 2.0) + shake
	var cell := DigitView.cell_size()
	for index in _digits.size():
		_place_digit(_digits[index], index, cell)
	if is_instance_valid(_old_digit):
		_place_digit(_old_digit, _digits.size() - 1, cell)
	_greeting.position = Vector2(0.0, size.y * GREETING_Y - _greeting.size.y / 2.0) + shake * 0.5
	_greeting.size.x = size.x
	_bar.position = Vector2((size.x - _bar.size.x) / 2.0, size.y * BAR_Y - _bar.size.y / 2.0)
	_percent.size = _percent.get_minimum_size()
	_percent.position = Vector2(_bar.position.x + _bar.size.x + 14.0, _bar.position.y + (_bar.size.y - _percent.size.y) / 2.0)
	_status_label.position = Vector2(0.0, _bar.position.y + _bar.size.y + 12.0)
	_status_label.size.x = size.x

	var breathe := 1.0 + 0.012 * sin(_float_time * 2.2)
	var center := _logo_center + Vector2(0.0, sin(_float_time * 1.6) * 3.0 * _logo_scale)
	_logo.scale = Vector2.ONE * _logo_scale * breathe
	_logo.position = center - _logo.size / 2.0


func _place_digit(digit: DigitView, index: int, cell: Vector2) -> void:
	var tremble := Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * digit.jitter
	digit.position = Vector2(index * cell.x, -digit.lift) + tremble


# ---------- the pieces ----------

## The night: deep blue overhead, warm over the town, twinkling stars, a shooting star now
## and then, and a soft light behind the year.
class NightSky extends Control:
	const STARS := 130

	var halo: Texture2D
	var year_at := Vector2.ZERO
	var year_light := 0.0
	var _gradient: GradientTexture2D
	var _stars: Array[Vector4] = []  # x, y (shares of the size), radius, phase
	var _time := 0.0
	var _shooting_at := 2.5  # _time of the next shooting star
	var _shooting_from := Vector2.ZERO

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array(NewYearLoading.SKY_OFFSETS)
		gradient.colors = PackedColorArray(NewYearLoading.SKY_COLORS)
		_gradient = GradientTexture2D.new()
		_gradient.gradient = gradient
		_gradient.width = 4
		_gradient.height = 256
		_gradient.fill_from = Vector2(0.5, 0.0)
		_gradient.fill_to = Vector2(0.5, 1.0)
		var random := RandomNumberGenerator.new()
		random.seed = 2027
		for index in STARS:
			_stars.append(Vector4(random.randf(), random.randf() * random.randf() * 0.8, random.randf_range(0.6, 1.9), random.randf() * TAU))

	func _process(delta: float) -> void:
		_time += delta
		queue_redraw()

	func _draw() -> void:
		draw_texture_rect(_gradient, Rect2(Vector2.ZERO, size), false)
		for star in _stars:
			var twinkle := 0.55 + 0.45 * sin(_time * (1.2 + star.w) + star.w * 7.0)
			var at := Vector2(star.x * size.x, star.y * size.y)
			draw_circle(at, star.z, Color(1.0, 0.97, 0.9, 0.35 + 0.6 * twinkle), true, -1.0, true)
			if star.z > 1.6:
				draw_texture_rect(halo, Rect2(at - Vector2(9, 9), Vector2(18, 18)), false, Color(0.8, 0.85, 1.0, 0.35 * twinkle))
		# the light behind the year
		var glow := 0.16 + 0.03 * sin(_time * 1.7) + 0.4 * year_light
		var reach := Vector2(520.0, 300.0) * (1.0 + 0.25 * year_light)
		draw_texture_rect(halo, Rect2(year_at - reach, reach * 2.0), false, Color(1.0, 0.78, 0.35, glow))
		_draw_shooting_star()

	func _draw_shooting_star() -> void:
		var age := _time - _shooting_at
		if age < 0.0:
			return
		if age > 0.8:
			_shooting_at = _time + randf_range(3.0, 5.5)
			_shooting_from = Vector2(randf_range(0.15, 0.85) * size.x, randf_range(0.04, 0.2) * size.y)
			return
		if _shooting_from == Vector2.ZERO:
			_shooting_from = Vector2(size.x * 0.7, size.y * 0.08)
		var heading := Vector2(-0.86, 0.5)
		var head := _shooting_from + heading * 700.0 * age
		var fade := 1.0 - age / 0.8
		for step in 8:
			var a := head - heading * step * 14.0
			var b := head - heading * (step + 1) * 14.0
			draw_line(a, b, Color(1.0, 0.98, 0.9, fade * (1.0 - step / 8.0)), 2.2 - step * 0.2, true)


## Soft round lights where fireworks burst, lighting the sky around them.
class Glows extends Control:
	var halo: Texture2D
	var _lights: Array[Dictionary] = []  # {at, color, radius, age, life, strength}

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	## `at` is in the loading screen's units; this layer lies at the window's corner.
	func add(at: Vector2, color: Color, radius: float, life: float, strength: float) -> void:
		_lights.append({"at": at, "color": color, "radius": radius, "age": 0.0, "life": life, "strength": strength})

	func _process(delta: float) -> void:
		var kept: Array[Dictionary] = []
		for light in _lights:
			light.age += delta
			if light.age < light.life:
				kept.append(light)
		_lights = kept
		queue_redraw()

	func _draw() -> void:
		for light in _lights:
			var left: float = 1.0 - light.age / light.life
			var radius: float = light.radius * (0.8 + 0.2 * (1.0 - left))
			var at: Vector2 = light.at - position
			var color: Color = light.color
			draw_texture_rect(halo, Rect2(at - Vector2(radius, radius), Vector2(radius, radius) * 2.0), false, Color(color, light.strength * left * left))


## The town asleep under the fireworks: two rows of rooftops, a temple tower, lit windows and
## red lights on the tallest roofs.
class Town extends Control:
	const TALLEST := 190.0
	const BACK := Color("1a1238")
	const FRONT := Color("0a0820")

	var _back: Array[Rect2] = []
	var _front: Array[Rect2] = []
	var _windows: Array[Rect2] = []
	var _window_colors: Array[Color] = []
	var _beacons: Array[Vector2] = []
	var _tower := Rect2()
	var _built_width := -1.0
	var _time := 0.0
	var _until_redraw := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		_time += delta
		_until_redraw -= delta
		if _built_width != size.x:
			_build_town()
		if _until_redraw <= 0.0:
			_until_redraw = 0.12
			queue_redraw()

	func _build_town() -> void:
		_built_width = size.x
		_back.clear()
		_front.clear()
		_windows.clear()
		_window_colors.clear()
		_beacons.clear()
		var random := RandomNumberGenerator.new()
		random.seed = 1231
		var ground := size.y
		var x := -20.0
		while x < size.x + 20.0:
			var width := random.randf_range(50.0, 120.0)
			var height := random.randf_range(70.0, 150.0)
			_back.append(Rect2(x, ground - height, width, height))
			if height > 135.0:
				_beacons.append(Vector2(x + width / 2.0, ground - height - 14.0))
			x += width + random.randf_range(-12.0, 6.0)
		# a temple tower among the houses, a little left of the middle
		_tower = Rect2(size.x * 0.2, ground - TALLEST, 110.0, TALLEST)
		x = -10.0
		while x < size.x + 10.0:
			var width := random.randf_range(40.0, 100.0)
			var height := random.randf_range(40.0, 105.0)
			var house := Rect2(x, ground - height, width, height)
			_front.append(house)
			var column := house.position.x + 8.0
			while column < house.end.x - 12.0:
				var row := house.position.y + 10.0
				while row < ground - 14.0:
					if random.randf() < 0.32:
						_windows.append(Rect2(column, row, 6.0, 8.0))
						var warm := random.randf() < 0.8
						_window_colors.append(Color(1.0, 0.82, 0.45, 0.85) if warm else Color(0.6, 0.82, 1.0, 0.6))
					row += 16.0
				column += 13.0
			x += width + random.randf_range(-6.0, 4.0)

	func _draw() -> void:
		for house in _back:
			draw_rect(house, BACK)
		_draw_tower()
		for beacon in _beacons:
			draw_line(beacon, beacon + Vector2(0, 14), BACK, 2.0)
			var blink := 0.5 + 0.5 * sin(_time * 3.0 + beacon.x)
			draw_circle(beacon, 2.6, Color(1.0, 0.25, 0.25, 0.4 + 0.6 * blink), true, -1.0, true)
		for house in _front:
			draw_rect(house, FRONT)
		for index in _windows.size():
			var color := _window_colors[index]
			# a few windows go dark and light again
			if index % 9 == 0:
				color.a *= 0.35 + 0.65 * clampf(sin(_time * 0.7 + index) * 2.0 + 1.0, 0.0, 1.0)
			draw_rect(_windows[index], color)

	# Tiers narrowing to the top, with a small dome and its spire: a gopuram's outline.
	func _draw_tower() -> void:
		var base := _tower.position + Vector2(0, _tower.size.y)
		var width := _tower.size.x
		var tier_height := (_tower.size.y - 34.0) / 6.0
		for tier in 6:
			var bottom_width := width * (1.0 - tier * 0.12)
			var top_width := width * (1.0 - (tier + 1) * 0.12)
			var y := base.y - tier * tier_height
			var middle := base.x + width / 2.0
			draw_colored_polygon(PackedVector2Array([
				Vector2(middle - bottom_width / 2.0, y), Vector2(middle + bottom_width / 2.0, y),
				Vector2(middle + top_width / 2.0 + 3.0, y - tier_height), Vector2(middle - top_width / 2.0 - 3.0, y - tier_height),
			]), BACK)
		var top := Vector2(base.x + width / 2.0, base.y - 6.0 * tier_height)
		draw_colored_polygon(PackedVector2Array([
			top + Vector2(-26, 0), top + Vector2(26, 0), top + Vector2(18, -16), top + Vector2(-18, -16),
		]), BACK)
		draw_circle(top + Vector2(0, -20), 10.0, BACK, true, -1.0, true)
		draw_line(top + Vector2(0, -28), top + Vector2(0, -36), BACK, 3.0)


## One digit of the year: drawn in metal, with a dark rim, a bright edge, a shadow and a glow
## behind it. `paint` (the year's shader) colours its face.
class DigitView extends Control:
	var character := "0"
	var halo: Texture2D
	var warm := 0.0  # the glow behind it: 0 the old year's silver, 1 the new year's gold
	var glow := 0.0  # extra light, while the year turns
	var lift := 0.0  # how far above its place it is
	var jitter := 0.0  # how hard it trembles
	var paint: ShaderMaterial:
		set(value):
			paint = value
			_face.material = value
			var baseline := _baseline()
			value.set_shader_parameter("glyph_top", baseline - NewYearLoading.YEAR_FONT * 0.74)
			value.set_shader_parameter("glyph_bottom", baseline + NewYearLoading.YEAR_FONT * 0.02)
	var _face: Control

	## How much room each digit takes
	static func cell_size() -> Vector2:
		var width := Ui.bold_font.get_string_size("0", HORIZONTAL_ALIGNMENT_LEFT, -1, NewYearLoading.YEAR_FONT).x
		return Vector2(width * 1.04, NewYearLoading.YEAR_FONT)

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size = cell_size()
		pivot_offset = size / 2.0
		_face = Control.new()
		_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_face.size = size
		_face.draw.connect(_draw_face)
		add_child(_face)

	func _process(_delta: float) -> void:
		queue_redraw()

	func _baseline() -> float:
		return size.y / 2.0 + NewYearLoading.YEAR_FONT * 0.357

	func _glyph_at() -> Vector2:
		var width := Ui.bold_font.get_string_size(character, HORIZONTAL_ALIGNMENT_LEFT, -1, NewYearLoading.YEAR_FONT).x
		return Vector2((size.x - width) / 2.0, _baseline())

	func _draw() -> void:
		var font := Ui.bold_font
		var at := _glyph_at()
		var center := size / 2.0
		var cool := Color(0.7, 0.8, 1.0)
		var light := cool.lerp(Color(1.0, 0.75, 0.3), warm)
		var reach := Vector2(size.x * 0.9, size.y * 0.75) * (1.0 + 0.3 * glow)
		draw_texture_rect(halo, Rect2(center - reach, reach * 2.0), false, Color(light, 0.28 + 0.5 * glow))
		draw_string(font, at + Vector2(5, 9), character, HORIZONTAL_ALIGNMENT_LEFT, -1, NewYearLoading.YEAR_FONT, Color(0, 0, 0, 0.42))
		var rim := Color("27304a").lerp(Color("4e2300"), warm)
		draw_string_outline(font, at, character, HORIZONTAL_ALIGNMENT_LEFT, -1, NewYearLoading.YEAR_FONT, 16, rim)
		var edge := Color(0.92, 0.95, 1.0).lerp(Color(1.0, 0.93, 0.62), warm)
		draw_string_outline(font, at, character, HORIZONTAL_ALIGNMENT_LEFT, -1, NewYearLoading.YEAR_FONT, 6, edge.lerp(Color.WHITE, glow))

	func _draw_face() -> void:
		_face.draw_string(Ui.bold_font, _glyph_at(), character, HORIZONTAL_ALIGNMENT_LEFT, -1, NewYearLoading.YEAR_FONT, Color.WHITE)


## "HAPPY NEW YEAR 2027!", its letters popping up one after another, then bobbing gently.
class Greeting extends Control:
	const STAGGER := 0.055
	const POP := 0.42

	var text := ""
	var halo: Texture2D
	var _time := 0.0
	var _start_at := INF  # _time the first letter starts popping up

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func play() -> void:
		_start_at = _time

	func show_all() -> void:
		_start_at = _time - 10.0

	## True once every letter is there.
	func all_in() -> bool:
		return _time - _start_at >= (text.length() - 1) * STAGGER + POP

	func _process(delta: float) -> void:
		_time += delta
		queue_redraw()

	func _draw() -> void:
		if _time < _start_at:
			return
		var font := Ui.bold_font
		var font_size := NewYearLoading.GREETING_FONT
		var widths: Array[float] = []
		var total := 0.0
		for index in text.length():
			var width := font.get_char_size(text.unicode_at(index), font_size).x + 2.0
			widths.append(width)
			total += width
		var everything := clampf((_time - _start_at) / ((text.length() - 1) * STAGGER + POP), 0.0, 1.0)
		var behind := Vector2(total * 0.62, font_size * 1.1)
		draw_texture_rect(halo, Rect2(size / 2.0 - behind, behind * 2.0), false, Color(1.0, 0.7, 0.3, 0.22 * everything))
		var year_starts := text.find("2027")
		var x := (size.x - total) / 2.0
		var baseline := size.y / 2.0 + font_size * 0.36
		for index in text.length():
			var grown := clampf((_time - _start_at - index * STAGGER) / POP, 0.0, 1.0)
			var width := widths[index]
			if grown > 0.0:
				var letter := text.substr(index, 1)
				var bob := sin(_time * 2.4 + index * 0.45) * 2.5 * everything
				var middle := Vector2(x + width / 2.0, baseline - font_size * 0.36 - (1.0 - grown) * 26.0 + bob)
				draw_set_transform(middle, 0.0, Vector2.ONE * (0.35 + 0.65 * NewYearLoading._back_out(grown)))
				var at := Vector2(-width / 2.0 + 1.0, font_size * 0.36)
				var fill := NewYearLoading.GOLD if index >= year_starts and year_starts >= 0 else NewYearLoading.CREAM
				draw_char(font, at + Vector2(3, 5), letter, font_size, Color(0, 0, 0, 0.45 * grown))
				draw_char_outline(font, at, letter, font_size, 11, Color(0.3, 0.06, 0.2, grown))
				draw_char(font, at, letter, font_size, Color(fill, grown))
			x += width
		draw_set_transform(Vector2.ZERO)


## The loading bar: a golden fill with stripes running along it and a spark at its head.
class GlowBar extends Control:
	var value := 0.0
	var halo: Texture2D
	var _time := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		_time += delta
		queue_redraw()

	## Where the head of the fill is, in the bar's units.
	func head() -> Vector2:
		var inner := _inner()
		return Vector2(inner.position.x + maxf(inner.size.y, inner.size.x * value) - inner.size.y / 2.0, size.y / 2.0)

	func _inner() -> Rect2:
		return Rect2(Vector2(3, 3), size - Vector2(6, 6))

	func _draw() -> void:
		var track := Ui.box(Color(0.03, 0.02, 0.12, 0.6), int(size.y / 2.0), 0, 0)
		track.border_color = Color(NewYearLoading.GOLD, 0.65)
		track.set_border_width_all(2)
		draw_style_box(track, Rect2(Vector2.ZERO, size))
		if value <= 0.0:
			return
		var inner := _inner()
		var fill := Rect2(inner.position, Vector2(maxf(inner.size.y, inner.size.x * value), inner.size.y))
		var round_by := int(inner.size.y / 2.0)
		draw_style_box(Ui.box(Color("ff9800"), round_by, 0, 0), fill)
		var top := Rect2(fill.position + Vector2(2, 1), Vector2(fill.size.x - 4, fill.size.y * 0.46))
		draw_style_box(Ui.box(Color(1.0, 0.94, 0.62, 0.6), int(top.size.y / 2.0), 0, 0), top)
		# stripes slanting across the fill, running towards its head
		if fill.size.x > fill.size.y * 2.0:
			var clip := PackedVector2Array([
				fill.position + Vector2(round_by * 0.6, 0), Vector2(fill.end.x - round_by * 0.6, fill.position.y),
				fill.end - Vector2(round_by * 0.6, 0), Vector2(fill.position.x + round_by * 0.6, fill.end.y),
			])
			var step := 22.0
			var offset := fmod(_time * 40.0, step)
			var stripe_x := fill.position.x - step + offset
			while stripe_x < fill.end.x:
				var stripe := PackedVector2Array([
					Vector2(stripe_x, fill.end.y), Vector2(stripe_x + 9.0, fill.end.y),
					Vector2(stripe_x + 9.0 + fill.size.y * 0.7, fill.position.y), Vector2(stripe_x + fill.size.y * 0.7, fill.position.y),
				])
				for piece in Geometry2D.intersect_polygons(stripe, clip):
					# a sliver at the ends cannot be drawn
					if not Geometry2D.triangulate_polygon(piece).is_empty():
						draw_colored_polygon(piece, Color(1, 1, 1, 0.2))
				stripe_x += step
		var at := head()
		var pulse := 1.0 + 0.15 * sin(_time * 9.0)
		draw_texture_rect(halo, Rect2(at - Vector2(36, 36) * pulse, Vector2(72, 72) * pulse), false, Color(1.0, 0.85, 0.45, 0.8))
		draw_circle(at, 4.5, Color(1.0, 1.0, 0.94), true, -1.0, true)


# 0 to 1 with a little overshoot past 1 on the way
static func _back_out(t: float) -> float:
	var c := 1.70158
	return 1.0 + (c + 1.0) * pow(t - 1.0, 3.0) + c * pow(t - 1.0, 2.0)
