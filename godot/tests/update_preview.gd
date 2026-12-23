extends Control
## Saves pictures of the "Update available" box without a server: over the menu, the "Update
## needed" kind, and over the login form. Use it to look at the box after a change.
##
## Run WITH a window (not --headless), from godot/; --position keeps it off the screen:
##   godot --path . --position -6000,-6000 res://tests/update_preview.tscn -- --profile=updatepreview --mute --shots=<folder>
## Add --resolution 1600x720 before the scene to see a tall phone's shape.

var _shots := ""
var _step := 0


func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--shots="):
			_shots = argument.trim_prefix("--shots=")
	DirAccess.make_dir_recursive_absolute(_shots)
	# A fake login: enough for the menu to show, no server is asked anything
	Game.remember_login = false
	Game.token = "preview"
	Game.user = {"id": 1, "username": "Sujin"}
	Game.player_id = "1"
	Game.coins = 155060
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	main.set("wait_for_server", false)  # no server here: the menu at once
	add_child(main)
	_run(main)


func _run(main: Control) -> void:
	await _wait(0.8)
	var box := main.get_node("UpdateBox") as UpdateBox
	Game.update = {"latestVersion": "1.0.8", "minimumVersion": null, "updateAvailable": true, "updateRequired": false,
		"storeUrl": "https://play.google.com/store/apps/details?id=app.nammarummy.com"}
	Game.update_changed.emit()
	await _wait(0.8)
	await _shot("available-menu")

	box.put_away()
	Game.update = {"latestVersion": "1.0.8", "minimumVersion": "1.0.8", "updateAvailable": true, "updateRequired": true,
		"storeUrl": "https://play.google.com/store/apps/details?id=app.nammarummy.com"}
	Game.update_changed.emit()
	await _wait(0.8)
	await _shot("required-menu")

	# Over the login form, as a player who is not logged in sees it when the app starts
	box.put_away()
	Game.token = ""
	Game.auth_changed.emit()
	await _wait(0.6)
	Game.update["updateRequired"] = false
	Game.update["minimumVersion"] = null
	Game.update_changed.emit()
	await _wait(0.8)
	await _shot("available-login")

	print("preview: %d pictures in %s (box %s)" % [_step, _shots, "open" if box.visible else "closed"])
	Sound.hush()
	get_tree().quit()


func _shot(label: String) -> void:
	_step += 1
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%02d-%s.png" % [_shots, _step, label])


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
