extends Node
## Network multiplayer, registered as the Net autoload.
##
## Model: Understudy (res://addons/understudy) runs the session. It replicates one small "match" object
## (HexWarMatch): the lobby (seats, rules, ready flags) and, once the battle starts, the ordered log of every
## player decision. One player's machine hosts; the next player in line shadows it with a warm copy, and a third keeps
## a standby copy, so if the host quits or crashes the shadow becomes host within a fraction of a second and the
## lobby / battle carries on. Every machine runs the same seeded battle and feeds it the same ordered log, so all
## machines stay identical (see game/net/hexwar_match.gd).
##
## Transports: direct connection (Understudy's ENet: LAN, loopback, or forwarded UDP ports) and Steam (Steam
## Datagram Relay through GodotSteam: no port forwarding, with Steam lobbies and friend invites).
##
## Teams are seat indexes: seat 0 = team 0 and so on, in the order players joined. Seat 0 is the lobby leader.

signal lobby_changed ## seats, rules or Steam lobby state changed
signal join_failed(reason: String)
signal connected_to_host
signal disconnected(reason: String)
signal game_started ## the leader started the battle: load it
signal seat_left(team: int, player_name: String) ## a player left during a battle (arrives in order with the inputs)
signal host_migrated(gap_ms: float, planned: bool) ## the host changed; play carries on
signal mods_changed ## the mods in use for this game changed (unit lists etc. must be rebuilt)

const DEFAULT_PORT := 24680 # UDP, direct connection
const MAX_NAME_LENGTH := 20
const TRANSPORT_ENET := "enet"
const TRANSPORT_STEAM := "steam"
const STEAM_APP_ID := 480 # Spacewar, for testing. Replace with HexWar's own App ID once it has one.
const BUILD_TAG := "hexwar-net-7" # change when the lobby / command rules change: other builds are turned away
const CONFIRM_TICKS := 20 # a decision is handed to the battle this many ticks (1/60 s) after it was logged
const RESEND_TICKS := 12 # a decision is sent for this many ticks, so one lost packet can't drop it
const JOIN_TIMEOUT_MS := 20000

enum Phase { OFFLINE, LOBBY, BATTLE }

var phase := Phase.OFFLINE
var is_host := false ## true for the lobby leader (seat 0): edits the rules and starts the battle
var transport := TRANSPORT_ENET
var local_name := "Player"
var seats: Array = [] ## {peer: int, name: String, faction: String, force: Array, ready: bool, left: bool}
var rules: Dictionary = {}
var game_seed := 0
var steam_id := 0 ## this player's SteamID once Steam is up
var steam_lobby_id := 0 ## the Steam lobby friends can be invited to (0 = none)
var status_text := "" ## what the lobby screen shows while connecting

var _session: UnderstudySession = null
var _match: HexWarMatch = null
var _seen_version := -1
var _synced := false
var _consumed := 0 ## log entries already handed to the battle
var _inbox: Array = [] ## ordered inputs waiting for the battle: {team, kind, args}
var _outbox: Array = [] ## our commands: {seq, kind, args, first}
var _next_seq := 1
var _join_deadline := 0
var _steam: Object = null
var _steam_started := false
var _awaiting_steam_lobby := false

## Mods: the host's list (in the rules) is what every machine plays with. A player who lacks one downloads it from the
## host (ModSync); Ready is blocked until all are present. See game/mods/mods.gd.
var mods_ready := true
var mods_status := "" ## what the lobby shows while mods download or when one can't be had
var mod_sync: ModSync = null
var _mods_key := ""
var _host_address := "" ## where mods are fetched from (direct connections only)
var _mod_errors: Dictionary = {} ## mod id -> why it could not be fetched


func _ready() -> void:
	rules = HexWarMatch.default_rules()
	mod_sync = ModSync.new()
	mod_sync.name = "ModSync"
	add_child(mod_sync)
	mod_sync.progress.connect(_on_mod_progress)
	mod_sync.finished.connect(_on_mod_fetched)
	_update_processing() # idle until there is a session or Steam to look after
	_check_steam_launch.call_deferred()


