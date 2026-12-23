class_name PongalReward
extends Control
## The card with the Pongal coins, over the Pongal page: "HAPPY PONGAL 2027!" between two sheaves
## of rice, the coins counting up over a heap of gold, "You've received 25,000 FREE COINS!" and a
## Collect button. Coins burst out of the heap when it opens and fly up when collected; then
## `collected` comes and the card goes. It shades what is under it, so it can also stand alone,
## over the menu, for a gift that comes after the festival (see from_gift).
##
## The words come with the gift from the server (its title and message), so they are changed
## there. The coins are already in the player's balance when the card shows: Collect only
## closes it. Like the page, what moves is drawn from shapes made once (PongalPage.Shapes).

signal collected

const CARD_SIZE := Vector2(720, 460)
const CREAM := Color("fff8e8")
const KUMKUM := Color("c62828")
const GOLD_EDGE := Color("ffb300")
const TEXT_DARK := Color("6d1a00")
const TEXT_SOFT := Color("8d5a3a")
const COIN := Color("ffd54f")
const COIN_DARK := Color("e09a1c")
const COIN_EDGE := Color("9c6200")
const STALK := Color("b98a12")
const GRAIN := Color("ffc928")
const GRAIN_EDGE := Color("c79100")
const SHEAF_SIZE := Vector2(64.0, 76.0)
const COUNT_START := 0.35  # the card has popped open
const COUNT_SECONDS := 1.4
## Where the coins of the heap lie, in rows from the bottom (in coin widths from the middle).
const HEAP := [[-2.0, -1.0, 0.0, 1.0, 2.0], [-1.5, -0.5, 0.5, 1.5], [-1.0, 0.0, 1.0], [-0.5, 0.5]]

## What the server sent with the gift.
var festival := ""
var coins := 0
var balance := -1  # the player's coins with the gift in them; -1 when not known
var title_text := "HAPPY PONGAL 2027!"
var message_text := ""

var _time := 0.0
var _shown := -1  # the coins counted up so far
var _tick_due := 0.0
var _counted := false
var _leaving := false
var _flying: Array[Dictionary] = []  # coins in the air
var _panel: StyleBoxFlat
var _inner: StyleBoxFlat
var _coin_flat: ArrayMesh  # a coin face on, radius 15
var _coin_lying: ArrayMesh  # a coin lying in the heap
var _spark: ArrayMesh
var _sheaf_meshes: Array[ArrayMesh] = []  # left, right; standing on the origin

var _shade: ColorRect
var _card: Control
var _title: Label
var _amount: Label
var _heap: Control
var _message: Label
var _balance: Label
var _button: Button
var _sheaves: Array[Control] = []
var _air: Control  # the flying coins, over everything


## A card for `gift` as the server sends it (festival, coins, balance, title, message). The page
## puts it over itself; on any other day than the festival's it goes over the menu on its own,
## for a gift the app had not shown yet (the server tells it again until it has).
static func from_gift(gift: Dictionary) -> PongalReward:
	var card := PongalReward.new()
	card.festival = str(gift.get("festival", ""))
	card.coins = int(gift.get("coins", 0))
	card.balance = int(gift.get("balance", -1))
	card.title_text = str(gift.get("title", PongalPage.GREETING))
	card.message_text = str(gift.get("message", ""))
	return card


