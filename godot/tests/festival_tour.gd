extends Control
## The festivals in the app as it is opened on their days, against a test server whose clock is
## set to them: the loading screen's Christmas and New Year looks (and the plain one on the days
## around them), the New Year's 50,000 coins in their box over the menu, the Pongal page with its
## 25,000 coins, the card alone after the festival, gifts waiting while a table is open, one thing
## at a time with the update box, and nothing shown twice.
##
## The app's day is set with Config.today_override (the phone's calendar); the server's with
## FESTIVAL_GIFT_NOW. Each part wants its own test server, started fresh:
##   FESTIVAL_GIFT_NOW=2027-01-02T10:00:00+05:30 node tests/test_server.js --fresh --port=3191 --db=My_Rummy_4f_test
##   godot --headless --path . res://tests/festival_tour.tscn -- --profile=fest4f --server=http://127.0.0.1:3191 --db=My_Rummy_4f_test --part=newyear
##   FESTIVAL_GIFT_NOW=2027-01-14T10:00:00+05:30 node tests/test_server.js --fresh --port=3191 --db=My_Rummy_4f_test
##   godot --headless --path . res://tests/festival_tour.tscn -- --profile=fest4f --server=http://127.0.0.1:3191 --db=My_Rummy_4f_test --part=pongal
## `--shots=<folder>` (with a window) saves a picture of each moment.

var _main: Control
var _part := ""
var _db := ""
var _shots := ""
var _step := 0
var _passed := 0
var _failed := 0


func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--part="):
			_part = argument.trim_prefix("--part=")
		elif argument.begins_with("--db="):
			_db = argument.trim_prefix("--db=")
		elif argument.begins_with("--shots="):
			_shots = argument.trim_prefix("--shots=")
	if not _shots.is_empty():
		DirAccess.make_dir_recursive_absolute(_shots)
	Game.logout()
	Game.remember_login = false
	_run()


func _run() -> void:
	match _part:
		"newyear":
			await _loading_looks()
			await _new_year_gift()
		"pongal":
			await _pongal()
		_:
			print("Give --part=newyear (server on 2 January) or --part=pongal (server on 14 January)")
			get_tree().quit(1)
			return
	Game.logout()
	Config.today_override = ""
	print("\nfestival tour (%s): %d passed, %d failed" % [_part, _passed, _failed])
	get_tree().quit(1 if _failed > 0 or _passed == 0 else 0)


# ---------- the loading screen ----------