## _process only has work while a session runs (the replicated match, the decision log) or Steam's callbacks are due.
func _update_processing() -> void:
	set_process(_session != null or _steam_started)


## When HexWar is started from a Steam invite ("Join Game"), Steam passes +connect_lobby <id>. Starting Steam here
## also lets an invite accepted while the game is already running reach us. Failure is fine (no Steam client).
func _check_steam_launch() -> void:
	if not steam_available() or _start_steam() != "":
		return
	var args := OS.get_cmdline_args()
	var at := args.find("+connect_lobby")
	if at >= 0 and at + 1 < args.size() and int(args[at + 1]) > 0:
		_on_steam_join_requested(int(args[at + 1]), 0)


func _process(_delta: float) -> void:
	if _steam != null and _steam_started:
		_steam.run_callbacks()
	if _session == null:
		return
	var game := _session.display_game() as HexWarMatch
	if game == null:
		if _join_deadline > 0 and Time.get_ticks_msec() > _join_deadline:
			_fail_join("Could not reach the host.")
		return
	_join_deadline = 0
	if not _synced:
		_synced = true
		status_text = ""
		_queue("hello", [local_name])
		connected_to_host.emit()
	if game != _match or game.version != _seen_version:
		_refresh(game)
	if phase == Phase.BATTLE:
		_consume_log(game)


# --- State -----------------------------------------------------------------------------
func is_online() -> bool:
	return phase != Phase.OFFLINE


## Seat (= team) index of this machine, or -1.
func local_team() -> int:
	if _session == null:
		return -1
	for i in seats.size():
		if int(seats[i]["peer"]) == _session.my_id:
			return i
	return -1


## True when this machine plays `team` (always true offline, where one screen plays everyone).
func controls(team: int) -> bool:
	return not is_online() or team == local_team()


func player_name(team: int) -> String:
	return str(seats[team]["name"]) if team >= 0 and team < seats.size() else ""


func steam_available() -> bool:
	return Engine.has_singleton("Steam")


## Rebuilds the lobby view from the replicated match and starts the battle when the leader has.
func _refresh(game: HexWarMatch) -> void:
	_match = game
	_seen_version = game.version
	seats = []
	for seat: Dictionary in game.seats:
		seats.append({
			"peer": int(seat["id"]), "name": str(seat["name"]), "faction": str(seat["faction"]),
			"force": HexWarMatch.split_force(str(seat["force"])), "ready": bool(seat["ready"]), "left": bool(seat["left"]),
		})
	rules = game.rules.duplicate()
	_sync_mods()
	var me := local_team()
	is_host = me == 0
	if game.started and phase == Phase.LOBBY:
		if me < 0:
			_fail_join("The battle has already started.")
			return
		_begin_battle(game)
	lobby_changed.emit()


func _begin_battle(game: HexWarMatch) -> void:
	game_seed = game.seed_value
	var forces: Array = []
	var factions: Array = []
	var names: Array = []
	for seat: Dictionary in seats:
		forces.append(seat["force"])
		factions.append(seat["faction"])
		names.append(seat["name"])
	var setup := SceneRouter.new_setup() # a network game starts from a fresh setup
	setup.shape = str(rules["shape"])
	setup.biome = str(rules.get("biome", Biome.DEFAULT))
	setup.environment = str(rules.get("env", "||"))
	setup.field_layout = (rules.get("field", {}) as Dictionary).duplicate(true)
	setup.map_kind = MapKind.of_layout(setup.field_layout) # a network game's rules carry the kind as the table layout
	setup.forces = forces
	setup.player_factions = factions
	setup.player_names = names
	_inbox.clear()
	_consumed = 0
	phase = Phase.BATTLE
	game_started.emit()


