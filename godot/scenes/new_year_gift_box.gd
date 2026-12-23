class_name NewYearGiftBox
extends MenuOverlay
## "Happy New Year 2027! You've received 50,000 FREE COINS!": shown once to every player, the
## first time the app hears of their New Year gift (see FestivalGift on the server, which has
## already added the coins by then). A gift box bursts open, coins fly out, and the balance
## counts up from what it was to what it is now.
##
## Whoever opens it tells the server when it is closed (`closed`), so it is not shown again.
## It closes with "Let's Play!", its tag, a tap beside it, or the phone's back button.
##
## Built in code, like the daily bonus: a night-blue panel in a gold frame, twinkling.

const NIGHT := Color("121a4a")
const GOLD_RIM := Color("ffca28")
const WORDS := Color("fff4dc")
const COUNT_SECONDS := 1.3

## Which gift this is, as the server names it, e.g. "newyear-2027".
var festival := ""

var _art: GiftArt
var _title: Label
var _message: RichTextLabel
var _amount: Label
var _coin: Control
var _play_button: Button
var _coins := 0
var _balance := 0
var _counted := 0  # the balance as the box shows it, counting up
var _time := 0.0
var _show: Tween


func _init() -> void:
	name = "NewYearGiftBox"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var shade := ColorRect.new()
	shade.name = "Shade"
	shade.color = Color(0.01, 0.01, 0.06, 0.78)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)

	var box := PanelContainer.new()
	box.name = "Box"
	box.anchor_left = 0.5
	box.anchor_right = 0.5
	box.anchor_top = 0.5
	box.anchor_bottom = 0.5
	box.offset_left = -330.0
	box.offset_right = 330.0
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.draw.connect(_draw_twinkles)
	add_child(box)

	# The header row MenuOverlay dresses: only the close tag, at the top right
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var close_button := Button.new()
	close_button.name = "GiftCloseButton"
	close_button.pressed.connect(close)
	header.add_child(close_button)
	column.add_child(header)
	box.add_child(column)

	# The gift and the words lie over the header row (a PanelContainer stacks its children)
	var layout := VBoxContainer.new()
	layout.name = "GiftLayout"
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.alignment = BoxContainer.ALIGNMENT_CENTER
	layout.add_theme_constant_override("separation", 10)
	box.add_child(layout)

	_art = GiftArt.new()
	_art.name = "GiftArt"
	_art.custom_minimum_size = Vector2(320, 200)
	_art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_art.opened.connect(_on_gift_opened)
	layout.add_child(_art)

	_title = Label.new()
	_title.name = "GiftTitle"
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 42)
	_title.add_theme_color_override("font_color", GOLD_RIM)
	_title.add_theme_color_override("font_outline_color", Color(0.3, 0.06, 0.2))
	_title.add_theme_constant_override("outline_size", 10)
	layout.add_child(_title)

	_message = RichTextLabel.new()
	_message.name = "GiftMessage"
	_message.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_message.bbcode_enabled = true
	_message.fit_content = true
	_message.scroll_active = false
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.custom_minimum_size.x = 560
	_message.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_message.add_theme_font_size_override("normal_font_size", 28)
	_message.add_theme_color_override("default_color", WORDS)
	_message.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	_message.add_theme_constant_override("outline_size", 5)
	layout.add_child(_message)

	var balance := HBoxContainer.new()
	balance.name = "GiftBalance"
	balance.mouse_filter = Control.MOUSE_FILTER_IGNORE
	balance.alignment = BoxContainer.ALIGNMENT_CENTER
	balance.add_theme_constant_override("separation", 10)
	var words := Label.new()
	words.text = "Your coins"
	words.add_theme_font_size_override("font_size", 24)
	words.add_theme_color_override("font_color", Color(WORDS, 0.8))
	balance.add_child(words)
	_coin = Control.new()
	_coin.custom_minimum_size = Vector2(30, 30)
	_coin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_coin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_coin.draw.connect(_draw_coin)
	balance.add_child(_coin)
	_amount = Label.new()
	_amount.name = "GiftAmount"
	_amount.add_theme_font_size_override("font_size", 30)
	_amount.add_theme_color_override("font_color", GOLD_RIM)
	balance.add_child(_amount)
	layout.add_child(balance)

	_play_button = Button.new()
	_play_button.name = "GiftPlayButton"
	_play_button.text = "Let's Play!"
	_play_button.custom_minimum_size = Vector2(260, 62)
	_play_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	Ui.tint_button(_play_button, Ui.PRIMARY)
	_play_button.pressed.connect(close)
	layout.add_child(_play_button)


