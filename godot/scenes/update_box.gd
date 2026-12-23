class_name UpdateBox
extends MenuOverlay
## "Update available": a newer version of the app is out. Main opens it when the app starts
## (and when it comes back after a long time in the background) as soon as the server says so,
## over the login form or the menu, never over a game in progress.
##
## "Update now" opens the game's page in the store (GameClient.open_store); "Later", the tag
## or the back button close it until the app is opened again. When this version may no longer
## play, it is "Update needed": no Later, no tag, and it stays until the app is updated.
## The account lives on the server, so updating changes nothing about it: the box says so.
##
## Built in code, like Settings: a cream box with its title on a banner, the logo, the text
## and the buttons.

const BROWN := Color("5d4037")
const DIM := Color("8d6e63")
const UPDATE_COLOR := Color("43a047")
const LATER_COLOR := Color("78909c")
const LOGO := preload("res://assets/logo.png")

## Tests replace it to see which address would open; it answers like OS.shell_open.
var opener := Callable()

var _title: Label
var _text: Label
var _safe: Label
var _update_button: Button
var _later_button: Button
var _tag: Button
var _required := false


func _init() -> void:
	name = "UpdateBox"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var shade := ColorRect.new()
	shade.name = "Shade"
	shade.color = Color(0, 0, 0, 0.72)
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
	add_child(box)

	var column := VBoxContainer.new()
	column.name = "UpdateColumn"
	column.add_theme_constant_override("separation", 14)
	box.add_child(column)

	# The header row MenuOverlay dresses: the title on a banner, a tag to close
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 0)
	var left := Control.new()
	left.custom_minimum_size = Vector2(56, 0)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(left)
	_title = Label.new()
	_title.name = "UpdateTitle"
	_title.text = "Update available"
	header.add_child(_title)
	var right := Control.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(right)
	_tag = Button.new()
	_tag.name = "UpdateCloseButton"
	_tag.pressed.connect(close)
	header.add_child(_tag)
	column.add_child(header)

	var logo := TextureRect.new()
	logo.name = "UpdateLogo"
	logo.texture = LOGO
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = Vector2(0, 130)
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(logo)

	_text = Label.new()
	_text.name = "UpdateText"
	_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.add_theme_font_size_override("font_size", 24)
	_text.add_theme_color_override("font_color", BROWN)
	column.add_child(_text)

	_safe = Label.new()
	_safe.name = "UpdateSafe"
	_safe.text = "Your account, coins and friends stay just as they are."
	_safe.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_safe.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_safe.add_theme_font_size_override("font_size", 20)
	_safe.add_theme_color_override("font_color", DIM)
	column.add_child(_safe)

	var buttons := HBoxContainer.new()
	buttons.name = "UpdateButtons"
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 18)
	_later_button = Button.new()
	_later_button.name = "UpdateLaterButton"
	_later_button.text = "Later"
	_later_button.custom_minimum_size = Vector2(200, 64)
	_later_button.focus_mode = Control.FOCUS_NONE
	_later_button.add_theme_font_size_override("font_size", 26)
	_later_button.pressed.connect(close)
	buttons.add_child(_later_button)
	_update_button = Button.new()
	_update_button.name = "UpdateNowButton"
	_update_button.text = "Update now"
	_update_button.custom_minimum_size = Vector2(260, 64)
	_update_button.focus_mode = Control.FOCUS_NONE
	_update_button.add_theme_font_size_override("font_size", 26)
	_update_button.pressed.connect(_on_update_pressed)
	buttons.add_child(_update_button)
	column.add_child(buttons)


func _ready() -> void:
	super._ready()
	_update_button.add_theme_font_override("font", Ui.bold_font)
	Ui.tint_button(_update_button, UPDATE_COLOR)
	Ui.tint_button(_later_button, LATER_COLOR)


## Opens the box with what the server last said (Game.update); when it is open already, its
## words follow the new answer.
func open() -> void:
	_show()
	super.open()
	if _required:
		# The back button does what it does on the menu (asks to close the game), not close this
		remove_from_group(FriendsPanel.BACK_GROUP)
	else:
		add_to_group(FriendsPanel.BACK_GROUP)


func close() -> void:
	if _required and Game.update_required():
		return
	super.close()


## Takes the box off the screen although the player has not answered it (a table opened, or
## the announcement was taken back): unlike Later, it is offered again.
func put_away() -> void:
	if not visible:
		return
	visible = false
	remove_from_group(FriendsPanel.BACK_GROUP)


# The words for what the server last said
func _show() -> void:
	_required = Game.update_required()
	var latest := str(Game.update.get("latestVersion", ""))
	var named := "Namma Rummy %s" % latest if not latest.is_empty() else "A new Namma Rummy"
	if _required:
		_title.text = "Update needed"
		_text.text = "This version of Namma Rummy can no longer be played. Update to %s to keep playing." % latest
	else:
		_title.text = "Update available"
		_text.text = "%s is here! Update now to play the newest version of the game." % named
	_later_button.visible = not _required
	# The tag keeps its place, so the title stays in the middle
	_tag.modulate.a = 0.0 if _required else 1.0
	_tag.disabled = _required
	_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE if _required else Control.MOUSE_FILTER_STOP


func _on_update_pressed() -> void:
	Game.open_store(opener)
	# Back from the store without updating: the box has done its part for now, unless the app
	# cannot be played without the update
	close()
