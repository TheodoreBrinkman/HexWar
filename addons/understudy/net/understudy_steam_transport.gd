class_name UnderstudySteamTransport
extends UnderstudyTransport
## Steam backend: Steam Networking Sockets over Steam Datagram Relay. Needs GodotSteam
## (https://godotsteam.com); this file only touches it through Engine.get_singleton, so a project without it still
## parses and runs (listen() then fails with ERR_UNAVAILABLE).
##
## Two modes:
## - client_mode = true (a player's game): the Steam client's logged-in account. Initialise Steam in your game first
##   (GodotSteam: Steam.steamInitEx(...) with your app id); this transport reuses it.
## - client_mode = false (tests, bots, dedicated machines): an anonymous Steam game server with its own identity,
##   one per process (GodotSteam Server). `port` passed to listen() must be unique on the machine.
## Relay only: ICE, Steam's direct-connection path, is off globally and on every socket (a player's own "share my
## IP" setting only counts when the value is left at -1), so no peer ever learns another's IP address.
## Addresses are SteamIDs; links are our handles for Steam connection handles.

const MAX_MSGS := 256

var relay_cluster := ""  # force every route through one relay site (e.g. "fra"), for long real paths in tests
var client_mode := false  # use the Steam client's logged-in account (GodotSteam "Steam") instead of a game server
var direct_links := 0  # links that came up without a relay: must stay 0
var SS
var _addr := 0
var _up := false
var _listen := 0
var _poll := 0
var _conn := {}  # link -> Steam connection handle
var _link := {}  # Steam connection handle -> link
var _who := {}  # link -> the remote SteamID Steam reports for the connection (identity checks)


func listen(port: int) -> Error:
	if client_mode:
		return _listen_client()
	SS = Engine.get_singleton("SteamServer")
	if SS == null:
		push_error("UnderstudySteamTransport: GodotSteam Server is not installed (needed when client_mode is false)")
		return ERR_UNAVAILABLE
	# The game port only has to be unique per machine; nothing listens on IP.
	var r: Dictionary = SS.serverInitEx("0.0.0.0", port, port + 1000, SS.SERVER_MODE_AUTHENTICATION, "1.0.0.0")
	if r.get("status", -1) != 0:
		push_error("UnderstudySteamTransport: serverInitEx failed: %s" % r)
		return FAILED
	_relay_only()
	SS.setDedicatedServer(true)
	SS.setAdvertiseServerActive(false)  # never listed in the server browser (which would show an IP)
	SS.server_connected.connect(_on_logon)
	SS.server_connect_failure.connect(func(result = null, retrying = null):
		push_error("UnderstudySteamTransport: logon failed %s retrying=%s" % [result, retrying]))
	SS.network_connection_status_changed.connect(_on_status)
	SS.logOnAnonymous()
	SS.initRelayNetworkAccess()  # without it the first connection to each new peer is slower (longer takeovers)
	return OK


func _relay_only() -> void:
	SS.setGlobalConfigValueInt32(SS.NETWORKING_CONFIG_P2P_TRANSPORT_ICE_ENABLE,
			SS.NETWORKING_CONFIG_P2P_TRANSPORT_ICE_DISABLE)
	if relay_cluster != "":
		SS.setGlobalConfigValueString(SS.NETWORKING_CONFIG_SDR_CLIENT_FORCE_RELAY_CLUSTER, relay_cluster)


## Client mode: the game has already initialised Steam and the account is logged in, so the network is ready once
## relay access is.
func _listen_client() -> Error:
	SS = Engine.get_singleton("Steam")
	if SS == null:
		push_error("UnderstudySteamTransport: GodotSteam is not installed")
		return ERR_UNAVAILABLE
	if not SS.isSteamRunning() or SS.getSteamID() == 0:
		push_error("UnderstudySteamTransport: initialise Steam first (Steam.steamInitEx with your app id)")
		return FAILED
	_relay_only()
	SS.network_connection_status_changed.connect(_on_status)
	SS.initRelayNetworkAccess()
	_on_logon.call_deferred()
	return OK


func local_address() -> int:
	return _addr


func is_ready() -> bool:
	return _up


func _opts() -> Dictionary:
	return {SS.NETWORKING_CONFIG_P2P_TRANSPORT_ICE_ENABLE: SS.NETWORKING_CONFIG_P2P_TRANSPORT_ICE_DISABLE}


