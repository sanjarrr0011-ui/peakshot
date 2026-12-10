extends Node
## Online play: ENet on desktop (LAN, or the internet with a forwarded port / VPN),
## WebRTC with 4-digit room codes in the browser build.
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

# --- Browser online (WebRTC) -------------------------------------------------------------
# Browsers cannot open game servers, so in the web build players connect to each other
# directly with WebRTC (like a video call). To find each other they use the free public
# PeerJS signalling server: it only relays the connection setup, never game traffic.
const SIGNAL_URL := "wss://0.peerjs.com:443/peerjs?key=peerjs&id=%s&token=%s&version=1.5.4"
const ICE := {"iceServers": [{"urls": ["stun:stun.l.google.com:19302", "stun:stun1.l.google.com:19302"]}]}
var room_code := ""
var _ws: WebSocketPeer
var _ws_open := false
var _ws_beat := 0.0
var _rtc: WebRTCMultiplayerPeer
var _conns := {}            # host: peerjs id -> {conn, id}; client: "host" -> conn
var _my_int_id := 0
var _host_sig_id := ""
var _pending: Array = []    # signalling messages waiting for the socket to open


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func() -> void: _reset_peer(); status.emit("Could not connect"))
	multiplayer.server_disconnected.connect(_on_server_gone)


func online() -> bool:
	return is_host or is_client


static func web() -> bool:
	return OS.has_feature("web")


## Browser: host a room. Friends join with the 4-digit room code.
func host_web(player_name: String) -> String:
	leave()
	room_code = str(1000 + randi() % 9000)
	_rtc = WebRTCMultiplayerPeer.new()
	_rtc.create_server()
	multiplayer.multiplayer_peer = _rtc
	is_host = true
	my_name = player_name
	lobby = {1: player_name}
	lobby_changed.emit()
	_open_signal("peakshot-" + room_code)
	return "Room code: %s   ·   tell it to your friend (they press JOIN)" % room_code


## Browser: join a friend's room by its code.
func join_web(code: String, player_name: String) -> String:
	leave()
	code = code.strip_edges()
	if code.length() != 4 or not code.is_valid_int():
		return "The room code is 4 digits."
	room_code = code
	_host_sig_id = "peakshot-" + code
	_my_int_id = 2 + randi() % 2000000000
	_rtc = WebRTCMultiplayerPeer.new()
	_rtc.create_client(_my_int_id)
	multiplayer.multiplayer_peer = _rtc
	is_client = true
	my_name = player_name
	_open_signal("peakshot-c%d" % _my_int_id)
	var conn := _new_conn(_host_sig_id)
	_rtc.add_peer(conn, 1)
	_conns["host"] = conn
	conn.create_offer()
	return "Connecting to room %s..." % code


func _open_signal(my_sig_id: String) -> void:
	_ws = WebSocketPeer.new()
	_ws_open = false
	_pending.clear()
	var token := "%x" % randi()
	_ws.connect_to_url(SIGNAL_URL % [my_sig_id, token])


func _new_conn(dst: String) -> WebRTCPeerConnection:
	var conn := WebRTCPeerConnection.new()
	conn.initialize(ICE)
	# The public PeerJS server only relays messages shaped like its own client's
	# (it drops the connection otherwise), so we speak that exact format.
	var cid := "dc_%x" % randi()
	conn.session_description_created.connect(func(type: String, sdp: String) -> void:
		conn.set_local_description(type, sdp)
		var payload := {"sdp": {"type": type, "sdp": sdp}, "type": "data", "connectionId": cid}
		if type == "offer":
			payload["label"] = cid
			payload["reliable"] = false
			payload["serialization"] = "binary"
			payload["metadata"] = {"id": _my_int_id}
		_signal_send("OFFER" if type == "offer" else "ANSWER", dst, payload))
	conn.ice_candidate_created.connect(func(media: String, index: int, cand: String) -> void:
		_signal_send("CANDIDATE", dst, {"candidate": {"candidate": cand, "sdpMid": media, "sdpMLineIndex": index},
			"type": "data", "connectionId": cid}))
	return conn


func _signal_send(type: String, dst: String, payload: Dictionary) -> void:
	var msg := JSON.stringify({"type": type, "dst": dst, "payload": payload})
	if _ws_open:
		_ws.send_text(msg)
	else:
		_pending.append(msg)


func _process(delta: float) -> void:
	if _ws == null:
		return
	_ws.poll()
	var st := _ws.get_ready_state()
	if st == WebSocketPeer.STATE_OPEN:
		_ws_beat -= delta
		if _ws_beat <= 0.0:
			_ws_beat = 5.0
			_ws.send_text(JSON.stringify({"type": "HEARTBEAT"}))
		while _ws.get_available_packet_count() > 0:
			_on_signal(_ws.get_packet().get_string_from_utf8())
	elif st == WebSocketPeer.STATE_CLOSED and online():
		print("[net] signalling socket closed: code=%d reason=%s" % [_ws.get_close_code(), _ws.get_close_reason()])
		status.emit("Lost the connection to the matchmaking server (%d)" % _ws.get_close_code())
		_ws = null


func _on_signal(text: String) -> void:
	var msg = JSON.parse_string(text)
	if typeof(msg) != TYPE_DICTIONARY:
		return
	var type := str(msg.get("type", ""))
	match type:
		"OPEN":
			_ws_open = true
			for m: String in _pending:
				_ws.send_text(m)
			_pending.clear()
			if is_host:
				status.emit("Room %s is open. Waiting for friends..." % room_code)
		"ID-TAKEN":
			if is_host:
				status.emit("Room code taken, press HOST again")
		"OFFER":
			if not is_host:
				return
			var src := str(msg.get("src", ""))
			var p: Dictionary = msg.get("payload", {})
			var meta: Dictionary = p.get("metadata", {}) if p.get("metadata") is Dictionary else {}
			var pid := int(meta.get("id", 0))
			if pid < 2:
				return
			var conn := _new_conn(src)
			_conns[src] = {"conn": conn, "id": pid}
			_rtc.add_peer(conn, pid)
			var sd: Dictionary = p.get("sdp", {}) if p.get("sdp") is Dictionary else {}
			conn.set_remote_description("offer", str(sd.get("sdp", "")))
		"ANSWER":
			if is_client and _conns.has("host"):
				var p2: Dictionary = msg.get("payload", {})
				var sd2: Dictionary = p2.get("sdp", {}) if p2.get("sdp") is Dictionary else {}
				(_conns["host"] as WebRTCPeerConnection).set_remote_description("answer", str(sd2.get("sdp", "")))
		"CANDIDATE":
			var p3: Dictionary = msg.get("payload", {})
			var conn2: WebRTCPeerConnection = null
			if is_client:
				conn2 = _conns.get("host")
			elif _conns.has(str(msg.get("src", ""))):
				conn2 = _conns[str(msg.get("src", ""))]["conn"]
			var cd: Dictionary = p3.get("candidate", {}) if p3.get("candidate") is Dictionary else {}
			if conn2 != null and cd.has("candidate"):
				conn2.add_ice_candidate(str(cd.get("sdpMid", "0")), int(cd.get("sdpMLineIndex", 0)), str(cd["candidate"]))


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
	if _ws != null:
		_ws.close()
		_ws = null
	_conns.clear()
	_rtc = null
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
	# A match is already running: drop the newcomer straight into it.
	if match_node != null and match_node.has_method("net_join_midgame"):
		match_node.net_join_midgame(id)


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