func _init() -> void:
	name = "PongalReward"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	_shade = ColorRect.new()
	_shade.name = "Shade"
	_shade.color = Color(0.14, 0.04, 0.0, 0.0)
	_shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_shade)

	_card = Control.new()
	_card.name = "RewardCard"
	_card.anchor_left = 0.5
	_card.anchor_right = 0.5
	_card.anchor_top = 0.5
	_card.anchor_bottom = 0.5
	_card.offset_left = -CARD_SIZE.x * 0.5
	_card.offset_right = CARD_SIZE.x * 0.5
	_card.offset_top = -CARD_SIZE.y * 0.5
	_card.offset_bottom = CARD_SIZE.y * 0.5
	_card.pivot_offset = CARD_SIZE * 0.5
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.draw.connect(_draw_card)
	add_child(_card)

	var column := VBoxContainer.new()
	column.name = "RewardColumn"
	column.set_anchors_preset(Control.PRESET_FULL_RECT)
	column.offset_left = 36.0
	column.offset_right = -36.0
	column.offset_top = 34.0
	column.offset_bottom = -32.0
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 4)
	_card.add_child(column)

	var title_row := HBoxContainer.new()
	title_row.name = "TitleRow"
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	title_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_theme_constant_override("separation", 12)
	title_row.add_child(_sheaf(false))
	_title = _label("RewardTitle", 40, TEXT_DARK)
	title_row.add_child(_title)
	title_row.add_child(_sheaf(true))
	column.add_child(title_row)

	_amount = _label("RewardAmount", 68, COIN)
	_amount.add_theme_color_override("font_outline_color", COIN_EDGE.darkened(0.3))
	_amount.add_theme_constant_override("outline_size", 12)
	column.add_child(_amount)

	_heap = Control.new()
	_heap.name = "CoinHeap"
	_heap.custom_minimum_size = Vector2(0.0, 62.0)
	_heap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_heap.draw.connect(_draw_heap)
	column.add_child(_heap)

	_message = _label("RewardMessage", 29, TEXT_DARK)
	column.add_child(_message)
	_balance = _label("RewardBalance", 22, TEXT_SOFT)
	column.add_child(_balance)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0.0, 6.0)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(gap)
	_button = Button.new()
	_button.name = "CollectButton"
	_button.text = "COLLECT"
	_button.custom_minimum_size = Vector2(250.0, 64.0)
	_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_button.pressed.connect(_collect)
	column.add_child(_button)

	_air = Control.new()
	_air.name = "FlyingCoins"
	_air.set_anchors_preset(Control.PRESET_FULL_RECT)
	_air.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_air.draw.connect(_draw_air)
	add_child(_air)

	_panel = StyleBoxFlat.new()
	_panel.bg_color = CREAM
	_panel.set_corner_radius_all(28)
	_panel.set_border_width_all(7)
	_panel.border_color = GOLD_EDGE
	_panel.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	_panel.shadow_size = 22
	_panel.shadow_offset = Vector2(0.0, 8.0)
	_inner = StyleBoxFlat.new()
	_inner.draw_center = false
	_inner.set_corner_radius_all(18)
	_inner.set_border_width_all(3)
	_inner.border_color = KUMKUM

	_build_shapes()


