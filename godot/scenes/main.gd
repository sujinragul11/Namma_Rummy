extends Control
## Shows the screen that fits the session: home (login or menu), the lobby, or the table.
## Screens never switch to one another directly; they change the session and this follows.
##
## Before any of them, the loading screen: when the app starts, until the game server has
## answered (and accepted a saved login), and after logging in, until the game connection is
## open. So the menu and the player's picture never show before the game can be played.
##
## It also looks after what a phone needs around the screens: keeping clear of the notch,
## the back button, and catching up after the app was in the background.
##
## And it offers a newer version of the app: it asks the server once the loading screen has
## seen it answer, and again when the app comes back after UPDATE_RECHECK_SECONDS in the
## background. The UpdateBox shows over the login form or the menu only; a player at a table
## gets it when they are back at the menu.
##
## And the festivals: the gifts the server tells of (FestivalGift on the server) show over the
## menu, the New Year's in a NewYearGiftBox and Pongal's on the Pongal page (PongalReward alone
## once the page has been seen, or after the festival); and the Pongal page shows by itself once
## per app start on its days. One thing at a time, never over a game or the update box; the
## server is told when a gift has been shown, so it stops telling. (The festival looks of the
## loading screen are LoadingScreen's.)

const SCREENS := {
	"home": preload("res://scenes/home.tscn"),
	"lobby": preload("res://scenes/lobby.tscn"),
	"table": preload("res://scenes/table.tscn"),
}
const FADE_SECONDS := 0.22
## Back from the background after this long, the app asks again whether a newer version is out
const UPDATE_RECHECK_SECONDS := 60 * 60

## False leaves out the loading screen: for tests that fake a login without a server.
var wait_for_server := true

var _showing := ""
var _drift: DriftingSuits
var _server_seen := false  # the loading screen has seen the server answer since the app started
var _connected_as := ""  # the player whose login the loading screen saw accepted; "" for none
var _update_box: UpdateBox
var _update_asked_at := 0.0  # unix time of the last question about a newer version; 0 for none
var _update_put_off := false  # the player chose "Later" since then
var _festival_gifts: Array[Dictionary] = []  # gifts the server told of, waiting for the menu
var _festival_view: Control  # the festival's box, card or page over the menu; null for none
var _festival_view_gift: Dictionary = {}  # the gift it shows; empty for the Pongal page alone
var _festival_seen := {}  # festival id -> true: this player's gift has been shown
var _pongal_page_shown := false  # since the app started

@onready var _screen: Control = %Screen


func _ready() -> void:
	theme = Ui.game_theme
	# Faint card suits rising over the felt, behind the home screen and the lobby
	_drift = DriftingSuits.new()
	add_child(_drift)
	move_child(_drift, _screen.get_index())
	Game.auth_changed.connect(_refresh)
	Game.state_changed.connect(_refresh)
	Game.invite_received.connect(_on_invite)
	Game.donkey.changed.connect(_refresh)
	Game.donkey.invite_received.connect(_on_donkey_invite)
	# Over every screen, under the messages and questions of Ui
	_update_box = UpdateBox.new()
	add_child(_update_box)
	_update_box.closed.connect(func() -> void: _update_put_off = true)
	_update_box.visibility_changed.connect(_show_festival, CONNECT_DEFERRED)  # one that waited for it
	Game.update_changed.connect(_offer_update)
	Game.festival_gift.connect(_on_festival_gift)
	get_viewport().size_changed.connect(_keep_clear_of_cutouts)
	_keep_clear_of_cutouts()
	_refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_on_back()
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		Game.resync()
		# Opened again after a long time: a newer version may have come out meanwhile. The wall
		# clock, as a phone's tick clock stands still while it sleeps.
		if _update_asked_at > 0.0 and Time.get_unix_time_from_system() - _update_asked_at >= UPDATE_RECHECK_SECONDS:
			_ask_for_update()


func _unhandled_input(event: InputEvent) -> void:
	# Escape does on a PC what the back button does on a phone
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_back()


## True while the loading screen is up. Tests wait for it to go before they look for the screens.
func loading() -> bool:
	return _showing == "loading"