func _loading_looks() -> void:
	print("\nThe loading screen, day by day")
	var looks := {
		"2026-12-24": "", "2026-12-25": "ChristmasLoading", "2026-12-26": "",
		"2026-12-31": "", "2027-01-01": "NewYearLoading", "2027-01-03": "NewYearLoading",
		"2027-01-04": "", "2027-01-14": "", "2027-12-25": "",
	}
	for day: String in looks:
		var parts := day.split("-")
		var look := LoadingScreen.festive_look({"year": int(parts[0]), "month": int(parts[1]), "day": int(parts[2])})
		var wanted: String = looks[day]
		var got: String = "" if look == null else str(look.get_script().get_global_name())
		_check("%s: %s" % [day, wanted if not wanted.is_empty() else "the usual look"], got == wanted, got)
		if look != null:
			look.free()

	# Christmas morning: the app opens over the Christmas look, which fills its bar before it goes
	await _open_app("2026-12-25")
	var screen := _loading_screen()
	var christmas := _festive(screen)
	_check("25 December 2026: the loading screen wears the Christmas look", christmas is ChristmasLoading)
	_check("from the boot splash (not the after-login start)", christmas != null and christmas.get("after_login") == false)
	_check("its own logo and suits are hidden", not _own(screen, "LoadingLogo").visible and not _own(screen, "LoadingSuits").visible)
	_check("the words go to the look, without dots (it adds its own)", christmas != null and christmas.get("status") == "Connecting to the game server", str(christmas.get("status") if christmas != null else ""))
	_check("the look covers the window", christmas != null and christmas.get_global_rect().size == get_viewport().get_visible_rect().size)
	await _shot("christmas-opening")
	var full_when_gone := [-1.0]
	screen.finished.connect(func() -> void: full_when_gone[0] = christmas.call("shown_progress"))
	var started := Time.get_ticks_msec()
	await _wait(2.0)
	await _shot("christmas-loading")
	_check("the menu shows after it", await _until(func() -> bool: return not _main.loading(), 30.0))
	_check("it stayed at least 3 seconds", Time.get_ticks_msec() - started >= 2900, str(Time.get_ticks_msec() - started))
	_check("its bar was full before it went", full_when_gone[0] >= 0.999, str(full_when_gone[0]))

	# The day after: the usual look
	await _open_app("2026-12-26")
	_check("26 December: the usual look again", _festive(_loading_screen()) == null and _own(_loading_screen(), "LoadingLogo").visible)
	await _until(func() -> bool: return not _main.loading(), 30.0)

	# 1 January: the New Year look, the old year turning into the new
	await _open_app("2027-01-01")
	screen = _loading_screen()
	var new_year := _festive(screen) as NewYearLoading
	_check("1 January 2027: the New Year look", new_year != null)
	started = Time.get_ticks_msec()
	full_when_gone = [-1.0]
	screen.finished.connect(func() -> void: full_when_gone[0] = new_year.shown_progress())
	await _wait(1.0)
	await _shot("new-year-2026")
	await _until(func() -> bool: return new_year.year_text() == "2027", 6.0)
	await _wait(0.6)
	await _shot("new-year-2027")
	_check("2026 turns into 2027 while it loads", new_year.year_text() == "2027", new_year.year_text())
	_check("the menu shows after it", await _until(func() -> bool: return not _main.loading(), 30.0))
	_check("it stayed until the greeting was all there (%.1f s)" % NewYearLoading.INTRO_SECONDS, Time.get_ticks_msec() - started >= int(NewYearLoading.INTRO_SECONDS * 1000.0) - 100, str(Time.get_ticks_msec() - started))
	_check("its bar was full before it went", full_when_gone[0] >= 0.999, str(full_when_gone[0]))

	# A server that cannot be reached: the box stays readable over the celebration
	var server := Game.server_url
	Game.server_url = "http://127.0.0.1:9"  # nothing answers there
	await _open_app("2027-01-02")
	screen = _loading_screen()
	new_year = _festive(screen) as NewYearLoading
	_check("no server: \"can't reach\" comes over the New Year look", await _until(func() -> bool: return _own(screen, "LoadingTrouble").visible, 30.0))
	await _wait(0.8)
	await _shot("new-year-cannot-connect")
	_check("the year and the bar make room for it", new_year._year.modulate.a < 0.05 and new_year._bar.modulate.a < 0.05)
	_check("the look is darkened under it", screen._scrim.color.a > 0.5, str(screen._scrim.color.a))
	_check("the box is on top", screen.get_child(screen.get_child_count() - 1).name == "LoadingTrouble")
	Game.server_url = server
	await _tap(_own(screen, "TryAgainButton"))
	_check("Try again: the look comes back", await _until(func() -> bool: return new_year._year.modulate.a > 0.95 and screen._scrim.color.a < 0.05))
	_check("and the menu shows once the server answers", await _until(func() -> bool: return not _main.loading(), 30.0))


# ---------- the New Year gift ----------

func _new_year_gift() -> void:
	print("\nThe New Year gift (the server's clock: 2 January, 10:00 India)")
	# Meena signs up on 2 January: her first connection brings the gift
	var meena := await _register("ny")
	_check("registered", not meena.is_empty())
	var box := await _gift_box()
	_check("the box shows over the menu once the loading screen has gone", box != null and _has("AvatarPill"))
	if box == null:
		return
	_check("the loading screen after the login wore the New Year look", _was_festive)
	await _wait(1.0)
	await _shot("new-year-gift-opens")
	_check("Happy New Year 2027!", box._title.text == "Happy New Year 2027!", box._title.text)
	_check("You've received 50,000 FREE COINS!", box._message.get_parsed_text() == "You've received 50,000 FREE COINS!", box._message.get_parsed_text())
	await _until(box.counted, 5.0)
	_check("it counts up to her coins now: 50,000 to start + 50,000", box._amount.text == "1,00,000" or box._amount.text == "100,000", box._amount.text)
	_check("and the menu says the same", Game.coins == 100000, str(Game.coins))
	await _shot("new-year-gift-counted")
	_main.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	await _wait(0.4)
	_check("the back button closes it", not is_instance_valid(box) or not box.visible)
	await _wait(0.6)

	# She opens the app again, on another phone, or after reinstalling: nothing more
	await _reopen_app("2027-01-02")
	await _wait(3.0)
	_check("opened again: no box, the server knows it was shown", _view() == null, str(_view()))
	_check("and no more coins", Game.coins == 100000, str(Game.coins))

	# A gift that arrives while a table is open waits for the menu
	var created: Dictionary = await Game.create_game("points", 2, 0, true)
	_check("a table opened", created.ok, str(created.get("error", "")))
	await _until(func() -> bool: return _main.get("_showing") == "lobby")
	Game.festival_gift.emit({"festival": "newyear-2027", "coins": 50000, "balance": 100000, "title": "Happy New Year 2027!", "message": "You've received 50,000 FREE COINS!"})
	await _wait(1.0)
	_check("told of a gift at the table: nothing over the table", _view() == null and _main.get("_showing") == "lobby")
	Game.leave()
	_check("back at the menu: the box", await _until(func() -> bool: return _view() is NewYearGiftBox))
	await _wait(0.5)
	await _tap(_node("GiftPlayButton"))
	_check("Let's Play! closes it", await _until(func() -> bool: return _view() == null))

	# One thing at a time: an update announced while the gift box is up waits for it
	print("\nThe gift box and the update box")
	Game.logout()
	await _until(func() -> bool: return not Game.is_logged_in())
	var ravi := await _register("ny")
	_check("Ravi registered", not ravi.is_empty())
	box = await _gift_box()
	_check("his gift box", box != null)
	Game.app_platform = "android"  # (on the PC it says windows)
	_check("meanwhile a newer app is announced (1.0.99)", _announce(["android", "1.0.99"]))
	await _until(Game.update_available, 5.0)
	await _wait(1.0)
	var update_box := _main.get_node("UpdateBox") as UpdateBox
	_check("the update box waits while the gift box is up", not update_box.visible and Game.update_available())
	if box != null:
		await _until(box.counted, 5.0)
		await _tap(_node("GiftPlayButton"))
	_check("then the update box", await _until(func() -> bool: return update_box.visible))
	await _wait(0.5)
	await _tap(_node("UpdateLaterButton"))
	_check("announcement withdrawn", _announce(["android", "1.0.8"]))