func _ready() -> void:
	for label: Label in [_title, _amount, _message, _balance]:
		label.add_theme_font_override("font", Ui.bold_font)
	_button.add_theme_font_override("font", Ui.bold_font)
	_button.add_theme_font_size_override("font_size", 30)
	Ui.tint_button(_button, Ui.PRIMARY)
	_title.text = title_text
	_message.text = message_text if not message_text.is_empty() else "You've received %s FREE COINS!" % Ui.coins_text(coins)
	_balance.text = "Your coins now: %s" % Ui.coins_text(balance) if balance >= 0 else ""
	_balance.visible = balance >= 0
	_amount.text = "+0"

	_card.scale = Vector2(0.5, 0.5)
	_card.modulate.a = 0.0
	var tween := create_tween().set_parallel()
	tween.tween_property(_shade, "color:a", 0.62, 0.3)
	tween.tween_property(_card, "modulate:a", 1.0, 0.2)
	tween.tween_property(_card, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	Sound.play("whoosh")


## True once the coins have counted up to the full gift.
func counted() -> bool:
	return _counted


func _process(delta: float) -> void:
	_time += delta
	if not _counted and _time >= COUNT_START:
		if _shown < 0:
			_shown = 0
			_burst()
			Fx.confetti()
		var progress := clampf((_time - COUNT_START) / COUNT_SECONDS, 0.0, 1.0)
		var shown := int(round(coins * (1.0 - pow(1.0 - progress, 3.0))))
		if shown != _shown:
			_shown = shown
			_amount.text = "+" + Ui.coins_text(shown)
		if progress < 1.0 and _time >= _tick_due:
			_tick_due = _time + 0.075
			Sound.play("count")
		if progress >= 1.0:
			_finish_count()
	_move_coins(delta)
	for sheaf in _sheaves:
		sheaf.queue_redraw()
	_heap.queue_redraw()
	_air.queue_redraw()


func _finish_count() -> void:
	_counted = true
	_shown = coins
	_amount.text = "+" + Ui.coins_text(coins)
	Sound.play("win")
	Fx.sparkle(_amount.get_global_rect().get_center(), Fx.GOLD, 30)
	_amount.pivot_offset = _amount.size * 0.5
	Ui.pulse(_amount)
	Input.vibrate_handheld(80)


func _collect() -> void:
	if _leaving:
		return
	_leaving = true
	_button.disabled = true
	if not _counted:
		_finish_count()
	Sound.play("sparkle")
	var from := _heap.get_global_rect().get_center()
	for i in 22:
		_flying.append({
			"at": from + Vector2(randf_range(-60.0, 60.0), randf_range(-10.0, 10.0)),
			"speed": Vector2(randf_range(-160.0, 160.0), randf_range(-520.0, -320.0)),
			"pull": -900.0,  # they rise faster and faster, up and away
			"turn": randf_range(0.0, TAU),
			"life": 1.4,
		})
	var tween := create_tween().set_parallel()
	tween.tween_property(_card, "scale", Vector2(0.7, 0.7), 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.tween_property(_card, "modulate:a", 0.0, 0.3)
	tween.tween_property(_shade, "color:a", 0.0, 0.5)
	tween.chain().tween_interval(0.35)
	tween.chain().tween_callback(_gone)


func _gone() -> void:
	collected.emit()
	queue_free()


# Coins thrown out of the heap as the card opens.
func _burst() -> void:
	var from := _heap.get_global_rect().get_center()
	for i in 26:
		_flying.append({
			"at": from + Vector2(randf_range(-40.0, 40.0), 0.0),
			"speed": Vector2(randf_range(-420.0, 420.0), randf_range(-640.0, -300.0)),
			"pull": 1100.0,
			"turn": randf_range(0.0, TAU),
			"life": 1.6,
		})


func _move_coins(delta: float) -> void:
	var still: Array[Dictionary] = []
	for coin in _flying:
		var speed: Vector2 = coin.speed
		speed.y += float(coin.pull) * delta
		coin.speed = speed
		coin.at = (coin.at as Vector2) + speed * delta
		coin.turn = float(coin.turn) + 7.0 * delta
		coin.life = float(coin.life) - delta
		if float(coin.life) > 0.0:
			still.append(coin)
	_flying = still


# ---------- drawing ----------

func _build_shapes() -> void:
	_coin_flat = PongalPage.Shapes.new() \
		.polygon(PongalPage.ellipse(Vector2.ZERO, 15.0, 15.0, 20), COIN_EDGE) \
		.polygon(PongalPage.ellipse(Vector2.ZERO, 12.5, 12.5, 20), COIN) \
		.polygon(PongalPage.ellipse(Vector2.ZERO, 8.0, 8.0, 16), Color(COIN_DARK, 0.7)) \
		.build()
	var radius := 22.0
	var squash := 0.42
	_coin_lying = PongalPage.Shapes.new() \
		.polygon(PongalPage.ellipse(Vector2(0.0, radius * squash * 0.45), radius, radius * squash, 20), COIN_EDGE) \
		.polygon(PongalPage.ellipse(Vector2.ZERO, radius, radius * squash, 20), COIN) \
		.polygon(PongalPage.ellipse(Vector2.ZERO, radius * 0.68, radius * squash * 0.68, 16), COIN_DARK) \
		.polygon(PongalPage.ellipse(Vector2(0.0, -radius * squash * 0.08), radius * 0.6, radius * squash * 0.55, 16), COIN.lightened(0.1)) \
		.build()
	_spark = PongalPage.Shapes.new().polygon(PongalPage.sparkle(Vector2.ZERO, 1.0), Color.WHITE).build()
	for mirrored: bool in [false, true]:
		_sheaf_meshes.append(_sheaf_mesh(mirrored))


# A sheaf of paddy, tied in the middle, its heavy heads bowing outwards, standing on the origin.
func _sheaf_mesh(mirrored: bool) -> ArrayMesh:
	var shapes := PongalPage.Shapes.new()
	var outward := 1.0 if mirrored else -1.0
	var height := SHEAF_SIZE.y
	for k in 5:
		var top := Vector2.from_angle(-PI * 0.5 + (k - 2) * 0.16) * height * 0.74
		var head := top + Vector2(outward * SHEAF_SIZE.x * 0.34 + (k - 2) * 3.0, height * 0.2)
		var stalk := PackedVector2Array()
		for i in 7:
			var s := i / 6.0
			stalk.append(Vector2.ZERO.lerp(top, s / 0.67) if s <= 0.67 else top.lerp(head, (s - 0.67) / 0.33))
		var widths := PackedFloat32Array()
		widths.resize(stalk.size())
		widths.fill(2.6)
		shapes.strip(stalk, widths, STALK)
		for g in 6:
			var at := top.lerp(head, g / 5.0) + Vector2(0.0, 2.5)
			shapes.polygon(_ellipse(at, 4.6, 3.0, 0.6 * outward), GRAIN_EDGE)
			shapes.polygon(_ellipse(at - Vector2(0.4, 0.5), 3.6, 2.2, 0.6 * outward), GRAIN)
	# A few leaves at the foot, and the red knot that binds the sheaf
	for side: float in [-1.0, 1.0]:
		shapes.strip(PackedVector2Array([Vector2(0.0, -height * 0.2), Vector2(side * SHEAF_SIZE.x * 0.32, -height * 0.46)]),
			PackedFloat32Array([2.6, 1.2]), Color("7cb342"))
	shapes.strip(PackedVector2Array([Vector2(-9.0, -height * 0.3), Vector2(9.0, -height * 0.3)]), PackedFloat32Array([5.0, 5.0]), KUMKUM)
	return shapes.build()


func _draw_card() -> void:
	var rect := Rect2(Vector2.ZERO, _card.size)
	_card.draw_style_box(_panel, rect)
	_card.draw_style_box(_inner, rect.grow(-16.0))
	# A small kolam flower in each corner and a line of dots along the top and bottom
	for corner: Vector2 in [Vector2(40, 40), Vector2(rect.size.x - 40, 40), Vector2(40, rect.size.y - 40), Vector2(rect.size.x - 40, rect.size.y - 40)]:
		for k in 4:
			var angle := TAU * k / 4.0 + PI * 0.25
			_card.draw_colored_polygon(_ellipse(corner + Vector2.from_angle(angle) * 9.0, 8.0, 4.5, angle), KUMKUM if k % 2 == 0 else Color("ef6c00"))
		_card.draw_circle(corner, 4.0, GOLD_EDGE)
	var dots := int((rect.size.x - 140.0) / 22.0)
	for k in dots + 1:
		var x := 70.0 + k * (rect.size.x - 140.0) / dots
		_card.draw_circle(Vector2(x, 27.0), 2.6, KUMKUM if k % 2 == 0 else GOLD_EDGE)
		_card.draw_circle(Vector2(x, rect.size.y - 27.0), 2.6, KUMKUM if k % 2 == 0 else GOLD_EDGE)


func _draw_heap() -> void:
	var base := Vector2(_heap.size.x * 0.5, _heap.size.y - 8.0)
	for row in HEAP.size():
		for slot: float in HEAP[row]:
			_heap.draw_mesh(_coin_lying, null, Transform2D(0.0, base + Vector2(slot * 40.0, -row * 12.0)))
	# A glint that comes and goes on the top coin
	var glint := pow(maxf(0.0, sin(_time * 2.4)), 6.0)
	if glint > 0.05:
		_heap.draw_mesh(_spark, null, Transform2D(0.0, Vector2.ONE * 14.0 * glint, 0.0, base + Vector2(8.0, -48.0)), Color(1.0, 1.0, 0.92, glint))


func _draw_air() -> void:
	for coin in _flying:
		var fade := clampf(float(coin.life) / 0.4, 0.0, 1.0)
		_air.draw_mesh(_coin_flat, null, Transform2D(0.0, Vector2(absf(cos(float(coin.turn))) * 0.85 + 0.15, 1.0), 0.0, coin.at), Color(1.0, 1.0, 1.0, fade))


func _sheaf(mirrored: bool) -> Control:
	var sheaf := Control.new()
	sheaf.name = "Sheaf" + ("Right" if mirrored else "Left")
	sheaf.custom_minimum_size = SHEAF_SIZE
	sheaf.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sheaf.draw.connect(_draw_sheaf.bind(sheaf, mirrored))
	_sheaves.append(sheaf)
	return sheaf


func _draw_sheaf(c: Control, mirrored: bool) -> void:
	var sway := sin(_time * 2.0 + (1.3 if mirrored else 0.0)) * 0.05
	c.draw_mesh(_sheaf_meshes[1 if mirrored else 0], null, Transform2D(sway, Vector2(c.size.x * 0.5, c.size.y)))


func _ellipse(at: Vector2, rx: float, ry: float, turn: float = 0.0) -> PackedVector2Array:
	var shape := PackedVector2Array()
	for i in 20:
		var a := TAU * i / 20.0
		shape.append(at + Vector2(cos(a) * rx, sin(a) * ry).rotated(turn))
	return shape


func _label(label_name: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.name = label_name
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label
