extends Node
## Online play over ENet (LAN, or the internet with a forwarded port / VPN).
## The HOST runs the real match (bots, damage, money, rounds, bomb) and is the only
## one whose word counts. CLIENTS move their own soldier locally (snappy controls),
## send where they are and what they shoot, and draw everyone else from snapshots.
## Lives at /root/PeakShot/Net on every peer so the RPC paths match.

signal lobby_changed
signal status(text: String)

const PORT := 7777
const MAX_CLIENTS := 9
const SNAP_RATE := 20.0      # host -> clients snapshots per second
const STATE_RATE := 30.0     # client -> host own state per second

var is_host := false
var is_client := false
var my_name := "Player"
var lobby: Dictionary = {}   # peer_id -> name (host keeps the list, clients get a copy)
var match_node: Node         # the match script (parent)

var _snap_t := 0.0
var _state_t := 0.0
var _last_center := ""


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func() -> void: _reset_peer(); status.emit("Could not connect"))
	multiplayer.server_disconnected.connect(_on_server_gone)


func online() -> bool:
	return is_host or is_client


func host_game(player_name: String) -> String:
	leave()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(PORT, MAX_CLIENTS)
	if err != OK:
		return "Port %d is busy (error %d)" % [PORT, err]
	multiplayer.multiplayer_peer = peer
	is_host = true
	my_name = player_name
	lobby = {1: player_name}
	lobby_changed.emit()
	return "Hosting on port %d  ·  your IP: %s" % [PORT, ", ".join(local_ips())]


func join_game(ip: String, player_name: String) -> String:
	leave()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip.strip_edges(), PORT)
	if err != OK:
		return "Bad address (error %d)" % err
	multiplayer.multiplayer_peer = peer
	is_client = true
	my_name = player_name
	return "Connecting to %s..." % ip


func leave() -> void:
	_reset_peer()
	lobby.clear()
	lobby_changed.emit()


func _reset_peer() -> void:
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	is_host = false
	is_client = false


static func local_ips() -> Array:
	var out := []
	for ip: String in IP.get_local_addresses():
		if ip.begins_with("192.168.") or ip.begins_with("10.") or (ip.begins_with("172.") and ip.count(".") == 3) \
				or ip.begins_with("26.") or ip.begins_with("100."):
			out.append(ip)
	return out if not out.is_empty() else ["127.0.0.1"]


# --- Lobby ------------------------------------------------------------------------

func _on_peer_connected(id: int) -> void:
	if is_host:
		status.emit("A player connected")


func _on_peer_disconnected(id: int) -> void:
	if is_host:
		lobby.erase(id)
		_push_lobby()
		if match_node != null:
			match_node.net_peer_left(id)


func _on_connected() -> void:
	status.emit("Connected! Waiting for the host to start...")
	hello.rpc_id(1, my_name)


func _on_server_gone() -> void:
	_reset_peer()
	lobby.clear()
	lobby_changed.emit()
	status.emit("The host left")
	if match_node != null:
		match_node.net_host_left()


@rpc("any_peer", "reliable")
func hello(player_name: String) -> void:
	if not is_host:
		return
	var id := multiplayer.get_remote_sender_id()
	lobby[id] = player_name.left(16) if player_name.strip_edges() != "" else "Player %d" % lobby.size()
	_push_lobby()
	status.emit("%s joined" % lobby[id])


func _push_lobby() -> void:
	lobby_changed.emit()
	set_lobby.rpc(lobby)


@rpc("authority", "reliable")
func set_lobby(l: Dictionary) -> void:
	lobby = l
	lobby_changed.emit()


# --- Host -> clients: match flow ---------------------------------------------------

## Host: tell every client to build the same match. roster: [{id, name, team, peer, profile}]
func send_start(map_name: String, mode: String, roster: Array) -> void:
	for peer: int in multiplayer.get_peers():
		start_match.rpc_id(peer, map_name, mode, roster)


@rpc("authority", "reliable")
func start_match(map_name: String, mode: String, roster: Array) -> void:
	if match_node != null:
		match_node.net_client_start(map_name, mode, roster, multiplayer.get_unique_id())


func host_tick(delta: float) -> void:
	_snap_t -= delta
	if _snap_t > 0.0 or multiplayer.get_peers().is_empty():
		return
	_snap_t = 1.0 / SNAP_RATE
	snapshot.rpc(match_node.net_snapshot())


@rpc("authority", "unreliable_ordered")
func snapshot(data: Dictionary) -> void:
	if match_node != null:
		match_node.net_apply_snapshot(data)


## Generic one-shot event from the host (shots, deaths, respawns, kills, centre text...).
func event(kind: String, data: Dictionary, except_peer: int = 0, only_peer: int = 0) -> void:
	if not is_host:
		return
	if kind == "center":
		if data.get("text", "") == _last_center:
			return
		_last_center = data.get("text", "")
	if only_peer != 0:
		if multiplayer.get_peers().has(only_peer):
			net_event.rpc_id(only_peer, kind, data)
		return
	for peer: int in multiplayer.get_peers():
		if peer != except_peer:
			net_event.rpc_id(peer, kind, data)


@rpc("authority", "reliable")
func net_event(kind: String, data: Dictionary) -> void:
	if match_node != null:
		match_node.net_on_event(kind, data)


# --- Client -> host ------------------------------------------------------------------

func client_tick(delta: float, p: Actor) -> void:
	_state_t -= delta
	if _state_t > 0.0 or p == null:
		return
	_state_t = 1.0 / STATE_RATE
	var pitch := 0.0
	if p.camera != null:
		pitch = p.camera.rotation.x
	c_state.rpc_id(1, p.global_position, p.rotation.y, pitch, p.velocity, p.is_crouching, p.weapon, p.wants_use())


@rpc("any_peer", "unreliable_ordered")
func c_state(pos: Vector3, yaw: float, pitch: float, vel: Vector3, crouch: bool, w: int, use: bool) -> void:
	if is_host and match_node != null:
		match_node.net_client_state(multiplayer.get_remote_sender_id(), pos, yaw, pitch, vel, crouch, w, use)


@rpc("any_peer", "reliable")
func c_fire(origin: Vector3, dirs: Array, w: int) -> void:
	if is_host and match_node != null:
		match_node.net_client_fire(multiplayer.get_remote_sender_id(), origin, dirs, w)


@rpc("any_peer", "reliable")
func c_throw(kind: int, origin: Vector3, vel: Vector3) -> void:
	if is_host and match_node != null:
		match_node.net_client_throw(multiplayer.get_remote_sender_id(), kind, origin, vel)


@rpc("any_peer", "reliable")
func c_radio(cmd: int, look_at: Vector3) -> void:
	if is_host and match_node != null:
		match_node.net_client_radio(multiplayer.get_remote_sender_id(), cmd, look_at)


@rpc("any_peer", "reliable")
func c_buy(item: String) -> void:
	if is_host and match_node != null:
		match_node.net_client_buy(multiplayer.get_remote_sender_id(), item)
