extends PanelContainer

## res://scripts/ui/keybind_dialog.gd
## Story 2D-116: Tuş Atamaları paneli. Ayarlar penceresine bir satır ekler ve onun üzerinde açılır.
## Düzenlenebilir eylemleri klavye/fare ve kontrolcü sütunlarıyla listeler; bir girdiye
## tıklanınca yeni girdiyi dinler, sonucu (atama, çakışma, ret) durum satırında açıklar.
## Atama kuralları /root/InputRemap içindedir; bu betik yalnızca arayüzdür.

const InputLabels = preload("res://scripts/components/input_labels.gd")
const InputRemapScript = preload("res://scripts/autoloads/input_remap.gd") # Yalnızca sonuç sabitleri için
const SELF_SCRIPT_PATH: String = "res://scripts/ui/keybind_dialog.gd"
const UNBOUND_TEXT: String = "—"

var _row_label: Label = null
var _open_button: Button = null
var _title: Label = null
var _hint: Label = null
var _status: Label = null
var _headers: Array[Label] = []
var _name_labels: Dictionary = {} # eylem -> Label
var _buttons: Dictionary = {}     # "eylem|sınıf" -> Button
var _reset_button: Button = null
var _back_button: Button = null

var _listening_action: String = ""
var _listening_class: String = ""


## Ayarlar ızgarasına "Tuş Atamaları" satırını ve paneli ekler (bir kez).
static func attach(dialog: Control, grid: GridContainer, after_node: Control) -> Control:
	if dialog == null or grid == null:
		return null
	var existing: Control = dialog.get_node_or_null("KeybindDialog") as Control
	if existing:
		return existing
	var panel: Control = (load(SELF_SCRIPT_PATH) as GDScript).new()
	panel.name = "KeybindDialog"
	dialog.add_child(panel)
	panel.call("_build", dialog, grid, after_node)
	return panel


func _build(dialog: Control, grid: GridContainer, after_node: Control) -> void:
	visible = false
	add_theme_stylebox_override("panel", dialog.get_theme_stylebox("panel")) # Ayarlar penceresiyle aynı zemin
	var at: int = after_node.get_index() + 1 if after_node and after_node.get_parent() == grid else grid.get_child_count()
	_row_label = Label.new()
	_row_label.name = "KeybindRowLabel"
	grid.add_child(_row_label)
	grid.move_child(_row_label, mini(at, grid.get_child_count() - 1))
	_open_button = Button.new()
	_open_button.name = "KeybindOpenButton"
	grid.add_child(_open_button)
	grid.move_child(_open_button, mini(at + 1, grid.get_child_count() - 1))
	_open_button.pressed.connect(open)

	var margin: MarginContainer = MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	add_child(margin)
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)
	_title = _label(box, HORIZONTAL_ALIGNMENT_CENTER, 16)
	_hint = _label(box, HORIZONTAL_ALIGNMENT_CENTER, 11)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	box.add_child(scroll)
	var list: GridContainer = GridContainer.new()
	list.name = "KeybindList"
	list.columns = 3
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("h_separation", 10)
	scroll.add_child(list)
	for i: int in range(3):
		_headers.append(_label(list, HORIZONTAL_ALIGNMENT_LEFT, 11))

	var remap: Node = _remap()
	var actions: Array = remap.EDITABLE if remap else []
	for action: String in actions:
		_name_labels[action] = _label(list, HORIZONTAL_ALIGNMENT_LEFT, 12)
		for device_class: String in [InputLabels.KBM, InputLabels.PAD]:
			var button: Button = Button.new()
			button.name = "Bind_%s_%s" % [action, device_class]
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.clip_text = true
			button.pressed.connect(_start_listening.bind(action, device_class))
			list.add_child(button)
			_buttons[_key(action, device_class)] = button

	_status = _label(box, HORIZONTAL_ALIGNMENT_CENTER, 11)
	_status.name = "KeybindStatus"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(0.0, 34.0)
	var footer: HBoxContainer = HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 12)
	box.add_child(footer)
	_reset_button = Button.new()
	_reset_button.name = "KeybindResetButton"
	_reset_button.pressed.connect(_on_reset_pressed)
	footer.add_child(_reset_button)
	_back_button = Button.new()
	_back_button.name = "KeybindBackButton"
	_back_button.pressed.connect(close)
	footer.add_child(_back_button)

	dialog.visibility_changed.connect(func() -> void:
		if not dialog.visible:
			close()
	)
	if remap:
		remap.bindings_changed.connect(refresh)
	var input_mgr: Node = get_node_or_null("/root/InputControllerManager")
	if input_mgr and input_mgr.has_signal("gamepad_type_changed"):
		input_mgr.gamepad_type_changed.connect(func(_type: int) -> void: refresh())
	var loc_mgr: Node = get_node_or_null("/root/LocalizationManager")
	if loc_mgr and loc_mgr.has_signal("locale_changed"):
		loc_mgr.locale_changed.connect(func(_locale: String) -> void: refresh())
	refresh()


func open() -> void:
	_stop_listening()
	_status.text = ""
	refresh()
	show()
	move_to_front()
	if _back_button.is_inside_tree():
		_back_button.grab_focus()


func close() -> void:
	if not visible:
		return
	_stop_listening()
	hide()
	if _open_button and _open_button.is_visible_in_tree():
		_open_button.grab_focus()


func is_listening() -> bool:
	return not _listening_action.is_empty()