# ---------- Pongal ----------

func _pongal() -> void:
	print("\nPongal (the server's clock: 14 January, 10:00 India)")
	var priya := await _register("pg", "2027-01-14")
	_check("registered", not priya.is_empty())
	_check("14 January: the usual loading look (Pongal has its page instead)", not _was_festive)
	_check("the Pongal page shows over the menu", await _until(func() -> bool: return _view() is PongalPage, 10.0))
	var page := _view() as PongalPage
	if page == null:
		return
	await _wait(1.6)
	await _shot("pongal-page")
	_check("with the gift's card on it", await _until(page.showing_reward, 8.0))
	var card := page.find_child("PongalReward", true, false) as PongalReward
	_check("the card is for 25,000", card != null and card.coins == 25000 and card.festival == "pongal-2027")
	_check("HAPPY PONGAL 2027!", card != null and card.title_text == "HAPPY PONGAL 2027!", card.title_text if card != null else "")
	await _until(card.counted, 5.0)
	await _shot("pongal-card")
	_check("her coins: 50,000 to start + 25,000", Game.coins == 75000, str(Game.coins))
	_main.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	await _wait(0.4)
	_check("the back button does not close the page while the card is up", is_instance_valid(page) and page.showing_reward())
	await _tap(_node("CollectButton"))
	_check("Collect: the card goes", await _until(func() -> bool: return not page.showing_reward()))
	await _wait(0.3)
	await _tap(_node("LetsPlayButton"))
	_check("Let's Play: the page goes, the menu is there", await _until(func() -> bool: return _view() == null) and _has("AvatarPill"))

	# The next app start that day: the page again, without the card (the server knows it was shown)
	await _reopen_app("2027-01-14")
	_check("opened again on 14 January: the page again", await _until(func() -> bool: return _view() is PongalPage, 10.0))
	page = _view() as PongalPage
	await _wait(4.5)
	_check("but no card: the gift was shown", page != null and not page.showing_reward())
	_check("and no more coins", Game.coins == 75000, str(Game.coins))
	_main.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	_check("the back button closes the page", await _until(func() -> bool: return _view() == null))

	# 16 January: no page; a gift not shown yet comes on its own card
	await _reopen_app("2027-01-16")
	await _wait(2.0)
	_check("16 January: no Pongal page", _view() == null)
	Game.festival_gift.emit({"festival": "pongal-2027", "coins": 25000, "balance": 75000, "title": "HAPPY PONGAL 2027!", "message": "You've received 25,000 FREE COINS!"})
	_check("a gift after the festival: the card on its own", await _until(func() -> bool: return _view() is PongalReward))
	await _wait(1.8)
	await _shot("pongal-card-alone")
	await _tap(_node("CollectButton"))
	_check("Collect: it goes", await _until(func() -> bool: return _view() == null and _node("PongalReward") == null))

	# Arun's phone is a day behind India: his gift comes on 13 January by his calendar
	Game.logout()
	await _until(func() -> bool: return not Game.is_logged_in())
	var arun := await _register("pg", "2027-01-13")
	_check("Arun registered", not arun.is_empty())
	_check("13 January by his phone: his card on its own", await _until(func() -> bool: return _view() is PongalReward, 10.0))
	await _until((_view() as PongalReward).counted, 5.0)
	await _tap(_node("CollectButton"))
	await _until(func() -> bool: return _view() == null)

	# Two gifts at once, oldest first: one after the other, never on top of each other
	print("\nTwo gifts at once")
	await _reopen_app("2027-01-14")
	await _until(func() -> bool: return _view() is PongalPage, 10.0)
	_main.notification(NOTIFICATION_WM_GO_BACK_REQUEST)  # this start's page, seen
	await _until(func() -> bool: return _view() == null)
	_main.set("_festival_seen", {})
	Game.festival_gift.emit({"festival": "newyear-2027", "coins": 50000, "balance": 125000, "title": "Happy New Year 2027!", "message": "You've received 50,000 FREE COINS!"})
	Game.festival_gift.emit({"festival": "pongal-2027", "coins": 25000, "balance": 125000, "title": "HAPPY PONGAL 2027!", "message": "You've received 25,000 FREE COINS!"})
	_check("the older first: the New Year box", await _until(func() -> bool: return _view() is NewYearGiftBox))
	_check("and only that", _main.get_children().filter(func(child: Node) -> bool: return child is PongalPage or child is PongalReward).is_empty())
	await _wait(0.6)
	await _tap(_node("GiftPlayButton"))
	_check("then Pongal's card (its page was seen in this start)", await _until(func() -> bool: return _view() is PongalReward))
	await _until((_view() as PongalReward).counted, 5.0)
	await _tap(_node("CollectButton"))
	_check("and then nothing more", await _until(func() -> bool: return _view() == null))