## Hands the battle every logged decision that is old enough to be sure of (see CONFIRM_TICKS).
func _consume_log(game: HexWarMatch) -> void:
	var now := _session.display_tick()
	_consumed = mini(_consumed, game.log.size())
	while _consumed < game.log.size():
		var entry: Dictionary = game.log[_consumed]
		if now < int(entry["tick"]) + CONFIRM_TICKS:
			break
		_consumed += 1
		if str(entry["kind"]) == "left":
			var args: Array = entry["args"]
			seat_left.emit(int(entry["team"]), str(args[0]) if not args.is_empty() else "")
			# Also in the ordered stream, for battles that must react at a defined point (the height-map battle).
			_inbox.append({"team": int(entry["team"]), "kind": "left", "args": args})
		else:
			_inbox.append({"team": int(entry["team"]), "kind": str(entry["kind"]), "args": entry["args"]})


# --- Connecting ----------------------------------------------------------------------------
func host_game(player_name_text: String, port: int = DEFAULT_PORT) -> Error:
	leave()
	local_name = _clean_name(player_name_text)
	var session := _make_session()
	if session == null:
		return ERR_CANT_CREATE
	var err := session.host(0 if transport == TRANSPORT_STEAM else port)
	if err != OK:
		join_failed.emit("Could not host (%s)." % error_string(err))
		_dispose(session)
		return err
	_session = session
	_update_processing()
	phase = Phase.LOBBY
	is_host = true
	status_text = "Starting the game..."
	_host_address = ""
	if transport == TRANSPORT_ENET:
		mod_sync.start_server()
	_queue("hello", [local_name])
	if transport == TRANSPORT_STEAM:
		_steam.createLobby(1, GameSetup.MAX_PLAYERS) # 1 = friends only; friends join through an invite
	lobby_changed.emit()
	return OK


## `address`: the host's IP address (direct) or SteamID (Steam).
func join_game(player_name_text: String, address: String, port: int = DEFAULT_PORT) -> Error:
	leave()
	local_name = _clean_name(player_name_text)
	var target := 0
	var listen_port := port
	_host_address = "" if transport == TRANSPORT_STEAM else address.strip_edges()
	if transport == TRANSPORT_STEAM:
		target = int(address.strip_edges())
		if target <= 0:
			join_failed.emit("Enter the host's Steam ID.")
			return ERR_INVALID_PARAMETER
	else:
		target = UnderstudyENetTransport.address_of(address.strip_edges(), port)
		if target == 0:
			join_failed.emit("Enter the host's IPv4 address (for example 192.168.1.20).")
			return ERR_INVALID_PARAMETER
		if address.begins_with("127."):
			listen_port = port + 1 + randi() % 500 # same machine as the host: needs its own port
	return _join_target(target, listen_port)


func _join_target(target: int, listen_port: int) -> Error:
	var session := _make_session()
	if session == null:
		return ERR_CANT_CREATE
	var err := session.join(target, listen_port)
	if err != OK:
		join_failed.emit("Could not connect (%s)." % error_string(err))
		_dispose(session)
		return err
	_session = session
	_update_processing()
	phase = Phase.LOBBY
	is_host = false
	seats = []
	status_text = "Connecting to the host..."
	_join_deadline = Time.get_ticks_msec() + JOIN_TIMEOUT_MS
	lobby_changed.emit()
	return OK


## Leaves the lobby / battle. A host hands over to its shadow first, so the others carry on.
func leave() -> void:
	if steam_lobby_id != 0 and _steam != null:
		_steam.leaveLobby(steam_lobby_id)
	steam_lobby_id = 0
	_awaiting_steam_lobby = false
	mod_sync.stop_server()
	mod_sync.cancel_all()
	mod_sync.allowed = []
	_mods_key = ""
	_mod_errors.clear()
	mods_ready = true
	mods_status = ""
	var before := Mods.signature()
	Mods.use_local()
	if Mods.signature() != before:
		mods_changed.emit()
	if _session != null:
		_dispose(_session)
	_session = null
	_update_processing()
	_match = null
	_seen_version = -1
	_synced = false
	_join_deadline = 0
	phase = Phase.OFFLINE
	is_host = false
	seats = []
	status_text = ""
	_inbox.clear()
	_outbox.clear()
	_next_seq = 1
	_consumed = 0
	SceneRouter.setup.field_layout = {}
	SceneRouter.setup.map_kind = ""
	rules = HexWarMatch.default_rules()


