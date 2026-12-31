extends Control
## Multiplayer lobby. First screen: name, address and port, then Host or Join. Once connected: the
## seat list (everyone sees everyone's faction, force size and ready state), the agreed rules (the
## host edits them), the player's own ForceEditor, Ready, and Start (host only, once everyone is
## ready). Starting loads the battle on every machine; see the Net autoload for the sync model.
## All the fixed controls are in lobby.tscn; the seat list (SeatRow scenes) and the mod list are filled in here.

const SEAT_ROW: PackedScene = preload("res://game/lobby/seat_row.tscn")
const MatchRules = preload("res://game/net/match_rules.gd")
const RULES_HOLD_MS := 1500 # how long after an edit the leader's controls win over the replicated rules

# Remembered between visits.
static var _saved_name := "Player"
static var _saved_address := "127.0.0.1"
static var _saved_port := Net.DEFAULT_PORT

@onready var _connect_panel: Control = %ConnectPanel
@onready var _lobby_panel: Control = %LobbyPanel
@onready var _name_edit: LineEdit = %NameEdit
@onready var _transport_option: OptionButton = %TransportOption
@onready var _address_field: LabelledField = %AddressField
@onready var _address_edit: LineEdit = %AddressEdit
@onready var _port_field: Control = %PortField
@onready var _port_spin: SpinBox = %PortSpin
@onready var _connect_status: Label = %ConnectStatus
@onready var _host_button: Button = %HostButton
@onready var _join_button: Button = %JoinButton
@onready var _connect_back_button: Button = %ConnectBackButton
@onready var _shape_option: OptionButton = %ShapeOption
@onready var _biome_option: OptionButton = %BiomeOption
@onready var _env_picker: EnvPicker = %EnvPicker
@onready var _field_check: CheckBox = %FieldCheck
@onready var _field_edit_button: Button = %FieldEditButton
@onready var _budget_spin: SpinBox = %BudgetSpin
@onready var _min_spin: SpinBox = %MinSpin
@onready var _max_spin: SpinBox = %MaxSpin
@onready var _mods_box: HFlowContainer = %ModsBox
@onready var _seat_box: VBoxContainer = %SeatBox
@onready var _editor: ForceEditor = %ForceEditor
@onready var _leave_button: Button = %LeaveButton
@onready var _invite_button: Button = %InviteButton
@onready var _steam_label: Label = %SteamLabel
@onready var _status: Label = %StatusLabel
@onready var _ready_button: Button = %ReadyButton
@onready var _start_button: Button = %StartButton

var _rules_hold_until := 0 # while the leader is editing the rules, don't let the replicated copy fight the controls
var _field_editor: FieldEditor
var _building := false # true while controls are being set from the network state (ignore their signals)
var _shown_rules: Dictionary = {}
var _mod_checks: Dictionary[CheckBox, String] = {} # each mod checkbox (the host's list) -> the mod's share entry
var _editor_initialised := false


func _ready() -> void:
	_setup_controls()
	_connect_signals()
	_update_transport()
	Net.lobby_changed.connect(_refresh)
	Net.mods_changed.connect(_on_mods_changed)
	Net.join_failed.connect(_on_join_failed)
	Net.disconnected.connect(_on_disconnected)
	Net.game_started.connect(func() -> void: SceneRouter.go_to(MapKind.battle_scene(MapKind.of_layout(SceneRouter.setup.field_layout))))
	_refresh()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_on_back()


## Gives the controls declared in the scene their starting values.
func _setup_controls() -> void:
	_name_edit.text = _saved_name
	_name_edit.max_length = Net.MAX_NAME_LENGTH
	_transport_option.set_item_disabled(0, not Net.steam_available())
	_transport_option.selected = 0 if (Net.transport == Net.TRANSPORT_STEAM and Net.steam_available()) else 1
	_address_edit.text = _saved_address
	_port_spin.value = _saved_port
	for shape: String in GameSetup.SHAPES:
		_shape_option.add_item(GameSetup.SHAPE_LABELS[shape])
	for id: String in Biome.IDS:
		_biome_option.add_item(Biome.LABELS[id])


