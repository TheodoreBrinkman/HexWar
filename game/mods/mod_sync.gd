class_name ModSync
extends Node
## Sends mods from the host to players who don't have them, so only the host needs them installed.
##
## The host runs a tiny TCP file server (TCP port PORT, next to the game's UDP port). A player missing a mod asks it for
## that mod by id and SHA-256; the server only hands out mods that are in the game's mod list (set `allowed`), and only the
## .zip file the host itself loaded them from. The player checks the hash, then Mods.install_downloaded() validates the zip
## (data files only, nothing outside mods/<id>/) and mounts it. A mod a host can't send (a loose folder or a .pck) has to be
## installed by the other players by hand.
##
## Protocol (one request per connection):  client: "GET <id> <sha256>\n"   server: "OK <size>\n" + bytes, or "NO <why>\n".

signal progress(id: String, received: int, total: int)
signal finished(id: String, error: String) ## error "" = the mod was installed

const PORT := 24679
const CHUNK := 65536
const MAX_CONNECTIONS := 8
const REQUEST_TIMEOUT_MS := 10000
const IDLE_TIMEOUT_MS := 20000
const MAX_REQUEST := 200

## Share entries ("id|version|hash") of the game's mods; only these are served.
var allowed: Array = []

var _server: TCPServer = null
var _clients: Array = [] ## {peer, buf, born, data (PackedByteArray), sent}
var _jobs: Dictionary = {} ## mod id -> {peer, hash, state, buf, total, data, last, ip}


func _ready() -> void:
	_update_processing() # sockets are polled only while serving or downloading


## Polling is needed only while the file server runs or a download is in progress.
func _update_processing() -> void:
	set_process(_server != null or not _jobs.is_empty() or not _clients.is_empty())


func is_serving() -> bool:
	return _server != null


func start_server() -> void:
	if _server != null:
		return
	var server := TCPServer.new()
	var err := server.listen(PORT)
	if err != OK:
		push_warning("ModSync: could not listen on TCP port %d (%s); other players can't download mods from this machine" % [PORT, error_string(err)])
		return
	_server = server
	_update_processing()


func stop_server() -> void:
	if _server != null:
		_server.stop()
		_server = null
	for client: Dictionary in _clients:
		(client["peer"] as StreamPeerTCP).disconnect_from_host()
	_clients.clear()
	_update_processing()


## Abandons the downloads in progress.
func cancel_all() -> void:
	for id: String in _jobs:
		(_jobs[id]["peer"] as StreamPeerTCP).disconnect_from_host()
	_jobs.clear()
	_update_processing()


func is_fetching(id: String) -> bool:
	return _jobs.has(id)


## Starts downloading the mod `entry` ({id, version, hash}) from the host at `ip`. Completes through `finished`.
func fetch(ip: String, entry: Dictionary) -> void:
	var id := str(entry["id"])
	if _jobs.has(id):
		return
	if str(entry["hash"]) == "":
		finished.emit(id, "the host can't send this mod (install it yourself)")
		return
	if ip == "":
		finished.emit(id, "mods can't be downloaded over this connection (install it yourself)")
		return
	var peer := StreamPeerTCP.new()
	var err := peer.connect_to_host(ip, PORT)
	if err != OK:
		finished.emit(id, "could not reach the host (%s)" % error_string(err))
		return
	_jobs[id] = {"peer": peer, "hash": str(entry["hash"]), "state": "connecting", "buf": PackedByteArray(), "total": 0, "data": PackedByteArray(), "last": Time.get_ticks_msec()}
	_update_processing()


func _process(_delta: float) -> void:
	_serve()
	_download()
	_update_processing()


# --- Server -----------------------------------------------------------------------------------
func _serve() -> void:
	if _server == null:
		return
	while _server.is_connection_available():
		var peer := _server.take_connection()
		if _clients.size() >= MAX_CONNECTIONS:
			peer.disconnect_from_host()
			continue
		_clients.append({"peer": peer, "buf": PackedByteArray(), "born": Time.get_ticks_msec(), "data": PackedByteArray(), "sent": 0, "replied": false})
	for i in range(_clients.size() - 1, -1, -1):
		var client: Dictionary = _clients[i]
		var peer: StreamPeerTCP = client["peer"]
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_clients.remove_at(i)
			continue
		if not bool(client["replied"]):
			if Time.get_ticks_msec() - int(client["born"]) > REQUEST_TIMEOUT_MS:
				peer.disconnect_from_host()
				_clients.remove_at(i)
				continue
			_read_request(client)
		if bool(client["replied"]):
			var data: PackedByteArray = client["data"]
			var sent: int = client["sent"]
			if sent >= data.size():
				peer.disconnect_from_host()
				_clients.remove_at(i)
				continue
			var result := peer.put_partial_data(data.slice(sent, mini(sent + CHUNK, data.size())))
			if int(result[0]) != OK:
				_clients.remove_at(i)
			else:
				client["sent"] = sent + int(result[1])