func _fail_join(reason: String) -> void:
	leave()
	join_failed.emit(reason)


## Lets a leaving session finish its goodbye (a host's handover takes ~0.3 s) before it is freed.
func _dispose(session: UnderstudySession) -> void:
	if session.net == null:
		session.queue_free()
		return
	session.left.connect(session.queue_free, CONNECT_ONE_SHOT)
	session.quit_gracefully()
	get_tree().create_timer(2.0).timeout.connect(func() -> void:
		if is_instance_valid(session):
			session.leave()
			session.queue_free())


func _clean_name(text: String) -> String:
	var cleaned := text.strip_edges().left(MAX_NAME_LENGTH)
	return cleaned if cleaned != "" else "Player"


func _make_session() -> UnderstudySession:
	var net_transport: UnderstudyTransport = null
	if transport == TRANSPORT_STEAM:
		var problem := _start_steam()
		if problem != "":
			join_failed.emit(problem)
			return null
		var steam_transport := UnderstudySteamTransport.new()
		steam_transport.client_mode = true
		net_transport = steam_transport
		if local_name == "Player":
			local_name = _clean_name(str(_steam.getPersonaName()))
	else:
		var enet := UnderstudyENetTransport.new()
		enet.advertised_ip = _lan_address() # other players dial this after a host change
		net_transport = enet
	var session := UnderstudySession.new()
	session.name = "UnderstudySession"
	session.game_factory = func() -> UnderstudyGame: return HexWarMatch.new()
	session.input_source = _input_for_tick
	session.transport = net_transport
	session.max_players = GameSetup.MAX_PLAYERS
	session.build_tag = BUILD_TAG
	session.rejected.connect(_on_rejected)
	session.authority_changed.connect(func(_host_id: int, gap_ms: float, planned: bool) -> void: host_migrated.emit(gap_ms, planned))
	add_child(session)
	return session


func _on_rejected(reason: int) -> void:
	match reason:
		UnderstudyWire.REJECT_BUILD:
			_fail_join("The host runs a different version of the game.")
		UnderstudyWire.REJECT_FULL:
			_fail_join("The game is full.")
		_:
			_fail_join("The host turned the connection away.")


## This machine's IPv4 address on a local network, or loopback when there is none.
func _lan_address() -> String:
	var fallback := ""
	for address: String in IP.get_local_addresses():
		if address.count(".") != 3 or address.begins_with("127.") or address.begins_with("169.254."):
			continue
		if address.begins_with("192.168.") or address.begins_with("10."):
			return address
		if address.begins_with("172."):
			var second := int(address.split(".")[1])
			if second >= 16 and second <= 31:
				return address
		if fallback == "":
			fallback = address
	return fallback if fallback != "" else "127.0.0.1"


# --- Mods ----------------------------------------------------------------------------------
## Brings this machine's mods in line with the host's list in the rules: downloads what is missing and, once everything
## is here, makes exactly that set active. Called whenever the replicated rules change.
func _sync_mods() -> void:
	var wanted: Array = rules.get("mods", [])
	mod_sync.allowed = wanted
	var key := ",".join(wanted)
	if key == _mods_key:
		return
	_mods_key = key
	_mod_errors.clear()
	_apply_mods()


func _apply_mods() -> void:
	var wanted: Array = rules.get("mods", [])
	var active: Array = []
	var missing: Array[Dictionary] = []
	for text in wanted:
		var entry := Mods.parse_entry(str(text))
		if entry.is_empty():
			continue
		if Mods.has_exact(entry):
			active.append(entry["id"])
		else:
			missing.append(entry)
	var before := Mods.signature()
	if missing.is_empty():
		# The host's list must already contain every dependency (the lobby adds them), and they must be satisfiable.
		var resolved := Mods.resolve(active)
		var problems: PackedStringArray = resolved["problems"]
		if problems.is_empty() and (resolved["order"] as Array).size() != active.size():
			problems.append("the host's mod list is missing dependencies (%s)" % ", ".join(Mods.closure(active).filter(func(id: String) -> bool: return not active.has(id))))
		if problems.is_empty():
			Mods.set_active(active)
			mods_ready = true
			mods_status = ""
		else:
			mods_ready = false
			mods_status = "Mod problem: " + "; ".join(problems) + "."
	else:
		mods_ready = false
		var lines: PackedStringArray = []
		for entry in missing:
			var id: String = entry["id"]
			if _mod_errors.has(id):
				lines.append("Can't get mod '%s': %s." % [id, _mod_errors[id]])
			elif is_host and local_team() == 0:
				lines.append("Mod '%s' is not installed." % id)
			else:
				lines.append("Downloading mod '%s'..." % id)
				mod_sync.fetch(_host_address, entry)
		mods_status = " ".join(lines)
	if Mods.signature() != before:
		mods_changed.emit()