func _connect_signals() -> void:
	_transport_option.item_selected.connect(func(_i: int) -> void: _update_transport())
	_host_button.pressed.connect(_on_host_pressed)
	_join_button.pressed.connect(_on_join_pressed)
	_connect_back_button.pressed.connect(_on_back)
	_shape_option.item_selected.connect(func(_i: int) -> void: _send_rules())
	_biome_option.item_selected.connect(func(_i: int) -> void: _send_rules())
	_env_picker.changed.connect(_send_rules)
	_field_check.toggled.connect(_on_field_toggled)
	_field_edit_button.pressed.connect(_open_field_editor)
	_budget_spin.value_changed.connect(func(_v: float) -> void: _send_rules())
	_min_spin.value_changed.connect(func(_v: float) -> void: _send_rules())
	_max_spin.value_changed.connect(func(_v: float) -> void: _send_rules())
	_editor.changed.connect(_on_editor_changed)
	_leave_button.pressed.connect(_on_back)
	_invite_button.pressed.connect(func() -> void: Net.invite_friends())
	_ready_button.pressed.connect(_on_ready_pressed)
	_start_button.pressed.connect(func() -> void: Net.start_game())


# --- Connecting ------------------------------------------------------------------------------
## Direct connections need an address and a port; Steam only needs a Steam ID (or just an invite).
func _update_transport() -> void:
	var steam := _transport_option.selected == 0
	Net.transport = Net.TRANSPORT_STEAM if steam else Net.TRANSPORT_ENET
	_address_field.caption = "Host's Steam ID (or accept a friend's invite)" if steam else "Host address (to join a game)"
	_port_field.visible = not steam
	if steam:
		var problem := Net.prepare_steam()
		_connect_status.text = problem
		if problem == "" and _address_edit.text.contains("."):
			_address_edit.text = ""
	elif _connect_status.text.begins_with("Steam") or _connect_status.text.begins_with("GodotSteam"):
		_connect_status.text = ""


func _remember() -> void:
	Net.transport = Net.TRANSPORT_STEAM if _transport_option.selected == 0 else Net.TRANSPORT_ENET
	_saved_name = _name_edit.text
	_saved_address = _address_edit.text
	_saved_port = int(_port_spin.value)


func _on_host_pressed() -> void:
	_remember()
	_connect_status.text = ""
	if Net.host_game(_saved_name, _saved_port) == OK:
		_editor_initialised = false
		if MapKind.configured() == MapKind.TABLE: # the setting picks the battlefield the host starts with
			Net.set_field(MapKind.default_layout())
		_refresh()


func _on_join_pressed() -> void:
	_remember()
	_connect_status.text = "Connecting..."
	if Net.join_game(_saved_name, _saved_address.strip_edges(), _saved_port) == OK:
		_editor_initialised = false
		_refresh()


func _on_join_failed(reason: String) -> void:
	_connect_status.text = reason
	_refresh()


func _on_disconnected(reason: String) -> void:
	_connect_status.text = reason
	_refresh()


func _on_back() -> void:
	if Net.is_online():
		Net.leave()
		_connect_status.text = ""
		_refresh()
	else:
		SceneRouter.go_to(SceneRouter.MAIN_MENU)


# --- Lobby state -------------------------------------------------------------------------------
func _refresh() -> void:
	var online := Net.is_online()
	_connect_panel.visible = not online
	_lobby_panel.visible = online
	if not online:
		_shown_rules = {}
		return
	if Net.seats.is_empty():
		_status.text = Net.status_text if Net.status_text != "" else "Connecting to the host..."
		_ready_button.visible = false
		_start_button.visible = false
		_invite_button.visible = false
		_steam_label.text = ""
		return
	_show_rules()
	_ensure_editor()
	_show_seats()
	_update_buttons()


