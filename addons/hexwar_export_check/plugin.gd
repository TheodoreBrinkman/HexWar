@tool
extends EditorPlugin
## Registers the export checks. Enable under Project > Project Settings > Plugins.
##   export_plugin.gd              - the game's own JSON-referenced assets (res://data/*.json)
##   res://mods/tools/mod_export_check.gd - the same check for each mod in res://mods/<id>/ (when that file exists)

const MOD_CHECK := "res://mods/tools/mod_export_check.gd"

var _export_plugin: EditorExportPlugin
var _mod_export_plugin: EditorExportPlugin


func _enter_tree() -> void:
	_export_plugin = preload("res://addons/hexwar_export_check/export_plugin.gd").new()
	add_export_plugin(_export_plugin)
	if ResourceLoader.exists(MOD_CHECK):
		_mod_export_plugin = load(MOD_CHECK).new()
		add_export_plugin(_mod_export_plugin)


func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)
	_export_plugin = null
	if _mod_export_plugin != null:
		remove_export_plugin(_mod_export_plugin)
		_mod_export_plugin = null