func _on_mod_progress(id: String, received: int, total: int) -> void:
	mods_status = "Downloading mod '%s': %d%%" % [id, int(100.0 * received / maxi(total, 1))]
	lobby_changed.emit()


func _on_mod_fetched(id: String, error: String) -> void:
	if error != "":
		_mod_errors[id] = error
	_apply_mods()
	lobby_changed.emit()


## The share entry of each installed mod the player may pick for a game they host.
func selectable_mods() -> Array[Dictionary]:
	return Mods.installed()


# --- Commands: everything this player decides goes through here -------------------------------
## Queues a command. Understudy carries one small input per tick, so commands go out one after another, each
## repeated for a few ticks (the match ignores repeats by number).
func _queue(kind: String, args: Array) -> void:
	if _session == null:
		return
	if kind == "seat" or kind == "rules" or kind == "field":
		# Only the newest matters; drop older ones that haven't gone out yet.
		_outbox = _outbox.filter(func(c: Dictionary) -> bool: return c["kind"] != kind or int(c["first"]) >= 0)
	_outbox.append({"seq": _next_seq, "kind": kind, "args": args, "first": -1})
	_next_seq += 1


## Understudy asks for this player's input for each tick.
func _input_for_tick(tick: int) -> PackedByteArray:
	while not _outbox.is_empty():
		var command: Dictionary = _outbox[0]
		if int(command["first"]) < 0:
			command["first"] = tick
		elif tick - int(command["first"]) >= RESEND_TICKS:
			_outbox.pop_front()
			continue
		return HexWarMatch.encode(int(command["seq"]), str(command["kind"]), command["args"])
	return PackedByteArray()


## Host (the lobby leader) only: change the agreed rules. Everyone has to ready up again.
## `mod_entries`: share entries (Mods.share_entry) of the mods this game uses.
func set_rules(shape: String, budget: int, min_elements: int, max_elements: int, biome: String = Biome.DEFAULT, environment: String = "||", mod_entries: Array = []) -> void:
	if is_host and phase == Phase.LOBBY:
		_queue("rules", [shape, budget, min_elements, max_elements, biome, environment, mod_entries])


## Host only: sets the height-map table every player will fight on (FieldMap.layout()); {} goes back to the hex map.
func set_field(layout: Dictionary) -> void:
	if is_host and phase == Phase.LOBBY:
		_queue("field", [layout])


## Updates this machine's own seat (faction, force, ready).
func update_my_seat(faction: String, force: Array, ready: bool) -> void:
	if phase == Phase.LOBBY:
		_queue("seat", [faction, ",".join(force), ready and mods_ready])


## Empty when `force` is a legal force for `faction` under the agreed rules.
func force_problem(faction: String, force: Array) -> String:
	return HexWarMatch.force_problem(rules, faction, force)


## Why the battle cannot start yet ("" when it can).
func start_problem() -> String:
	if seats.size() < GameSetup.MIN_PLAYERS:
		return "Waiting for at least one more player."
	for seat: Dictionary in seats:
		if not bool(seat["ready"]):
			return "%s is not ready." % seat["name"]
	if is_host: # the leader checks every force against the real data (the match only checks its shape)
		for seat: Dictionary in seats:
			var problem := HexWarMatch.force_problem(rules, str(seat["faction"]), seat["force"])
			if problem != "":
				return "%s's force %s" % [seat["name"], problem]
	return ""