func _refresh() -> void:
	if not Game.is_logged_in():
		_connected_as = ""  # whoever logs in next waits for the game connection again
		_forget_festival_gifts()
	var wanted := "home"
	if _must_wait():
		wanted = "loading"
	elif Game.is_logged_in():
		match Game.status():
			"waiting":
				wanted = "lobby"
			"playing", "round_over", "finished":
				wanted = "table"
			_:
				match Game.donkey.status():
					"waiting":
						wanted = "donkey_lobby"
					"playing", "finished":
						wanted = "donkey_table"
	if wanted == _showing:
		return
	if wanted == "home":
		_show_festival.call_deferred()  # a gift that waited for the end of a game, before
		_offer_update.call_deferred()  # an update that waited too
	else:
		_put_away_festival(true)  # a lobby or a table opens: shown again back at the menu
		if _update_box.visible:
			_update_box.put_away()
	# Back from a game, the menu opens on the game that was played
	if wanted in ["lobby", "table"]:
		DonkeyHome.chosen = false
	elif wanted.begins_with("donkey"):
		DonkeyHome.chosen = true

	# Not for the very first screen, and not into or out of the loading screen, which has its own
	if not _showing.is_empty() and _showing != "loading" and wanted != "loading":
		Sound.play("whoosh")
	var at_table := wanted in ["table", "donkey_table"]
	Sound.music("table" if at_table else "menu")
	_drift.visible = not at_table  # nothing moves behind the cards during a game
	var first := _showing.is_empty()
	_showing = wanted
	for child in _screen.get_children():
		child.queue_free()
	if wanted == "loading":
		var loading_screen := LoadingScreen.new()
		loading_screen.name = "LoadingScreen"
		loading_screen.after_login = not first  # at the start it takes over from the boot splash
		loading_screen.finished.connect(_on_loaded)
		_screen.add_child(loading_screen)
		return
	var screen: Control = SCREENS[wanted].instantiate() if SCREENS.has(wanted) else (DonkeyLobby.new() if wanted == "donkey_lobby" else DonkeyTable.new())
	_screen.add_child(screen)
	# The new screen fades in over the felt
	screen.modulate.a = 0.0
	screen.create_tween().tween_property(screen, "modulate:a", 1.0, FADE_SECONDS)


func _must_wait() -> bool:
	if not wait_for_server:
		return false
	if Game.is_logged_in():
		return _connected_as != Game.player_id
	return not _server_seen


# The server has answered and, with a login, accepted it: the game can be shown.
func _on_loaded() -> void:
	var first := not _server_seen
	_server_seen = true
	_connected_as = Game.player_id if Game.is_logged_in() else ""
	_refresh()
	if first:
		_ask_for_update()


func _ask_for_update() -> void:
	_update_asked_at = Time.get_unix_time_from_system()
	_update_put_off = false  # a new start (or a long time away): offered again
	Game.check_for_update()


# The server has said whether a newer version is out. Offered over the login form or the
# menu; at a table or in a lobby it waits until the player is back at the menu (_refresh).
func _offer_update() -> void:
	if not Game.update_available():
		_update_box.put_away()  # an announcement taken back
		return
	if _showing != "home" or (_update_put_off and not Game.update_required()):
		return
	if is_instance_valid(_festival_view):
		return  # offered once the festival's box or page has gone
	_update_box.open()


# The server has given us a festival's coins, or tells again of a gift not shown yet (it does on
# every connection until told). It waits for the menu: never over a game.
func _on_festival_gift(gift: Dictionary) -> void:
	var festival := str(gift.get("festival", ""))
	if _festival_seen.has(festival):
		Game.mark_festival_seen(festival)  # our word did not reach the server
		return
	if is_instance_valid(_festival_view) and _festival_view_gift.get("festival") == festival:
		return  # on screen now
	for waiting in _festival_gifts:
		if waiting.get("festival") == festival:
			return
	if festival == "pongal-2027" and _festival_view is PongalPage and _festival_view_gift.is_empty() and (_festival_view as PongalPage).show_reward(gift):
		_festival_view_gift = gift  # the Pongal page on screen shows its card
		return
	_festival_gifts.append(gift)
	_show_festival.call_deferred()


