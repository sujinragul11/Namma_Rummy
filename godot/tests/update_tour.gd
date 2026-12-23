extends Control
## The "Update available" box, as an Android app at 1.0.7 sees it when it starts: nothing while
## no newer version is announced; the box with Update now / Later once one is; "Update needed"
## with no way past it when 1.0.7 may no longer play; never over a table, but as soon as the
## player is back at the menu; and asked again when the app comes back after a long time.
## The store is not really opened: the box's opener only notes the address.
##
## Run against a TEST server whose release cache is off (it registers a throwaway account and
## announces versions in that server's database with backend/src/database/app-version.js):
##   APP_RELEASE_CACHE_SECONDS=0 node tests/test_server.js --fresh --port=3611 --db=My_Rummy_upd_test
##   godot --headless --path . res://tests/update_tour.tscn -- --profile=updatetest --server=http://127.0.0.1:3611 --db=My_Rummy_upd_test

const PLAY_STORE := "https://play.google.com/store/apps/details?id=app.nammarummy.com"

var _main: Control
var _db := ""
var _opened: Array = []  # the addresses the box would have opened
var _passed := 0
var _failed := 0


func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--db="):
			_db = argument.trim_prefix("--db=")
	Game.logout()
	Game.app_platform = "android"
	Game.app_version = "1.0.7"
	_run()


func _run() -> void:
	if not _db.ends_with("_test"):
		print("Give the test server's database with --db=<name>_test")
		get_tree().quit(1)
		return

	# Nothing newer than 1.0.7: no box
	_check("1.0.7 announced", _announce(["android", "1.0.7", "--minimum", "none", "--store-url", "none"]))
	await _start_app()
	await _wait(1.5)
	_check("nothing newer: no box", not _box().visible)
	_check("the server answered", Game.update.get("latestVersion") == "1.0.7", str(Game.update))

	# 1.0.8 is out: the box over the login form
	_check("1.0.8 announced", _announce(["android", "1.0.8"]))
	await _start_app()
	_check("1.0.8 is out: the box opens by itself", await _until(func() -> bool: return _box().visible))
	await _wait(0.5)
	_check("its title", _label("UpdateTitle") == "Update available", _label("UpdateTitle"))
	_check("it names 1.0.8", _label("UpdateText").contains("1.0.8"), _label("UpdateText"))
	_check("it says the account is safe", _label("UpdateSafe").contains("coins"), _label("UpdateSafe"))
	_check("Later is offered", _node("UpdateLaterButton").is_visible_in_tree())
	_check("the close tag shows", _node("UpdateCloseButton").modulate.a > 0.5)
	_check("it lies over the login form", _main.get("_showing") == "home" and not Game.is_logged_in(), str(_main.get("_showing")))
	await _tap(_node("UpdateNowButton"))
	_check("Update now opens the Play Store app", _opened == ["market://details?id=app.nammarummy.com"], str(_opened))
	_check("and the box goes", not _box().visible)

	# Without the Play Store app, the store's web page
	_opened.clear()
	Game.open_store(func(address: String) -> Error:
		_opened.append(address)
		return FAILED if address.begins_with("market:") else OK)
	_check("no Play Store app: the web page", _opened == ["market://details?id=app.nammarummy.com", PLAY_STORE], str(_opened))

	# Later: gone until the app is opened again
	_opened.clear()
	await _start_app()
	_check("opened again: the box again", await _until(func() -> bool: return _box().visible))
	await _wait(0.5)
	await _tap(_node("UpdateLaterButton"))
	_check("Later closes it", not _box().visible)
	_check("Later opens nothing", _opened.is_empty(), str(_opened))
	Game.check_for_update()
	await _wait(1.5)
	_check("after Later it stays away in this run", not _box().visible)
	# Back after an hour in the background: asked again
	_main.set("_update_asked_at", Time.get_unix_time_from_system() - 2 * 60 * 60)
	_main.notification(NOTIFICATION_APPLICATION_RESUMED)
	_check("back after a long time: the box again", await _until(func() -> bool: return _box().visible))
	await _wait(0.5)
	_main.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	await _wait(0.3)
	_check("the back button closes it", not _box().visible)
	# Back after a short time: not asked
	_main.notification(NOTIFICATION_APPLICATION_RESUMED)
	await _wait(1.5)
	_check("back after a short time: no box", not _box().visible)

	# 1.0.7 may no longer play: "Update needed", and nothing gets past it
	_check("1.0.8 made the oldest allowed", _announce(["android", "1.0.8", "--minimum", "1.0.8"]))
	await _start_app()
	_check("must update: the box opens", await _until(func() -> bool: return _box().visible))
	await _wait(0.5)
	_check("its title says so", _label("UpdateTitle") == "Update needed", _label("UpdateTitle"))
	_check("it says why", _label("UpdateText").contains("can no longer be played"), _label("UpdateText"))
	_check("no Later", not _node("UpdateLaterButton").is_visible_in_tree())
	_check("no close tag", _node("UpdateCloseButton").modulate.a < 0.1 and _node("UpdateCloseButton").disabled)
	await _tap_at(Vector2(30, 30))  # the shade beside the box
	_check("a tap beside it does not close it", _box().visible)
	_main.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	await _wait(0.3)
	_check("the back button does not close it", _box().visible)
	var question := Ui.get_node("QuestionBox") as Window
	_check("the back button asks to close the game instead", question.visible and question.title == "Exit", question.title)
	Ui.close_dialogs()
	await _tap(_node("UpdateNowButton"))
	_check("Update now opens the store", _opened.size() == 1 and str(_opened[0]).begins_with("market://"), str(_opened))
	_check("and the box stays until the app is updated", _box().visible)
	_check("the menu cannot be reached behind it", _box().mouse_filter == Control.MOUSE_FILTER_STOP)

	# The announcement taken back while the box is up: it goes
	_check("the oldest allowed lifted", _announce(["android", "1.0.7", "--minimum", "none"]))
	Game.check_for_update()
	_check("nothing newer any more: the box goes", await _until(func() -> bool: return not _box().visible))

	# Never over a table: offered once the player is back at the menu
	_check("1.0.8 announced again", _announce(["android", "1.0.8"]))
	await _start_app()
	await _until(func() -> bool: return _box().visible)
	await _wait(0.5)
	await _tap(_node("UpdateLaterButton"))
	var tag := "%06d%04d" % [int(Time.get_unix_time_from_system()) % 1000000, randi() % 10000]
	var registered: Dictionary = await Game.register("up_" + tag, "96%08d" % (randi() % 100000000), "secret12")
	_check("registered", registered.ok, str(registered.get("error", "")))
	_check("the menu is shown", await _until(func() -> bool: return not _main.loading() and Game.is_online() and _has("AvatarPill")))
	var created: Dictionary = await Game.create_game("points", 2, 0, true)
	_check("a table opened", created.ok, str(created.get("error", "")))
	_check("the lobby is shown", await _until(func() -> bool: return _main.get("_showing") == "lobby"), str(_main.get("_showing")))
	await _wait(0.5)
	_main.set("_update_asked_at", Time.get_unix_time_from_system() - 2 * 60 * 60)
	_main.notification(NOTIFICATION_APPLICATION_RESUMED)
	await _wait(2.0)
	_check("asked again, but not shown at the table", not _box().visible and Game.update_available())
	_check("this app named its version: the server sent no message", not (Ui.get_node("MessageBox") as Window).visible)
	Game.leave()
	_check("back at the menu: the box", await _until(func() -> bool: return _box().visible))
	_check("the box is over the menu", _has("AvatarPill") and _main.get_child(_main.get_child_count() - 1) == _box())
	await _wait(0.5)
	await _tap(_node("UpdateLaterButton"))

	# An app that is up to date is never asked
	Game.app_version = "1.0.8"
	await _start_app()
	await _wait(2.0)
	_check("1.0.8 itself: no box", not _box().visible and not Game.update_available())
	Game.app_version = "1.0.10"
	Game.check_for_update()
	await _wait(1.5)
	_check("1.0.10 is newer than 1.0.8: no box", not _box().visible and not Game.update_available())

	Game.logout()
	print("\nupdate tour: %d passed, %d failed" % [_passed, _failed])
	get_tree().quit(1 if _failed > 0 or _passed == 0 else 0)