## Leader only: starts the battle on every machine.
func start_game() -> void:
	if is_host and phase == Phase.LOBBY and start_problem() == "":
		_queue("start", [randi()])


## Submits a decision of this player's seat (the caller has checked that this machine plays it).
func submit_input(team: int, kind: String, args: Array) -> void:
	if phase == Phase.BATTLE and team == local_team():
		_queue("input", [kind, args])


func has_input() -> bool:
	return not _inbox.is_empty()


func peek_input() -> Dictionary:
	return _inbox[0] if not _inbox.is_empty() else {}


func pop_input() -> Dictionary:
	return _inbox.pop_front() if not _inbox.is_empty() else {}


# --- Steam -------------------------------------------------------------------------------------
## Starts GodotSteam (once) and listens for lobby events. Returns "" or what went wrong.
func _start_steam() -> String:
	if _steam == null:
		if not Engine.has_singleton("Steam"):
			return "GodotSteam is not available in this build."
		_steam = Engine.get_singleton("Steam")
	if not _steam_started:
		var result = _steam.steamInitEx(STEAM_APP_ID)
		var status := int(result.get("status", 1)) if result is Dictionary else 1
		if status != 0 and int(_steam.getSteamID()) == 0:
			var why := str(result.get("verbal", "")) if result is Dictionary else ""
			return "Steam did not start%s. Is the Steam client running and logged in?" % ((": " + why) if why != "" else "")
		_steam_started = true
		_update_processing()
		if _steam.has_signal("lobby_created"):
			_steam.lobby_created.connect(_on_steam_lobby_created)
		if _steam.has_signal("lobby_joined"):
			_steam.lobby_joined.connect(_on_steam_lobby_joined)
		if _steam.has_signal("join_requested"):
			_steam.join_requested.connect(_on_steam_join_requested)
	steam_id = int(_steam.getSteamID())
	return ""


## Starts Steam early (for the lobby screen's Steam option); returns "" when Steam is ready.
func prepare_steam() -> String:
	return _start_steam()


func _on_steam_lobby_created(result: int, lobby_id: int) -> void:
	if result != 1: # k_EResultOK
		status_text = "Could not create a Steam lobby (code %d); friends can still join with your Steam ID." % result
		lobby_changed.emit()
		return
	steam_lobby_id = lobby_id
	_steam.setLobbyData(lobby_id, "game", "HexWar")
	_steam.setLobbyData(lobby_id, "host_id", str(steam_id))
	lobby_changed.emit()


## Opens Steam's overlay to invite friends into the lobby.
func invite_friends() -> void:
	if _steam != null and steam_lobby_id != 0:
		_steam.activateGameOverlayInviteDialog(steam_lobby_id)


## A friend's invite (or "Join Game") was accepted in Steam: go to the lobby screen and join.
func _on_steam_join_requested(lobby_id: int, _friend_id: int) -> void:
	transport = TRANSPORT_STEAM
	leave()
	local_name = _clean_name(str(_steam.getPersonaName())) if _steam != null else local_name
	_awaiting_steam_lobby = true
	phase = Phase.LOBBY
	status_text = "Joining the Steam lobby..."
	_steam.joinLobby(lobby_id)
	if not SceneRouter.is_current(SceneRouter.LOBBY):
		SceneRouter.go_to(SceneRouter.LOBBY)
	lobby_changed.emit()


func _on_steam_lobby_joined(lobby_id: int, _permissions: int, _locked: bool, response: int) -> void:
	if not _awaiting_steam_lobby:
		return # the lobby we created ourselves
	_awaiting_steam_lobby = false
	if response != 1: # CHAT_ROOM_ENTER_RESPONSE_SUCCESS
		_fail_join("Could not enter the Steam lobby (code %d)." % response)
		return
	var host_id := int(str(_steam.getLobbyData(lobby_id, "host_id")))
	if host_id <= 0:
		_fail_join("The Steam lobby has no game in it.")
		return
	steam_lobby_id = lobby_id
	if _join_target(host_id, 0) != OK:
		return
