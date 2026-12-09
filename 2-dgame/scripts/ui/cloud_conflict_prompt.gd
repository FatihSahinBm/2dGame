extends Node

## res://scripts/ui/cloud_conflict_prompt.gd
## Story 2D-108: bulut kayıt çakışmasında oyuncuya seçim sunar (ana menü açılışında).
## Her çakışan yuva için iki sürüm (bu cihazdaki / buluttaki) zaman, oynama süresi ve bölümüyle
## gösterilir. Pencere Esc ile kapanmaz: oyuncu bir sürüm seçmeden çakışma çözülmez; seçilmeyen
## sürüm silinmez, SaveManager tarafından ayrı bir dosyada saklanır.

signal finished()

const DIALOG_SCENE: PackedScene = preload("res://scenes/ui/confirm_dialog.tscn")
const PlayStatsScript = preload("res://scripts/autoloads/play_stats.gd")

var _save_mgr: Node = null
var _dialog: Control = null
var _queue: Array[Dictionary] = []
var _current: Dictionary = {}


## Bekleyen çakışmaları sırayla sorar; çakışma yoksa false döner
func start(save_mgr: Node, host: Node) -> bool:
	if host == null or save_mgr == null or not save_mgr.has_method("get_cloud_conflicts"):
		return false
	_queue = save_mgr.get_cloud_conflicts()
	if _queue.is_empty():
		return false
	_save_mgr = save_mgr
	_dialog = DIALOG_SCENE.instantiate()
	host.add_child(_dialog)
	_dialog.set_process_unhandled_input(false) # Esc ile "seçmeden geçme" yok
	_dialog.confirmed.connect(func() -> void: _resolve(true))
	_dialog.cancelled.connect(func() -> void: _resolve(false))
	_show_next()
	return true


func is_open() -> bool:
	return _dialog != null and is_instance_valid(_dialog) and _dialog.visible


func _show_next() -> void:
	if _queue.is_empty():
		if is_instance_valid(_dialog):
			_dialog.queue_free()
		_dialog = null
		finished.emit()
		return
	_current = _queue.pop_front()
	_dialog.confirm_button.text = tr("CLOUD_CONFLICT_KEEP_DEVICE")
	_dialog.cancel_button.text = tr("CLOUD_CONFLICT_KEEP_CLOUD")
	_dialog.prompt(tr("CLOUD_CONFLICT_TITLE") % int(_current["slot"]), build_message(_current))
	# Tipik çakışmada (eski bulut kaydı) ilerleme bu cihazdadır; varsayılan odak onda
	_dialog.confirm_button.grab_focus()


func build_message(conflict: Dictionary) -> String:
	var reason: String = tr("CLOUD_CONFLICT_DELETED") if conflict.get("state") == "cloud_deleted" else tr("CLOUD_CONFLICT_DIFFERENT")
	var device_line: String = tr("CLOUD_CONFLICT_DEVICE_LINE") % _describe(conflict.get("device", {}))
	var cloud_line: String = tr("CLOUD_CONFLICT_CLOUD_LINE") % (_describe(conflict["cloud"]) if not (conflict.get("cloud", {}) as Dictionary).is_empty() else tr("CLOUD_CONFLICT_NO_SAVE"))
	return "%s\n\n%s\n%s\n\n%s" % [reason, device_line, cloud_line, tr("CLOUD_CONFLICT_SAFE_NOTE")]


func _describe(summary: Dictionary) -> String:
	if not bool(summary.get("valid", false)):
		return tr("CLOUD_CONFLICT_UNREADABLE")
	var stage: String = str(summary.get("stage_path", ""))
	if _save_mgr != null and _save_mgr.has_method("get_friendly_stage_name") and not stage.is_empty():
		stage = str(_save_mgr.get_friendly_stage_name(stage))
	var when: String = str(summary.get("timestamp", "")).replace("T", " ")
	return "%s  |  %s  |  %s" % [when, PlayStatsScript.format_time(float(summary.get("play_time", 0.0))), stage]


func _resolve(keep_device: bool) -> void:
	if _save_mgr != null and not _current.is_empty():
		_save_mgr.resolve_cloud_conflict(int(_current["slot"]), keep_device)
	_current = {}
	_show_next.call_deferred()