# The app as it is opened: a fresh main screen, which asks the server once it has seen it answer
func _start_app() -> void:
	if _main != null:
		_main.queue_free()
		await get_tree().process_frame
	Game.update = {}
	_opened.clear()
	_main = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Control
	add_child(_main)
	_box().opener = func(address: String) -> Error:
		_opened.append(address)
		return OK
	await _until(func() -> bool: return not _main.loading(), 30.0)


# Runs set-app-version's script on the test server's database
func _announce(words: Array) -> bool:
	var script := ProjectSettings.globalize_path("res://").path_join("../backend/src/database/app-version.js").simplify_path()
	OS.set_environment("DB_NAME", _db)
	OS.unset_environment("DATABASE_URL")
	var output: Array = []
	var code := OS.execute("node", PackedStringArray([script] + words), output, true)
	if code != 0:
		print("app-version %s: %s" % [" ".join(words), "".join(output)])
	return code == 0


func _box() -> UpdateBox:
	return _main.get_node("UpdateBox") as UpdateBox


func _label(node_name: String) -> String:
	var label := _node(node_name) as Label
	return label.text if label != null else ""


# ---------- input ----------

func _tap(control: Control) -> void:
	await _tap_at(control.get_global_transform_with_canvas() * (control.size / 2.0))


func _tap_at(at: Vector2) -> void:
	_touch(at, true)
	await get_tree().process_frame
	_touch(at, false)
	await _wait(0.3)


func _touch(at: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = 0
	event.pressed = down
	event.position = get_viewport().get_final_transform() * at
	Input.parse_input_event(event)
	Input.flush_buffered_events()


# ---------- helpers ----------

func _node(node_name: String) -> Variant:
	return _main.find_child(node_name, true, false)


func _has(node_name: String) -> bool:
	var found: Variant = _node(node_name)
	return found != null and (found as Node).is_inside_tree()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _until(condition: Callable, seconds: float = 8.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await get_tree().process_frame
	return condition.call()


func _check(what: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("ok    %s" % what)
	else:
		_failed += 1
		print("FAIL  %s  %s" % [what, detail])
