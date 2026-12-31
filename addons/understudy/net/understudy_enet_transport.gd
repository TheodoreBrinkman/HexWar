class_name UnderstudyENetTransport
extends UnderstudyTransport
## ENet backend: LAN, direct IP and local tests. Godot's ENetConnection cannot dial out once it has any peer, so
## incoming links share the listening host and each outgoing link gets its own single-peer host.
##
## An address is the IPv4 address and port in one number: (a << 40) | (b << 32) | (c << 24) | (d << 16) | port.
## Use address_of("192.168.1.20", 7000) to build one. Over the internet most home routers block incoming
## connections: use the Steam backend (Steam's relays) or a relay of your own there.

const CH_UNRELIABLE := 0
const CH_RELIABLE := 1

## Where to listen ("*" for every interface) and the IPv4 address other peers should dial to reach this one.
var bind_address := "*"
var advertised_ip := "127.0.0.1"

var _enet := ENetConnection.new()
var _out := {}  # link -> ENetConnection for links we dialled
var _links := {}  # link -> ENetPacketPeer
var _ids := {}  # ENetPacketPeer -> link
var _port := 0
var _warned := false


## The address number for an IPv4 address and a port.
static func address_of(ip: String, port: int) -> int:
	var p := ip.split(".")
	if p.size() != 4:
		return 0
	return (int(p[0]) << 40) | (int(p[1]) << 32) | (int(p[2]) << 24) | (int(p[3]) << 16) | (port & 0xFFFF)


## The IPv4 address and port in an address number: [ip, port].
static func split_address(addr: int) -> Array:
	var ip := "%d.%d.%d.%d" % [(addr >> 40) & 255, (addr >> 32) & 255, (addr >> 24) & 255, (addr >> 16) & 255]
	return [ip, addr & 0xFFFF]


func listen(port: int) -> Error:
	_port = port
	var err := _enet.create_host_bound(bind_address, port, 64, 2)
	if err == OK:
		ready.emit.call_deferred()
	return err


func local_address() -> int:
	return address_of(advertised_ip, _port)


func connect_to(addr: int) -> int:
	var to := split_address(addr)
	var c := ENetConnection.new()
	if c.create_host(1, 2) != OK:
		return -1
	var p := c.connect_to_host(to[0], to[1], 2)
	if p == null:
		c.destroy()
		return -1
	var id := _next
	_next += 1
	_links[id] = p
	_ids[p] = id
	_out[id] = c
	return id


func _service() -> void:
	_service_host(_enet)
	for link in _out.keys():
		if _out.has(link):
			_service_host(_out[link])


func _service_host(host: ENetConnection) -> void:
	while true:
		var ev: Array = host.service(0)
		var kind: int = ev[0]
		if kind == ENetConnection.EVENT_NONE or kind == ENetConnection.EVENT_ERROR:
			break
		var p: ENetPacketPeer = ev[1]
		match kind:
			ENetConnection.EVENT_CONNECT:
				var id: int = _ids.get(p, -1)
				if id < 0:
					id = _next
					_next += 1
					_links[id] = p
					_ids[p] = id
				_live[id] = true
				if not _warned and advertised_ip == "127.0.0.1" and not p.get_remote_address().begins_with("127."):
					_warned = true
					push_warning("UnderstudyENetTransport: a peer connected from %s while this machine tells others to dial 127.0.0.1; set advertised_ip to this machine's LAN address or other players can't reach it after a host change" % p.get_remote_address())
				p.set_timeout(32, 3000, 6000)
				# ENet's packet throttle drops unreliable packets to a peer whose round trip just spiked, for seconds:
				# a player back from a 1.5 s freeze got snapshots in bursts (gaps up to 0.95 s). Off.
				p.throttle_configure(5000, 2, 0)
				connected.emit(id)
			ENetConnection.EVENT_DISCONNECT:
				var id: int = _ids.get(p, -1)
				if id >= 0:
					_ids.erase(p)
					_links.erase(id)
					_live.erase(id)
					var dialled: bool = _out.has(id)
					if dialled:
						_out[id].destroy()
						_out.erase(id)
					disconnected.emit(id)
					if dialled:
						return
			ENetConnection.EVENT_RECEIVE:
				var data := p.get_packet()
				var id: int = _ids.get(p, -1)
				if id >= 0:
					_received(id, data, ev[3] == CH_RELIABLE)


func _backend_flush() -> void:
	_enet.flush()
	for c in _out.values():
		c.flush()


func close() -> void:
	for p in _ids.keys():
		(p as ENetPacketPeer).peer_disconnect_now()
	_enet.flush()
	_enet.destroy()
	for c in _out.values():
		c.flush()
		c.destroy()


func _raw(link: int, data: PackedByteArray, reliable: bool) -> void:
	var p: ENetPacketPeer = _links.get(link)
	if p == null:
		return
	bytes_sent += data.size()
	if reliable:
		p.send(CH_RELIABLE, data, ENetPacketPeer.FLAG_RELIABLE)
	else:
		p.send(CH_UNRELIABLE, data, ENetPacketPeer.FLAG_UNSEQUENCED | ENetPacketPeer.FLAG_UNRELIABLE_FRAGMENT)