# The next gift, or the Pongal page of the day, over the menu: one at a time, not over the update
# box, and nothing while this version must be updated before anything else.
func _show_festival() -> void:
	if _showing != "home" or is_instance_valid(_festival_view) or _update_box.visible or Game.update_required():
		return
	while not _festival_gifts.is_empty():
		var gift: Dictionary = _festival_gifts.pop_front()
		match str(gift.get("festival", "")):
			"newyear-2027":
				var box := NewYearGiftBox.new()
				box.closed.connect(_on_festival_view_gone.bind(box))
				_open_festival_view(box, gift)
				box.show_gift(gift)
				return
			"pongal-2027":
				if PongalPage.is_on(Config.today()) and not _pongal_page_shown:
					_open_pongal_page(gift).show_reward(gift)
				else:
					# After the festival, or once its page has been seen: the card on its own
					var card := PongalReward.from_gift(gift)
					card.collected.connect(_on_festival_view_gone.bind(card))
					_open_festival_view(card, gift)
				return
		# Any other festival is one this version cannot show: a newer one will
	# The page itself, over the menu (not the login form: its gift comes with the login)
	if PongalPage.is_on(Config.today()) and not _pongal_page_shown and Game.is_logged_in():
		_open_pongal_page({})


func _open_pongal_page(gift: Dictionary) -> PongalPage:
	_pongal_page_shown = true
	var page := PongalPage.new()
	page.reward_closed.connect(_on_festival_gift_seen)
	page.done.connect(_on_festival_view_gone.bind(page))
	page.add_to_group(FriendsPanel.BACK_GROUP)  # the back button closes it (not while the card is up)
	_open_festival_view(page, gift)
	return page


func _open_festival_view(view: Control, gift: Dictionary) -> void:
	_festival_view = view
	_festival_view_gift = gift
	add_child(view)  # over the screens and the update box, under Ui's messages


# A gift has been shown: the server is told, so it stops telling.
func _on_festival_gift_seen(festival: String) -> void:
	_festival_seen[festival] = true
	Game.mark_festival_seen(festival)


# The box, the card or the page has gone: the next one may come, or the update box.
func _on_festival_view_gone(view: Control) -> void:
	if view != _festival_view:
		return
	var festival := str(_festival_view_gift.get("festival", ""))
	if not festival.is_empty() and not _festival_seen.has(festival):
		if view is PongalPage:
			_festival_gifts.push_front(_festival_view_gift)  # Let's Play came before its card did
		else:
			_on_festival_gift_seen(festival)
	_festival_view = null
	_festival_view_gift = {}
	if not view.is_queued_for_deletion():
		view.queue_free()
	_show_festival()
	_offer_update()


# A lobby or a table opens, or the player logged out: the festival's box or page goes, and with
# `keep_gift` its gift waits for the menu again.
func _put_away_festival(keep_gift: bool) -> void:
	if not is_instance_valid(_festival_view):
		return
	var festival := str(_festival_view_gift.get("festival", ""))
	if keep_gift and not festival.is_empty() and not _festival_seen.has(festival):
		_festival_gifts.push_front(_festival_view_gift)
	_festival_view.queue_free()
	_festival_view = null
	_festival_view_gift = {}


# Logged out: the next login brings its own gifts.
func _forget_festival_gifts() -> void:
	_festival_gifts.clear()
	_festival_seen.clear()
	if not _festival_view_gift.is_empty():
		_put_away_festival(false)


# The back button never throws the player out of a game without asking.
func _on_back() -> void:
	var scores := get_tree().get_first_node_in_group("score_board")
	if scores != null:
		scores.call("close")
		return
	if Ui.close_dialogs():
		return
	# A panel lying over the screen (the friends list) closes before the screen itself
	var panel := get_tree().get_first_node_in_group(FriendsPanel.BACK_GROUP)
	if panel != null:
		panel.call("close")
		return
	match _showing:
		"table":
			if Game.status() == "finished":
				Game.leave()
			else:
				Ui.confirm("Leave game", Ui.leave_game_warning(), "Leave", Game.leave)
		"lobby":
			Ui.confirm("Leave lobby", Ui.leave_lobby_warning(), "Leave", Game.leave)
		"donkey_table":
			if Game.donkey.status() == "finished":
				Game.donkey.leave()
			else:
				Ui.confirm("Leave game", DonkeyTable.leave_warning(), "Leave", Game.donkey.leave)
		"donkey_lobby":
			Ui.confirm("Leave room", DonkeyLobby.leave_warning(), "Leave", Game.donkey.leave)
		_:
			Ui.confirm("Exit", "Close Namma Rummy?", "Exit", _quit)