func _on_logon() -> void:
	_addr = SS.getSteamID()
	_listen = SS.createListenSocketP2P(0, _opts())
	_poll = SS.createPollGroup()
	_up = true
	ready.emit()


func connect_to(addr: int) -> int:
	if not _up:
		return -1
	var h: int = SS.connectP2P(addr, 0, _opts())
	if h == 0:
		return -1
	return _track(h)


func _track(h: int) -> int:
	var id := _next
	_next += 1
	_conn[id] = h
	_link[h] = id
	SS.setConnectionPollGroup(h, _poll)
	return id


func _on_status(h: int, info: Dictionary, _old) -> void:
	var st: int = info.get("connection_state", 0)
	if st == SS.CONNECTION_STATE_CONNECTING and info.get("listen_socket", 0) != 0 and not _link.has(h):
		SS.acceptConnection(h)
		_track(h)
	elif st == SS.CONNECTION_STATE_CONNECTED and _link.has(h):
		var link: int = _link[h]
		_who[link] = _steam_id(info.get("identity", info.get("remote_steam_id", 0)))
		var desc: String = info.get("debug_description", "")
		var remote: String = str(info.get("remote_address", ""))
		if not desc.contains("SDR") or not (remote == "" or remote == "::"):
			direct_links += 1
			push_error("UnderstudySteamTransport: link %d is not relayed (%s, %s)" % [link, desc, remote])
		_live[link] = true
		connected.emit(link)
	elif st == SS.CONNECTION_STATE_CLOSED_BY_PEER or st == SS.CONNECTION_STATE_PROBLEM_DETECTED_LOCALLY:
		SS.closeConnection(h, 0, "", false)
		if _link.has(h):
			var link: int = _link[h]
			_link.erase(h)
			_conn.erase(link)
			_who.erase(link)
			var was_live := _live.has(link)
			_live.erase(link)
			if was_live:
				disconnected.emit(link)


func _service() -> void:
	if SS == null:
		return
	SS.run_callbacks()
	if not _up:
		return
	while true:
		var msgs: Array = SS.receiveMessagesOnPollGroup(_poll, MAX_MSGS)
		for m in msgs:
			var h: int = m.get("connection", 0)
			if _link.has(h):
				_received(_link[h], m.get("payload", PackedByteArray()),
						(int(m.get("flags", 0)) & SS.NETWORKING_SEND_RELIABLE) != 0)
		if msgs.size() < MAX_MSGS:
			break


func _raw(link: int, data: PackedByteArray, reliable: bool) -> void:
	var h: int = _conn.get(link, 0)
	if h == 0:
		return
	bytes_sent += data.size()
	SS.sendMessageToConnection(h, data,
			SS.NETWORKING_SEND_RELIABLE_NO_NAGLE if reliable else SS.NETWORKING_SEND_URELIABLE_NO_NAGLE)


func remote_id(link: int) -> int:
	return _who.get(link, 0)


## A SteamID from a connection's identity, whether GodotSteam gives it as a number or as text ("steamid:765...").
static func _steam_id(v) -> int:
	if v is int:
		return v
	var digits := ""
	for c in str(v):
		if c >= "0" and c <= "9":
			digits += c
	return int(digits) if digits.length() >= 6 else 0


## Round trip and quality Steam measures on a link, for logs.
func link_status(link: int) -> Dictionary:
	var h: int = _conn.get(link, 0)
	if h == 0:
		return {}
	var r: Dictionary = SS.getConnectionRealTimeStatus(h, 0, true)
	return r.get("connection_status", {})


## Close every connection, the poll group and the listen socket. Known issue (GodotSteam Server 4.11): calling
## serverShutdown/steamShutdown here now and then crashed inside steamclient.so, so this only closes sockets; a
## test process ends right after.
func close() -> void:
	if SS == null:
		return
	for h in _link.keys():
		SS.closeConnection(h, 0, "", false)
	_link.clear()
	_conn.clear()
	_live.clear()
	if _poll != 0:
		SS.destroyPollGroup(_poll)
		_poll = 0
	if _listen != 0:
		SS.closeListenSocket(_listen)
		_listen = 0
	SS.run_callbacks()  # hands the closes to Steam
	SS = null