## Mirrors the agreed rules into the controls (only the host can edit them).
func _show_rules() -> void:
	if _shown_rules == Net.rules or Time.get_ticks_msec() < _rules_hold_until:
		return
	_shown_rules = Net.rules.duplicate()
	var rules: RefCounted = MatchRules.from_dict(Net.rules)
	_building = true
	_shape_option.select(maxi(GameSetup.SHAPES.find(rules.shape), 0))
	_biome_option.select(maxi(Biome.IDS.find(rules.biome), 0))
	_env_picker.set_value(rules.env)
	_budget_spin.value = rules.budget
	_min_spin.value = rules.min_elements
	_max_spin.value = rules.max_elements
	var field_layout: Dictionary = rules.field
	_field_check.set_pressed_no_signal(rules.uses_field())
	_field_check.disabled = not Net.is_host
	_field_edit_button.visible = rules.uses_field() or Net.is_host
	_field_edit_button.text = "Edit table..." if Net.is_host else "View table..."
	_field_edit_button.disabled = not rules.uses_field()
	if rules.uses_field():
		_field_check.text = "Height-map table (%s, %d pieces)" % [str(field_layout.get("preset", "flat")).capitalize(), (field_layout.get("pieces", []) as Array).size()]
	else:
		_field_check.text = "Height-map table"
	_building = false
	_show_mods()
	for control: Control in [_shape_option, _biome_option, _budget_spin, _min_spin, _max_spin]:
		if control is OptionButton:
			(control as OptionButton).disabled = not Net.is_host
		elif control is SpinBox:
			(control as SpinBox).editable = Net.is_host
	_env_picker.visible = true
	for child in _env_picker.find_children("*", "BaseButton", true, false):
		(child as BaseButton).disabled = not Net.is_host
	_editor.set_rules(rules.budget, rules.min_elements, rules.max_elements)


## The first time the seat is known: give it a random legal force and tell the host.
func _ensure_editor() -> void:
	var me := Net.local_team()
	if me < 0 or _editor_initialised:
		return
	_editor_initialised = true
	var rules: RefCounted = MatchRules.from_dict(Net.rules)
	_editor.set_rules(rules.budget, rules.min_elements, rules.max_elements)
	_editor.setup(me, "", [], Net.player_name(me))
	_editor.fill()
	Net.update_my_seat(_editor.faction, _editor.force, false)


func _on_editor_changed() -> void:
	Net.update_my_seat(_editor.faction, _editor.force, false) # any edit un-readies


func _on_ready_pressed() -> void:
	var me := Net.local_team()
	if me < 0 or me >= Net.seats.size():
		return
	var now_ready := not bool(Net.seats[me]["ready"])
	Net.update_my_seat(_editor.faction, _editor.force, now_ready)


func _send_rules() -> void:
	if _building or not Net.is_host:
		return
	_hold_rules()
	Net.set_rules(GameSetup.SHAPES[_shape_option.selected], int(_budget_spin.value), int(_min_spin.value), int(_max_spin.value), Biome.IDS[_biome_option.selected], _env_picker.value(), _selected_mod_entries())


## Switching the table on opens the editor (a table starts flat); switching it off goes back to the hex map.
func _on_field_toggled(on: bool) -> void:
	if _building or not Net.is_host:
		return
	if on:
		_open_field_editor()
	else:
		Net.set_field({})


## The host edits the table; other players open it to look (their changes are not sent).
func _open_field_editor() -> void:
	if _field_editor != null:
		return
	_field_editor = FieldEditor.create()
	add_child(_field_editor)
	_field_editor.open(MatchRules.from_dict(Net.rules).field)
	_field_editor.finished.connect(_on_field_editor_finished)


func _on_field_editor_finished(layout: Dictionary, accepted: bool) -> void:
	_field_editor.queue_free()
	_field_editor = null
	if Net.is_host and accepted:
		_hold_rules()
		Net.set_field(layout)
	_shown_rules = {}
	_refresh()