func _quit() -> void:
	Sound.hush()  # the engine reports a tune still playing when the game closes as a leak
	get_tree().quit()


# A friend calls us to their table. The question takes every touch until it is answered, so
# it never opens over a game in progress; the server does not send invitations there either.
func _on_invite(invite: Dictionary) -> void:
	var friend := str(invite.get("username", "A friend"))
	if _showing == "table" and Game.status() != "finished":
		Ui.notify("info", "%s invited you to a game" % friend)
		return
	Sound.play("go")
	Input.vibrate_handheld(200)
	var game := Game.name_of_game(invite.get("poolLimit"), invite.get("closedJoker", false), invite.get("deals"))
	var text := "%s invites you to a game of %s rummy for %d players." % [friend, game, int(invite.get("maxPlayers", 2))]
	if invite.get("again", false):
		# Someone we have just played with opened a new table with the same rules
		text = "%s wants to play again: %s rummy for %d players." % [friend, game, int(invite.get("maxPlayers", 2))]
	var stake := int(invite.get("stake", 0))
	var point_value := int(invite.get("pointValue", 0))
	if point_value > 0:
		text += "\n\n%s coins a point: you pay what your points cost, at most %s coins." % [Ui.coins_text(point_value), Ui.coins_text(stake)]
	elif stake > 0:
		text += "\n\nEntry: %s coins. The winner takes the pot." % Ui.coins_text(stake)
	Ui.confirm(
		"Game invitation",
		text,
		"Join",
		Game.join_by_code.bind(str(invite.get("roomCode", "")))
	)


# A friend calls us to their Donkey Master room. Not over a game in progress, as for rummy.
func _on_donkey_invite(invite: Dictionary) -> void:
	var friend := str(invite.get("username", "A friend"))
	var playing := (_showing == "table" and Game.status() != "finished") or (_showing == "donkey_table" and Game.donkey.status() == "playing")
	if playing or _showing in ["lobby", "donkey_lobby"]:
		Ui.notify("info", "%s invited you to Donkey Master" % friend)
		return
	Sound.play("go")
	Input.vibrate_handheld(200)
	var seats := int(invite.get("maxPlayers", 2))
	var text := "%s invites you to a game of Donkey Master for up to %d players." % [friend, seats]
	if invite.get("again", false):
		text = "%s wants to play Donkey Master again: up to %d players." % [friend, seats]
	var stake := int(invite.get("stake", 0))
	if stake > 0:
		text += "\n\nEntry: %s coins. The Donkey's entry goes to the Master." % Ui.coins_text(stake)
	var join := func() -> void:
		if Game.donkey.in_room():
			await Game.donkey.leave()  # a finished table we were still looking at
		Game.donkey.join_room(str(invite.get("roomCode", "")))
	Ui.confirm("Donkey Master invitation", text, "Join", join)


# Phones have notches and rounded corners; the system reports the area that is safe to use.
func _keep_clear_of_cutouts() -> void:
	if not OS.has_feature("mobile"):
		return
	var window_size := DisplayServer.window_get_size()
	var safe := DisplayServer.get_display_safe_area()
	if window_size.x <= 0 or window_size.y <= 0 or safe.size.x <= 0 or safe.size.y <= 0:
		return
	# Window pixels to the units the game is laid out in
	var units := get_viewport().get_visible_rect().size.x / float(window_size.x)
	_screen.offset_left = maxf(0.0, safe.position.x * units)
	_screen.offset_top = maxf(0.0, safe.position.y * units)
	_screen.offset_right = -maxf(0.0, (window_size.x - safe.end.x) * units)
	_screen.offset_bottom = -maxf(0.0, (window_size.y - safe.end.y) * units)