# ---------- the app ----------

var _was_festive := false  # the last loading screen wore a festival look


# Opens the app afresh on `day` (by the phone's calendar), logged out or with the login it has
func _open_app(day: String) -> void:
	if _main != null:
		_main.queue_free()
		await get_tree().process_frame
	Config.today_override = day
	_main = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Control
	add_child(_main)
	await get_tree().process_frame


# The app opened again with the same login: a new game connection, as after a restart
func _reopen_app(day: String) -> void:
	Game.reconnect()
	await _open_app(day)
	_was_festive = _festive(_loading_screen()) != null
	await _until(func() -> bool: return not _main.loading() and Game.is_online(), 30.0)


# Signs up a throwaway player on `day`; returns their id, or "" when it failed
func _register(prefix: String, day: String = "2027-01-02") -> String:
	await _open_app(day)
	await _until(func() -> bool: return not _main.loading(), 30.0)
	var tag := "%06d%04d" % [int(Time.get_unix_time_from_system()) % 1000000, randi() % 10000]
	var registered: Dictionary = await Game.register("%s_%s" % [prefix, tag], "96%08d" % (randi() % 100000000), "secret12")
	if not registered.ok:
		print("could not register: %s" % registered.get("error", ""))
		return ""
	# The short loading screen after the login
	await _until(func() -> bool: return _main.loading(), 5.0)
	_was_festive = _festive(_loading_screen()) != null
	await _until(func() -> bool: return not _main.loading() and Game.is_online(), 30.0)
	return Game.player_id


func _gift_box() -> NewYearGiftBox:
	await _until(func() -> bool: return _view() is NewYearGiftBox, 10.0)
	return _view() as NewYearGiftBox


# The festival box, card or page over the menu, or null
func _view() -> Control:
	var view: Variant = _main.get("_festival_view")
	return view if is_instance_valid(view) else null


func _loading_screen() -> LoadingScreen:
	return _main.find_child("LoadingScreen", true, false) as LoadingScreen


func _festive(screen: LoadingScreen) -> Control:
	return screen.get("_festive") if screen != null else null


func _own(screen: LoadingScreen, node_name: String) -> CanvasItem:
	return screen.find_child(node_name, true, false) as CanvasItem


# Runs set-app-version's script on the test server's database
func _announce(words: Array) -> bool:
	var script := ProjectSettings.globalize_path("res://").path_join("../backend/src/database/app-version.js").simplify_path()
	OS.set_environment("DB_NAME", _db)
	OS.unset_environment("DATABASE_URL")
	var output: Array = []
	var code := OS.execute("node", PackedStringArray([script] + words), output, true)
	if code != 0:
		print("app-version %s: %s" % [" ".join(words), "".join(output)])
	Game.check_for_update()
	return code == 0


# ---------- input ----------

func _tap(control: Control) -> void:
	if control == null or not control.is_visible_in_tree():
		_check("there is something to tap", false, str(control))
		return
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


func _shot(label: String) -> void:
	_step += 1
	if _shots.is_empty() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s-%02d-%s.png" % [_shots, _part, _step, label])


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
