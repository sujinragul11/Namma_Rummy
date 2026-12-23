extends Control
## The New Year 2027 demo, with no server: the loading screen as it will look from 1 to 3
## January (the boot splash giving way to the night, 2026 turning into 2027, fireworks, the
## greeting and the bar), the gift box an existing player then sees, and the short look right
## after a login. Checks what it can and saves a picture of each moment.
##
## Run WITH a window to see it or get the pictures (headless only checks), from godot/:
##   godot --path . res://tests/new_year_preview.tscn -- --profile=newyear --mute --shots=<folder>
## --loop plays it again and again instead of quitting: new-year-demo.bat in the repo root.
## Add --resolution 1600x720 before the scene to see a tall phone's shape.
## --record is for Godot's Movie Maker (--write-movie <file>.avi --fixed-fps 30 before the
## scene): it records through a silent audio driver, which Sound plays nothing through
## unless told to.

const PLAYER := "Meena"
const GIFT := {
	"festival": "newyear-2027",
	"coins": 50000,
	"balance": 62345,
	"title": "Happy New Year 2027!",
	"message": "You've received 50,000 FREE COINS!",
}

var _shots := ""
var _loop := false
var _demo := false  # --loop or --record: paced for watching, with a caption for each part
var _caption: Label
var _round := 0
var _step := 0
var _passed := 0
var _failed := 0
var _most_specks := 0


func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--shots="):
			_shots = argument.trim_prefix("--shots=")
		elif argument == "--loop":
			_loop = true
			_demo = true
		elif argument == "--record":
			_demo = true
			Sound._has_output = true
			Sound._in_focus = true
			Sound._apply_switches()
	if not _shots.is_empty():
		DirAccess.make_dir_recursive_absolute(_shots)
	theme = Ui.game_theme
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var felt := FeltBackground.new()
	felt.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(felt)
	if _demo:
		var layer := CanvasLayer.new()
		layer.layer = 45  # over the confetti
		add_child(layer)
		_caption = Label.new()
		_caption.theme = Ui.game_theme
		_caption.add_theme_font_size_override("font_size", 18)
		_caption.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
		_caption.add_theme_stylebox_override("normal", Ui.box(Color(0, 0, 0, 0.55), 10, 14, 6))
		_caption.position = Vector2(16, 16)
		layer.add_child(_caption)
	_run()


func _run() -> void:
	await get_tree().process_frame
	while true:
		await _app_start()
		await _gift()
		await _after_login()
		if _round == 0:
			_days()
		_round += 1
		if not _loop:
			break
		await _wait(1.2)
	print("\nnew year preview: %d passed, %d failed, %d pictures in %s; at most %d specks at once" % [_passed, _failed, _step, _shots, _most_specks])
	Sound.music("")
	await _wait(1.0)
	get_tree().quit(1 if _failed > 0 else 0)


# The app starts on 1 January: the loading screen, as LoadingScreen will drive it.
func _app_start() -> void:
	_say("Opening the app on 1, 2 or 3 January 2027")
	var holder := _holder()
	var screen := NewYearLoading.new()
	screen.status = "Connecting to the game server..."
	holder.add_child(screen)
	await _shot("boot-splash", screen)
	_check("the first frame is the boot splash's green and logo", screen._cover.visible and screen._cover.modulate.a > 0.9)
	_check("it stays long enough to see the year turn", screen.min_seconds() > NewYearLoading.TURN_AT + 1.0)

	await _until_time(screen, 0.95)
	await _shot("night-falls", screen)
	_check("the old year to begin with", screen.year_text() == "2026", screen.year_text())
	var bar: Array[float] = [screen._shown]
	await _until_time(screen, 1.3)
	screen.set_progress(0.4)  # the server has answered
	await _until_time(screen, 1.8)
	bar.append(screen._shown)
	await _shot("2026", screen)
	await _until_time(screen, NewYearLoading.TURN_AT - 0.35)
	await _shot("2026-gathers-light", screen)
	_check("not turned yet", screen.year_text() == "2026" and not screen._turned)
	await _until_time(screen, NewYearLoading.TURN_AT + 0.16)
	await _shot("the-year-turns", screen)
	_check("2027 once the year has turned", screen.year_text() == "2027", screen.year_text())
	await _until_time(screen, NewYearLoading.TURN_AT + 0.75)
	bar.append(screen._shown)
	await _shot("2027-fireworks", screen)
	await _until_time(screen, NewYearLoading.TURN_AT + 1.4)
	await _shot("happy-new-year", screen)
	await _until_time(screen, screen.min_seconds())
	bar.append(screen._shown)
	await _shot("all-there", screen)
	_check("the greeting is all there by min_seconds()", screen._greeting.all_in())
	_check("the bar moved on by itself and never went back", _rising(bar) and bar[-1] > 0.6, str(bar))
	_check("but does not reach the end before the game is ready", screen._shown < 0.95, str(screen._shown))
	_check("its percentage is shown", screen._percent.text == "%d%%" % int(floorf(screen._shown * 100.0)), screen._percent.text)

	if _demo:
		await _wait(1.8)  # a slow server: the celebration goes on meanwhile
	else:
		screen.set_trouble(true)
		await _wait(0.45)
		await _shot("room-for-trouble", screen)
		_check("the words make room for the 'can't reach the server' box", screen._year.modulate.a < 0.05 and screen._bar.modulate.a < 0.05)
		screen.set_trouble(false)
		await _wait(0.4)
		_check("and come back after", screen._year.modulate.a > 0.95)

	screen.finish()
	await _wait(0.7)
	_check("finish() fills the bar", screen._shown == 1.0 and screen._percent.text == "100%", str(screen._shown))
	_check("and says so", screen._status_label.text == "Ready!", screen._status_label.text)
	await _shot("ready", screen)
	screen.status = "Welcome back, %s!" % PLAYER
	await _wait(0.45)
	await _shot("welcome-back", screen)
	await _hold(0.5)
	await _leave(holder)