func refresh() -> void:
	if _title == null:
		return
	_row_label.text = tr("KEYBIND_ROW_LABEL")
	_open_button.text = tr("KEYBIND_OPEN")
	_title.text = tr("KEYBIND_TITLE")
	_hint.text = tr("KEYBIND_HINT")
	_headers[0].text = tr("KEYBIND_COL_ACTION")
	_headers[1].text = tr("KEYBIND_COL_KBM")
	_headers[2].text = tr("KEYBIND_COL_PAD")
	_reset_button.text = tr("KEYBIND_RESET")
	_back_button.text = tr("BTN_BACK")
	var remap: Node = _remap()
	if remap == null:
		return
	for action: String in _name_labels:
		(_name_labels[action] as Label).text = remap.action_display_name(action)
		for device_class: String in [InputLabels.KBM, InputLabels.PAD]:
			var button: Button = _buttons[_key(action, device_class)] as Button
			if is_listening() and action == _listening_action and device_class == _listening_class:
				button.text = tr("KEYBIND_LISTENING")
				continue
			var text: String = remap.get_label(action, device_class, _pad_type())
			button.text = text if not text.is_empty() else UNBOUND_TEXT


func _start_listening(action: String, device_class: String) -> void:
	_listening_action = action
	_listening_class = device_class
	_status.text = ""
	refresh()


func _stop_listening() -> void:
	_listening_action = ""
	_listening_class = ""


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if not is_listening():
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			close()
		return
	if event is InputEventMouseMotion:
		return
	# Dinlerken hiçbir girdi menüye veya oyuna ulaşmaz
	get_viewport().set_input_as_handled()
	# İptal: klavyede ESC, kontrolcüde START (ikisi de duraklatmaya ayrılmış, atanamaz)
	var is_escape: bool = event is InputEventKey and event.pressed and KEY_ESCAPE in [(event as InputEventKey).physical_keycode, (event as InputEventKey).keycode]
	var is_start: bool = event is InputEventJoypadButton and event.pressed and (event as InputEventJoypadButton).button_index == JOY_BUTTON_START
	if is_escape or is_start:
		_finish(tr("KEYBIND_MSG_CANCELLED"))
		return
	var candidate: InputEvent = InputLabels.capture(event)
	if candidate == null or InputLabels.is_left_stick(candidate): # Sol çubuk harekete ayrılmıştır; oynaması yok sayılır
		return
	if InputLabels.class_of(candidate) != _listening_class:
		_status.text = tr("KEYBIND_MSG_WRONG_DEVICE_KBM" if _listening_class == InputLabels.KBM else "KEYBIND_MSG_WRONG_DEVICE_PAD")
		return
	_assign(candidate)


func _assign(candidate: InputEvent) -> void:
	var remap: Node = _remap()
	if remap == null:
		_finish("")
		return
	var action: String = _listening_action
	var report: Dictionary = remap.rebind(action, candidate, _pad_type())
	var input_label: String = str(report["label"])
	var result: int = int(report["result"])
	# Reddedilen atamalarda dinleme sürer: başka bir girdi denenebilir
	if result == InputRemapScript.Result.RESERVED:
		_status.text = tr("KEYBIND_MSG_RESERVED") % input_label
		return
	if result == InputRemapScript.Result.WOULD_UNBIND:
		_status.text = tr("KEYBIND_MSG_WOULD_UNBIND") % [input_label, _names(report["blocked_by"])]
		return
	if result == InputRemapScript.Result.INVALID:
		_status.text = tr("KEYBIND_MSG_WRONG_DEVICE_KBM" if _listening_class == InputLabels.KBM else "KEYBIND_MSG_WRONG_DEVICE_PAD")
		return
	var parts: PackedStringArray = PackedStringArray([tr("KEYBIND_MSG_OK") % [remap.action_display_name(action), input_label]])
	if not (report["taken_from"] as Array).is_empty():
		parts.append(tr("KEYBIND_MSG_TAKEN") % [input_label, _names(report["taken_from"])])
	if not (report["given_old_to"] as Array).is_empty():
		parts.append(tr("KEYBIND_MSG_SWAPPED") % [_names(report["given_old_to"]), str(report["old_label"])])
	if not (report["shared_with"] as Array).is_empty():
		parts.append(tr("KEYBIND_MSG_SHARED") % [input_label, _names(report["shared_with"])])
	_finish(" ".join(parts))


## Dinlemeyi bitirir, durumu yazar ve odağı ilgili düğmeye geri verir
func _finish(message: String) -> void:
	var button: Button = _buttons.get(_key(_listening_action, _listening_class)) as Button
	_stop_listening()
	refresh()
	_status.text = message
	if button and button.is_inside_tree():
		button.grab_focus()


func _on_reset_pressed() -> void:
	var remap: Node = _remap()
	if remap:
		remap.reset_to_defaults()
	_status.text = tr("KEYBIND_MSG_RESET")


func _names(actions: Array) -> String:
	var remap: Node = _remap()
	var names: PackedStringArray = PackedStringArray()
	for action: String in actions:
		names.append("«%s»" % (remap.action_display_name(action) if remap else action))
	return ", ".join(names)


func _pad_type() -> int:
	var input_mgr: Node = get_node_or_null("/root/InputControllerManager")
	var pad_type: int = int(input_mgr.current_gamepad_type) if input_mgr else 0
	return pad_type if pad_type > 0 else InputLabels.PAD_XBOX


func _remap() -> Node:
	return get_node_or_null("/root/InputRemap") if is_inside_tree() else null


func _key(action: String, device_class: String) -> String:
	return "%s|%s" % [action, device_class]


func _label(parent: Node, alignment: HorizontalAlignment, font_size: int) -> Label:
	var label: Label = Label.new()
	label.horizontal_alignment = alignment
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label
