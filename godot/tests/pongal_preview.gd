extends Control
## Shows the Pongal page with no server: the sunrise, the pot boiling over, the kolam drawing
## itself and the greeting, then the card with the festival's coins as if the server had just
## given them. Collect closes the card and Let's Play the page; then R, or a tap, plays it again.
##
## To watch it (from rummy-multiplayer/): pongal-demo.bat
## By hand, from godot/:
##   godot --path . res://tests/pongal_preview.tscn -- --profile=pongalpreview
## Checks and pictures, closing by itself (pictures need a window; the checks end with the card on
## its own, as over the menu):
##   godot --path . res://tests/pongal_preview.tscn -- --profile=pongalpreview --mute --auto --shots=<folder>
## Add --resolution 1600x720 before the scene to see a tall phone's shape.
## How fast it draws (a window, no vsync, no card), printing frames a second and render times:
##   godot --path . res://tests/pongal_preview.tscn -- --profile=pongalpreview --mute --fps

## The gift as the server sends it (FestivalGift.greeting).
const GIFT := {
	"festival": "pongal-2027",
	"coins": 25000,
	"balance": 125000,
	"title": "HAPPY PONGAL 2027!",
	"message": "You've received 25,000 FREE COINS!",
}

var _auto := false
var _fps := false
var _shots := ""
var _step := 0
var _passed := 0
var _failed := 0
var _page: PongalPage
var _closed_gift := ""
var _finished := false
var _again: Label


func _ready() -> void:
	# The dummy display reports a square screen; exercise the actual landscape layout.
	if DisplayServer.get_name() == "headless":
		get_window().content_scale_size = Vector2i(1280, 720)
		get_window().content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	for argument in OS.get_cmdline_user_args():
		if argument == "--auto":
			_auto = true
		elif argument == "--fps":
			_fps = true
			_auto = true
		elif argument.begins_with("--shots="):
			_shots = argument.trim_prefix("--shots=")
			_auto = true
	if not _shots.is_empty():
		DirAccess.make_dir_recursive_absolute(_shots)
	theme = Ui.game_theme

	var back := ColorRect.new()
	back.color = Ui.FELT_DARK
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	_again = Label.new()
	_again.name = "AgainLabel"
	_again.text = "That was the Pongal page.\nPress R or tap to watch it again.  Esc closes."
	_again.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_again.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_again.set_anchors_preset(Control.PRESET_FULL_RECT)
	_again.add_theme_font_size_override("font_size", 32)
	_again.visible = false
	add_child(_again)

	_open()
	if _fps:
		_measure()
	elif _auto:
		_run()


func _open() -> void:
	_closed_gift = ""
	_finished = false
	_again.visible = false
	_page = PongalPage.new()
	_page.done.connect(_on_page_done)
	_page.reward_closed.connect(_on_reward_closed)
	add_child(_page)
	if not _fps:
		_page.show_reward(GIFT)  # as if the server answered at once: the page holds it a moment
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--hide="):  # with --fps: which of the page's layers cost what
			for layer_name in argument.trim_prefix("--hide=").split(","):
				(_page.get_node(layer_name) as CanvasItem).visible = false


# Frames a second with nothing holding them back: while the page comes in (the kolam drawing
# itself), once it has, and with the coins card over it.
func _measure() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var viewport := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport, true)
	await _frames_for("coming in", 3.5, viewport)
	await _wait(1.0)
	await _frames_for("still", 4.0, viewport)
	_page.show_reward(GIFT)
	await _wait(0.3)
	await _frames_for("with the card", 2.5, viewport)
	_quit(0)


func _frames_for(what: String, seconds: float, viewport: RID) -> void:
	var frames := 0
	var cpu := 0.0
	var gpu := 0.0
	var started := Time.get_ticks_usec()
	while Time.get_ticks_usec() - started < seconds * 1000000.0:
		await RenderingServer.frame_post_draw
		frames += 1
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(viewport)
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(viewport)
	var took := (Time.get_ticks_usec() - started) / 1000000.0
	print("%s: %.0f frames a second; per frame %.2f ms in all, render %.2f ms CPU, %.2f ms GPU"
		% [what, frames / took, took * 1000.0 / frames, cpu / frames, gpu / frames])


func _on_reward_closed(festival: String) -> void:
	_closed_gift = festival


func _on_page_done() -> void:
	_page.queue_free()
	_finished = true
	_again.visible = not _auto


func _unhandled_input(event: InputEvent) -> void:
	if _auto:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			_quit(0)
		elif event.keycode == KEY_R:
			if is_instance_valid(_page):
				_page.queue_free()
			_open()
	elif _finished and (event is InputEventMouseButton or event is InputEventScreenTouch) and not event.pressed:
		_open()


