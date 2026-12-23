extends Control
## The Christmas loading screen (scenes/christmas_loading.gd) on its own, with no server: the
## bar runs the way a real start does (quickly at first, a wait for the game server, the login,
## done), says "Ready!", and it all starts again. Close the window to stop. The game shows it
## only on 25 December 2026; this shows it on any day.
##
## Run WITH a window, from godot/ (or double-click christmas-demo.bat in the folder above):
##   godot --path . res://tests/christmas_preview.tscn -- --profile=christmas --mute
## Add --resolution 1600x720 before the scene to see a tall phone's shape.
## With --shots=<folder> it saves pictures through one run, checks, and quits.
## With --headless it only checks: the date rule, that the screen draws, the bar's end.

## [seconds, progress, what the line above the bar says]
const STEPS := [
	[0.3, 0.14, "Loading"],
	[1.3, 0.38, "Starting the game"],
	[2.9, 0.63, "Reaching the game server"],
	[4.7, 0.86, "Checking your login"],
	[6.1, 0.94, "Getting your table ready"],
]
const FINISH_AT := 7.2
const LOOP_SECONDS := 11.0
## When pictures are taken: the boot splash opening into the night, the greeting landing,
## Santa in the middle of the sky, the bar nearly there, and "Ready!"
const SHOTS := [[0.55, "opening"], [1.9, "greeting"], [3.5, "santa"], [5.6, "loading"], [8.4, "ready"]]

var _screen: ChristmasLoading
var _time := 0.0
var _shots := ""
var _checking := false
var _passed := 0
var _failed := 0


func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--shots="):
			_shots = argument.trim_prefix("--shots=")
	_checking = not _shots.is_empty() or DisplayServer.get_name() == "headless"
	if not _shots.is_empty():
		DirAccess.make_dir_recursive_absolute(_shots)
	theme = Ui.game_theme
	_screen = ChristmasLoading.new()
	_screen.name = "ChristmasLoading"
	add_child(_screen)
	if _checking:
		_run_checks()


func _process(delta: float) -> void:
	_time += delta
	for step in STEPS:
		if _time >= step[0] and _screen.progress < step[1]:
			_screen.set_progress(step[1])
			_screen.status = step[2]
	if _time >= FINISH_AT:
		_screen.finish()
	if _time >= LOOP_SECONDS and not _checking:
		_time = 0.0
		_screen.replay()


func _run_checks() -> void:
	_check("on 25 December it is on", ChristmasLoading.is_on({"year": 2026, "month": 12, "day": 25}))
	_check("on 24 December it is off", not ChristmasLoading.is_on({"year": 2026, "month": 12, "day": 24}))
	_check("from 26 December it is off again", not ChristmasLoading.is_on({"year": 2026, "month": 12, "day": 26}))
	_check("not on the 25th of another month", not ChristmasLoading.is_on({"year": 2027, "month": 1, "day": 25}))
	_check("but not next year's Christmas (2026 only)", not ChristmasLoading.is_on({"year": 2027, "month": 12, "day": 25}))
	var today := Time.get_date_dict_from_system()
	_check("today it follows the phone's calendar (%d-%02d-%02d)" % [today.year, today.month, today.day],
		ChristmasLoading.is_on() == (today.year == 2026 and today.month == 12 and today.day == 25))
	for layer in ["Backdrop", "Painter/Sky", "Painter/Land", "SkyLife", "LandLife", "ChristmasLogo", "Front"]:
		_check("the screen has its %s layer" % layer, _screen.has_node(layer))
	for shot in SHOTS:
		await _until(shot[0])
		await _shot(shot[1])
	await _until(FINISH_AT + 1.0)
	_check("the bar reaches the end and says Ready", _screen.shown_progress() >= 0.999)
	_check("the bar never went past what it was given", _screen.shown_progress() <= _screen.progress)
	if DisplayServer.get_name() != "headless":
		await _measure_speed()
	print("\nchristmas preview: %d passed, %d failed" % [_passed, _failed])
	get_tree().quit(1 if _failed > 0 else 0)


# How many frames a second this PC draws the screen at with nothing holding it back (no vsync):
# a measure of what the screen costs, not a promise about any phone
func _measure_speed() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var cap := Engine.max_fps
	Engine.max_fps = 0
	await _until(_time + 0.5)
	var frames := Engine.get_frames_drawn()
	var started := Time.get_ticks_usec()
	await _until(_time + 3.0)
	var seconds := (Time.get_ticks_usec() - started) / 1000000.0
	var fps := (Engine.get_frames_drawn() - frames) / seconds
	print("speed: %.0f frames a second, %.2f ms a frame (%dx%d)" % [fps, 1000.0 / fps, size.x, size.y])
	_check("it draws far faster than a screen refreshes (%.0f frames a second)" % fps, fps > 120.0)
	Engine.max_fps = cap
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)


func _until(seconds: float) -> void:
	while _time < seconds:
		await get_tree().process_frame


func _shot(shot_name: String) -> void:
	if _shots.is_empty():
		return
	await RenderingServer.frame_post_draw
	var path := _shots.path_join("christmas-%s.png" % shot_name)
	get_viewport().get_texture().get_image().save_png(path)
	print("picture: ", path)


func _check(what: String, ok: bool) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		print("FAIL  ", what)