## The host sees every installed mod as a checkbox; everyone else sees the host's list.
func _show_mods() -> void:
	_mod_checks.clear()
	for child in _mods_box.get_children():
		_mods_box.remove_child(child)
		child.queue_free()
	var chosen: Array = MatchRules.from_dict(Net.rules).mods
	var chosen_ids: Array = []
	for text in chosen:
		chosen_ids.append(str(text).get_slice("|", 0))
	# A mod needed by another chosen mod is ticked and locked; ticking a mod also ticks everything it depends on.
	var required: Array = []
	for id in chosen_ids:
		for dep in Mods.requires(str(id)):
			if not required.has(dep):
				required.append(dep)
	if Net.is_host:
		for mod: Dictionary in Net.selectable_mods():
			var check := CheckBox.new()
			var shareable := Mods.is_shareable(mod["id"])
			var problems := Mods.problems_for(mod["id"])
			var note := ""
			if not shareable:
				note += " (can't be sent to players: they must install it)"
			if required.has(mod["id"]):
				note += " (required by another mod)"
			if not problems.is_empty():
				note += " (unavailable: %s)" % "; ".join(problems)
			check.text = "%s %s%s" % [mod["name"], mod["version"], note]
			check.button_pressed = chosen_ids.has(mod["id"]) or required.has(mod["id"])
			check.disabled = required.has(mod["id"]) or not problems.is_empty()
			_mod_checks[check] = Mods.share_entry(mod["id"])
			check.toggled.connect(func(_on: bool) -> void: _send_rules())
			_mods_box.add_child(check)
		if _mods_box.get_child_count() == 0:
			var none := Label.new()
			none.text = "No mods installed (see MODDING.md)."
			_mods_box.add_child(none)
	else:
		for id in chosen_ids:
			var label := Label.new()
			label.text = "• " + str(id)
			_mods_box.add_child(label)
		if chosen_ids.is_empty():
			var none := Label.new()
			none.text = "None"
			_mods_box.add_child(none)


func _selected_mod_entries() -> Array:
	var picked: Array = []
	for check: CheckBox in _mod_checks:
		if is_instance_valid(check) and check.button_pressed:
			picked.append(_mod_checks[check].get_slice("|", 0))
	var out: Array = []
	for id in Mods.closure(picked): # dependencies come along, in load order
		out.append(Mods.share_entry(str(id)))
	return out


## The units and factions available changed: pick a fresh force from the new lists.
func _on_mods_changed() -> void:
	_editor_initialised = false
	_shown_rules = {}
	_refresh()


func _show_seats() -> void:
	for child in _seat_box.get_children():
		_seat_box.remove_child(child)
		child.queue_free()
	for i in Net.seats.size():
		var row := SEAT_ROW.instantiate() as SeatRow
		_seat_box.add_child(row)
		row.setup(i, Net.seats[i])


## While the leader is editing, the replicated copy must not fight the controls; a moment after the last edit it is shown
## again (e.g. if the change was refused). One timer per edit instead of checking every frame.
func _hold_rules() -> void:
	_rules_hold_until = Time.get_ticks_msec() + RULES_HOLD_MS
	get_tree().create_timer(RULES_HOLD_MS / 1000.0 + 0.05).timeout.connect(_show_held_rules)


func _show_held_rules() -> void:
	if Net.is_online() and not Net.seats.is_empty() and Time.get_ticks_msec() >= _rules_hold_until:
		_show_rules()


func _update_buttons() -> void:
	var steam_lobby := Net.transport == Net.TRANSPORT_STEAM
	_invite_button.visible = steam_lobby and Net.steam_lobby_id != 0
	_steam_label.text = "Your Steam ID: %d" % Net.steam_id if steam_lobby and Net.steam_id != 0 else ""
	var me := Net.local_team()
	var is_ready := me >= 0 and me < Net.seats.size() and bool(Net.seats[me]["ready"])
	var my_problem := _editor.problem()
	_ready_button.visible = true
	_ready_button.text = "Not ready" if is_ready else "Ready"
	_ready_button.disabled = (my_problem != "" and not is_ready) or not Net.mods_ready
	_start_button.visible = Net.is_host
	var start_problem := Net.start_problem()
	_start_button.disabled = start_problem != ""
	if not Net.mods_ready:
		_status.text = Net.mods_status
	elif my_problem != "" and not is_ready:
		_status.text = "Your force %s" % my_problem
	elif Net.is_host:
		_status.text = "Everyone is ready." if start_problem == "" else start_problem
	else:
		_status.text = "Waiting for the host to start." if Net.start_problem() == "" else Net.start_problem()
