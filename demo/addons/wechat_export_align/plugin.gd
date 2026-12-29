@tool
extends EditorPlugin

const ExportAlignPlugin = preload("res://addons/wechat_export_align/export_plugin.gd")

var _exporter: EditorExportPlugin


func _enter_tree() -> void:
	_exporter = ExportAlignPlugin.new()
	add_export_plugin(_exporter)


func _exit_tree() -> void:
	if _exporter != null:
		remove_export_plugin(_exporter)
		_exporter = null