func _ready() -> void:
	super._ready()
	var frame := Ui.box(NIGHT, 24, 34, 22)
	frame.border_color = GOLD_RIM
	frame.set_border_width_all(4)
	frame.shadow_color = Color(1.0, 0.75, 0.2, 0.28)
	frame.shadow_size = 22
	get_node("Box").add_theme_stylebox_override("panel", frame)
	for label: Control in [_title, _amount]:
		label.add_theme_font_override("font", Ui.bold_font)
	_message.add_theme_font_override("normal_font", Ui.bold_font)
	_play_button.add_theme_font_override("font", Ui.bold_font)
	_play_button.add_theme_font_size_override("font_size", 26)


## Shows a gift as the server describes it: { festival, coins, balance, title, message }.
func show_gift(gift: Dictionary) -> void:
	festival = str(gift.get("festival", ""))
	_coins = int(gift.get("coins", 0))
	_balance = int(gift.get("balance", 0))
	_title.text = str(gift.get("title", "Happy New Year 2027!"))
	_set_message(str(gift.get("message", "You've received %s FREE COINS!" % Ui.coins_text(_coins))))
	_counted = maxi(0, _balance - _coins)
	_amount.text = Ui.coins_text(_counted)
	_art.restart()
	for item: CanvasItem in [_title, _message]:
		item.modulate.a = 0.0
	open()
	if _show != null:
		_show.kill()
	_show = create_tween()
	_show.tween_interval(0.85)
	_show.tween_callback(Ui.pop_in.bind(_title))
	_show.tween_interval(0.2)
	_show.tween_callback(Ui.pop_in.bind(_message))
	_show.tween_interval(0.25)
	_show.tween_method(_count, float(_counted), float(_balance), COUNT_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_show.tween_callback(_on_counted)
	Sound.play("whoosh")


## True once the balance has counted up to what it is now.
func counted() -> bool:
	return _counted == _balance


func _process(delta: float) -> void:
	_time += delta
	if visible:
		get_node("Box").queue_redraw()


# The amount in the message stands out in gold.
func _set_message(message: String) -> void:
	var text := message.replace("[", "[lb]")
	var amount := "%s FREE COINS!" % Ui.coins_text(_coins)
	text = text.replace(amount, "[color=#ffca28]%s[/color]" % amount)
	_message.text = "[center]%s[/center]" % text


func _count(value: float) -> void:
	var now := int(roundf(value))
	var tick := maxi(1, _coins / 10)  # ten ticks for the whole gift
	if now / tick != _counted / tick:
		Sound.play("count")
	_counted = now
	_amount.text = Ui.coins_text(now)


func _on_counted() -> void:
	_counted = _balance
	_amount.text = Ui.coins_text(_balance)
	Ui.pulse(_amount, 1.25)
	Sound.play("win")


func _on_gift_opened(mouth: Vector2) -> void:
	Fx.sparkle(mouth, Fx.GOLD, 26)
	Fx.float_text(mouth - Vector2(0.0, 80.0), "+%s" % Ui.coins_text(_coins), Fx.GOLD, 52)
	Fx.confetti()
	Fx.fireworks(3, 1.2)


# Small stars twinkling on the panel, behind the words.
func _draw_twinkles() -> void:
	var box: Control = get_node("Box")
	var random := RandomNumberGenerator.new()
	random.seed = 7
	for index in 46:
		var at := Vector2(random.randf() * box.size.x, random.randf() * box.size.y)
		var twinkle := 0.5 + 0.5 * sin(_time * random.randf_range(1.0, 2.6) + index)
		box.draw_circle(at, random.randf_range(0.8, 2.0), Color(1.0, 0.95, 0.8, 0.12 + 0.4 * twinkle), true, -1.0, true)


func _draw_coin() -> void:
	var center := _coin.size / 2.0
	var radius := minf(center.x, center.y)
	_coin.draw_circle(center, radius, CoinLabel.RIM, true, -1.0, true)
	_coin.draw_circle(center, radius * 0.8, Ui.GOLD, true, -1.0, true)
	_coin.draw_arc(center, radius * 0.55, PI * 1.05, PI * 1.5, 10, CoinLabel.SHINE, maxf(1.5, radius * 0.16), true)


## A red gift box with a gold ribbon: it drops in, shakes, and bursts open, throwing coins up
## into the air; then light shines out of it.
class GiftArt extends Control:
	## When the lid comes off, at the box's mouth in screen units.
	signal opened(mouth: Vector2)

	const OPEN_AT := 0.75
	const RED := Color("d32f2f")
	const RED_DARK := Color("9a1b1b")
	const RIBBON := Color("ffca28")
	const RIBBON_DARK := Color("e0a000")
	const COINS := 14

	var _time := 10.0
	var _opened := true
	var _coins: Array[Vector2] = []  # how each coin flies: its speed sideways and upwards

	func restart() -> void:
		_time = 0.0
		_opened = false
		_coins.clear()
		for index in COINS:
			_coins.append(Vector2(randf_range(-200.0, 200.0), randf_range(-470.0, -330.0)))

	func _process(delta: float) -> void:
		_time += delta
		if not _opened and _time >= OPEN_AT:
			_opened = true
			opened.emit(get_global_transform() * _mouth())
			Sound.play("confetti")
		queue_redraw()

	func _mouth() -> Vector2:
		return Vector2(size.x / 2.0, size.y - 112.0)

	func _draw() -> void:
		var middle := size.x / 2.0
		var ground := size.y - 6.0
		var open := clampf((_time - OPEN_AT) / 0.35, 0.0, 1.0)
		# drops in, then shakes harder and harder until the lid flies off
		var drop := clampf(_time / 0.35, 0.0, 1.0)
		var fall := (1.0 - NewYearLoading._back_out(drop)) * -120.0
		var shake := 0.0
		if _time > 0.35 and _time < OPEN_AT:
			shake = sin(_time * 48.0) * 0.07 * (_time - 0.35) / (OPEN_AT - 0.35)
		draw_set_transform(Vector2(middle, ground + fall), shake, Vector2.ONE)

		# light pouring out once it is open, fading towards its ends (a ray too short to see
		# cannot be drawn)
		if open > 0.1:
			var mouth := Vector2(0, -100)
			var light := Color(1.0, 0.85, 0.4, 0.3)
			for ray in 11:
				var angle := -PI / 2.0 + (ray - 5.0) * 0.21 + sin(_time * 0.8) * 0.05
				var reach := 120.0 * open
				var tip_a := mouth + Vector2.from_angle(angle - 0.06) * reach
				var tip_b := mouth + Vector2.from_angle(angle + 0.06) * reach
				draw_polygon(PackedVector2Array([mouth, tip_a, tip_b]), PackedColorArray([light, Color(light, 0.0), Color(light, 0.0)]))

		# the box
		draw_rect(Rect2(-75, -100, 150, 100), RED)
		draw_rect(Rect2(28, -100, 47, 100), RED_DARK)
		draw_rect(Rect2(-11, -100, 22, 100), RIBBON)
		# coins resting in front, once it has opened
		if open > 0.0:
			for coin: Vector2 in [Vector2(-92, -12), Vector2(-70, -8), Vector2(84, -10), Vector2(102, -14), Vector2(-82, -26)]:
				_draw_coin(coin, 13.0, open)
		# the lid, off and turning away once open
		var lid_at := Vector2(0, -100) + Vector2(92, -38) * open
		draw_set_transform(Vector2(middle, ground + fall) + lid_at.rotated(shake), shake + 0.42 * open, Vector2.ONE)
		draw_rect(Rect2(-84, -30, 168, 30), RED)
		draw_rect(Rect2(-84, -6, 168, 6), RED_DARK)
		draw_rect(Rect2(-12, -30, 24, 30), RIBBON)
		# the bow
		draw_colored_polygon(PackedVector2Array([Vector2(0, -30), Vector2(-46, -58), Vector2(-40, -26)]), RIBBON)
		draw_colored_polygon(PackedVector2Array([Vector2(0, -30), Vector2(46, -58), Vector2(40, -26)]), RIBBON)
		draw_circle(Vector2(0, -32), 9.0, RIBBON_DARK, true, -1.0, true)
		draw_set_transform(Vector2.ZERO)

		# coins thrown up out of the box
		if open > 0.0:
			var flight := _time - OPEN_AT
			var mouth := _mouth()
			for coin in _coins:
				var at := mouth + coin * flight + Vector2(0.0, 900.0) * flight * flight * 0.5
				var fade := clampf(1.6 - flight, 0.0, 1.0)
				if fade > 0.0:
					_draw_coin(at, 14.0, fade)

	func _draw_coin(at: Vector2, radius: float, alpha: float) -> void:
		draw_circle(at, radius, Color(CoinLabel.RIM, alpha), true, -1.0, true)
		draw_circle(at, radius * 0.8, Color(Ui.GOLD, alpha), true, -1.0, true)
		draw_arc(at, radius * 0.55, PI * 1.05, PI * 1.5, 10, Color(CoinLabel.SHINE, alpha), maxf(1.5, radius * 0.16), true)