# Home, the first time the app hears of the gift: Meena had 12,345 coins.
func _gift() -> void:
	_say("Then, once per player: the New Year gift (Meena had 12,345 coins)")
	var box := NewYearGiftBox.new()
	add_child(box)
	var closed := [false]
	box.closed.connect(func() -> void: closed[0] = true)
	box.show_gift(GIFT)
	_check("it counts from what she had before", box._amount.text == "12,345", box._amount.text)
	await _wait(0.35)
	await _shot("gift-drops-in")
	await _wait(0.55)
	await _shot("gift-opens")
	await _wait(0.75)
	await _shot("gift-says")
	_check("Happy New Year 2027!", box._title.text == "Happy New Year 2027!", box._title.text)
	_check("You've received 50,000 FREE COINS!", box._message.get_parsed_text() == "You've received 50,000 FREE COINS!", box._message.get_parsed_text())
	await _until(box.counted, 4.0)
	_check("up to what she has now", box._amount.text == "62,345", box._amount.text)
	await _wait(0.7)
	await _shot("gift-counted")
	await _hold(2.4)
	await _press(box.find_child("GiftPlayButton", true, false))
	await _wait(0.2)
	_check("Let's Play! closes it, and says so (the server is then told it was seen)", closed[0] and not box.visible)
	box.queue_free()
	Fx.clear()
	await _wait(0.5)


# Right after logging in: no intro, the celebration is already on.
func _after_login() -> void:
	_say("Logging in on those days: the short version")
	var holder := _holder()
	var screen := NewYearLoading.new()
	screen.after_login = true
	screen.status = "Signing you in..."
	holder.add_child(screen)
	await _wait(0.4)
	await _shot("after-login", screen)
	_check("after a login: 2027 and the greeting from the start", screen.year_text() == "2027" and screen._greeting.all_in())
	_check("and a short stay", screen.min_seconds() < 2.0)
	await _until_time(screen, screen.min_seconds())
	screen.finish()
	screen.status = "Welcome, %s!" % PLAYER
	await _wait(0.6)
	await _shot("after-login-ready", screen)
	_check("the bar is full", screen._shown == 1.0)
	await _hold(0.8)
	await _leave(holder)


func _days() -> void:
	var days := [
		[2026, 12, 31, false], [2027, 1, 1, true], [2027, 1, 2, true], [2027, 1, 3, true],
		[2027, 1, 4, false], [2027, 12, 31, false], [2028, 1, 1, false],
	]
	for day: Array in days:
		var date := {"year": day[0], "month": day[1], "day": day[2]}
		_check("%d-%02d-%02d %s" % [day[0], day[1], day[2], "shows it" if day[3] else "does not"], NewYearLoading.is_on(date) == day[3])
	print("today (%s): %s" % [Time.get_date_string_from_system(), "on" if NewYearLoading.is_on() else "off"])


func _say(text: String) -> void:
	if _caption != null:
		_caption.text = text
		_caption.reset_size()


# Only when paced for watching
func _hold(seconds: float) -> void:
	if _demo:
		await _wait(seconds)


func _holder() -> Control:
	var holder := Control.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)
	return holder


# The way LoadingScreen leaves: a short fade.
func _leave(holder: Control) -> void:
	var tween := holder.create_tween()
	tween.tween_property(holder, "modulate:a", 0.0, 0.35).set_trans(Tween.TRANS_SINE)
	await tween.finished
	holder.queue_free()
	await _wait(0.4)


func _rising(values: Array[float]) -> bool:
	for index in range(1, values.size()):
		if values[index] < values[index - 1]:
			return false
	return true


func _until_time(screen: NewYearLoading, seconds: float) -> void:
	while screen._elapsed < seconds:
		_count_specks(screen)
		await get_tree().process_frame


func _until(test: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not test.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await get_tree().process_frame
	return true


func _count_specks(screen: NewYearLoading) -> void:
	_most_specks = maxi(_most_specks, screen._sky_fx.pieces.size() + screen._sparks.pieces.size() + screen._confetti.pieces.size())


func _press(button: BaseButton) -> void:
	if button == null or not button.is_visible_in_tree():
		_check("the button can be pressed", false)
		return
	var answered := [false]
	button.pressed.connect(func() -> void: answered[0] = true)
	var at := button.get_global_transform_with_canvas() * (button.size / 2.0)
	for down: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = 0
		event.pressed = down
		event.position = get_viewport().get_final_transform() * at
		Input.parse_input_event(event)
		Input.flush_buffered_events()
	_check("%s answers a finger" % button.name, answered[0])
	await get_tree().process_frame


func _shot(label: String, screen: NewYearLoading = null) -> void:
	if screen != null:
		_count_specks(screen)
	_step += 1
	if _shots.is_empty() or _round > 0:
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%02d-%s.png" % [_shots, _step, label])


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _check(what: String, ok: bool, detail: String = "") -> void:
	if _round > 0:
		return
	if ok:
		_passed += 1
	else:
		_failed += 1
		print("FAIL  %s  %s" % [what, detail])