func _read_request(client: Dictionary) -> void:
	var peer: StreamPeerTCP = client["peer"]
	var buf: PackedByteArray = client["buf"]
	var available := peer.get_available_bytes()
	if available > 0:
		var got := peer.get_partial_data(mini(available, MAX_REQUEST))
		if int(got[0]) == OK:
			buf.append_array(got[1])
			client["buf"] = buf # (packed arrays inside a dictionary are copied when read, so store it back)
	var newline := buf.find(10)
	if newline < 0:
		if buf.size() >= MAX_REQUEST:
			client["data"] = "NO bad request\n".to_utf8_buffer()
			client["replied"] = true
		return
	var parts := buf.slice(0, newline).get_string_from_ascii().strip_edges().split(" ")
	client["replied"] = true
	if parts.size() != 3 or parts[0] != "GET":
		client["data"] = "NO bad request\n".to_utf8_buffer()
		return
	var id := parts[1]
	var hash := parts[2]
	var offered := false
	for entry_text in allowed:
		var entry := Mods.parse_entry(str(entry_text))
		if not entry.is_empty() and entry["id"] == id and entry["hash"] == hash:
			offered = true
	var path := Mods.package_path(id, hash) if offered else ""
	if path == "":
		client["data"] = "NO not available\n".to_utf8_buffer()
		return
	var file := FileAccess.get_file_as_bytes(path)
	if file.is_empty() or file.size() > Mods.MAX_MOD_BYTES:
		client["data"] = "NO not available\n".to_utf8_buffer()
		return
	var reply := ("OK %d\n" % file.size()).to_ascii_buffer()
	reply.append_array(file)
	client["data"] = reply


# --- Client -----------------------------------------------------------------------------------
func _download() -> void:
	for id: String in _jobs.keys():
		var job: Dictionary = _jobs[id]
		var peer: StreamPeerTCP = job["peer"]
		peer.poll()
		var status := peer.get_status()
		var idle := Time.get_ticks_msec() - int(job["last"])
		if status == StreamPeerTCP.STATUS_ERROR or (status == StreamPeerTCP.STATUS_NONE and job["state"] != "body") or idle > IDLE_TIMEOUT_MS:
			_end(id, "the connection to the host failed" if idle <= IDLE_TIMEOUT_MS else "the host stopped answering")
			continue
		if status == StreamPeerTCP.STATUS_CONNECTING:
			continue
		if job["state"] == "connecting":
			if status != StreamPeerTCP.STATUS_CONNECTED:
				continue
			peer.put_data(("GET %s %s\n" % [id, job["hash"]]).to_ascii_buffer())
			job["state"] = "header"
			job["last"] = Time.get_ticks_msec()
		var available := peer.get_available_bytes()
		if available > 0:
			job["last"] = Time.get_ticks_msec()
			if job["state"] == "header":
				# Read the header one byte at a time so none of the body is swallowed.
				var head: PackedByteArray = job["buf"]
				while peer.get_available_bytes() > 0 and head.size() < 40:
					var one := peer.get_partial_data(1)
					if int(one[0]) != OK or (one[1] as PackedByteArray).is_empty():
						break
					if (one[1] as PackedByteArray)[0] == 10:
						var header := head.get_string_from_ascii().split(" ")
						if header.size() != 2 or header[0] != "OK" or int(header[1]) <= 0 or int(header[1]) > Mods.MAX_MOD_BYTES:
							_end(id, "the host does not have this mod to send")
							break
						job["total"] = int(header[1])
						job["state"] = "body"
						break
					head.append_array(one[1])
				job["buf"] = head
				if not _jobs.has(id):
					continue
				if job["state"] == "header" and head.size() >= 40:
					_end(id, "the host sent something unexpected")
					continue
			if job["state"] == "body":
				var body: PackedByteArray = job["data"]
				var want := int(job["total"]) - body.size()
				var part := peer.get_partial_data(mini(peer.get_available_bytes(), want))
				if int(part[0]) == OK:
					body.append_array(part[1])
					job["data"] = body
				progress.emit(id, body.size(), int(job["total"]))
		if job["state"] == "body" and (job["data"] as PackedByteArray).size() >= int(job["total"]):
			_end(id, _install(id, job))
		elif job["state"] == "body" and status != StreamPeerTCP.STATUS_CONNECTED:
			_end(id, "the download was cut off")


## Checks the hash, saves the file in the cache and installs it. Returns "" or what is wrong.
func _install(id: String, job: Dictionary) -> String:
	var data: PackedByteArray = job["data"]
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(data)
	if hashing.finish().hex_encode() != str(job["hash"]):
		return "the download is corrupted (hash mismatch)"
	DirAccess.make_dir_recursive_absolute(Mods.CACHE_DIR)
	var path := "%s/%s-%s.zip" % [Mods.CACHE_DIR, id, str(job["hash"]).left(16)]
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return "could not save the mod"
	file.store_buffer(data)
	file.close()
	var problem := Mods.install_downloaded(path, id, str(job["hash"]))
	if problem != "":
		DirAccess.remove_absolute(path)
		return "the mod was refused: " + problem
	return ""


func _end(id: String, error: String) -> void:
	if _jobs.has(id):
		(_jobs[id]["peer"] as StreamPeerTCP).disconnect_from_host()
		_jobs.erase(id)
	finished.emit(id, error)