func _run() -> void:
	await _wait(1.0)
	_check("the page is up", is_instance_valid(_page) and _page.is_visible_in_tree())
	_check("no coins card yet", not _page.showing_reward())
	await _shot("greeting-dropping")

	await _wait(2.2)
	var play := _page.find_child("LetsPlayButton", true, false) as Button
	_check("Let's Play has come", play != null and play.visible)
	await _shot("page")

	await _wait(1.2)
	_check("the coins card is up", _page.showing_reward())
	await _shot("card-opening")

	await _wait(1.8)
	var reward := _page.find_child("PongalReward", true, false) as PongalReward
	_check("the coins have counted up", reward != null and reward.counted())
	_check("the card's title", _text(reward, "RewardTitle") == "HAPPY PONGAL 2027!", _text(reward, "RewardTitle"))
	_check("the coins on it", _text(reward, "RewardAmount") == "+25,000", _text(reward, "RewardAmount"))
	_check("the message", _text(reward, "RewardMessage") == "You've received 25,000 FREE COINS!", _text(reward, "RewardMessage"))
	_check("the balance", _text(reward, "RewardBalance") == "Your coins now: 1,25,000", _text(reward, "RewardBalance"))
	await _shot("card")

	await _press(reward.find_child("CollectButton", true, false) as Button)
	await _wait(1.3)
	_check("the card has gone", not _page.showing_reward())
	_check("the page said the card was closed, with the festival's id", _closed_gift == "pongal-2027", _closed_gift)
	await _shot("after-collect")

	await _press(play)
	_check("a gift that comes as the page goes is turned away", is_instance_valid(_page) and not _page.show_reward(GIFT))
	await _wait(0.8)
	_check("Let's Play closed the page", _finished)

	# The card on its own, as it goes over the menu for a gift that comes on another day
	var card := PongalReward.from_gift(GIFT)
	var card_collected := [false]
	card.collected.connect(func() -> void: card_collected[0] = true)
	add_child(card)
	await _wait(2.2)
	_check("the card alone has counted up", card.counted())
	_check("the card alone shows the gift", _text(card, "RewardAmount") == "+25,000"
		and _text(card, "RewardBalance") == "Your coins now: 1,25,000", _text(card, "RewardAmount"))
	await _shot("card-alone")
	await _press(card.find_child("CollectButton", true, false) as Button)
	await _wait(1.3)
	_check("the card alone was collected and went", card_collected[0] and not is_instance_valid(card))

	# Let's Play pressed just before the card is due: no card as the page fades (the menu gives
	# the gift its card on its own)
	_open()
	var card_opened := [false]
	_page.child_entered_tree.connect(func(node: Node) -> void: card_opened[0] = card_opened[0] or node is PongalReward)
	await _wait(PongalPage.REWARD_AT - 0.25)
	await _press(_page.find_child("LetsPlayButton", true, false) as Button)
	await _wait(0.8)
	_check("Let's Play just before the card: no card as the page goes", _finished and not card_opened[0])

	print("%d passed, %d failed" % [_passed, _failed])
	_quit(1 if _failed > 0 else 0)


# Sounds still playing at the end would be reported as leaks.
func _quit(code: int) -> void:
	Sound.hush()
	if is_instance_valid(_page):
		_page.queue_free()
	await get_tree().process_frame
	get_tree().quit(code)


func _text(node: Node, label_name: String) -> String:
	if node == null:
		return "(no card)"
	var label := node.find_child(label_name, true, false) as Label
	return label.text if label != null else "(no %s)" % label_name


# ---------- a finger (as in ui_tour) ----------

func _press(button: Button) -> void:
	if button == null or not button.is_visible_in_tree():
		_check("the button can be pressed", false)
		return
	var answered := [false]
	var on_pressed := func() -> void: answered[0] = true
	button.pressed.connect(on_pressed)
	var at := button.get_global_transform_with_canvas() * (button.size / 2.0)
	_touch(at, true)
	_touch(at, false)
	if is_instance_valid(button) and button.pressed.is_connected(on_pressed):
		button.pressed.disconnect(on_pressed)
	_check("%s answers a finger" % button.name, answered[0], "touched %s" % at)
	await get_tree().process_frame


func _touch(at: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = 0
	event.pressed = down
	event.position = get_viewport().get_final_transform() * at
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _shot(label: String) -> void:
	_step += 1
	if _shots.is_empty() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%02d-%s.png" % [_shots, _step, label])


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _check(what: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		print("FAIL  %s  %s" % [what, detail])
