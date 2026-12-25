extends Node
## Настоящий сервер: связывает WebSocket-подключения с RoomManager.
## Запуск: godot --headless --path . res://server/server.tscn -- --port=8080

const DEFAULT_PORT := 8080
const MAX_PEERS := 200
const HEARTBEAT := 45.0             ## сек; держит туннель открытым и находит пропавших
const HELLO_TIMEOUT := 8.0          ## сек; не прошёл проверку версии за это время = отключаем
const MAX_PACKET := 1024            ## сообщения клиентов маленькие, большие отбрасываем
const PACKETS_PER_FRAME := 20
const OUT_BUFFER := 1 << 20
const SLOW_PEER_BUFFER := 128 * 1024 ## больше в очереди = клиент не успевает

var _tcp := TCPServer.new()
var _peers: Dictionary[int, WebSocketPeer] = {}
var _newcomers: Dictionary[int, float] = {} ## ещё не принятые -> сколько секунд ждём
var _next_id := 1
var _manager := RoomManager.new()


func _ready() -> void:
	Engine.max_fps = 120
	var port := DEFAULT_PORT
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--port="):
			port = arg.get_slice("=", 1).to_int()
	var err := _tcp.listen(port)
	if err != OK:
		printerr("Порт %d не открылся: %s" % [port, error_string(err)])
		get_tree().quit(1)
		return
	_manager.outgoing.connect(_send)
	print("Сервер слушает порт ", port)


func _process(delta: float) -> void:
	while _tcp.is_connection_available():
		_accept(_tcp.take_connection())
	for id: int in _peers.keys():
		_poll(id)
	_drop_strangers(delta)
	_manager.advance(delta)


func _drop_strangers(delta: float) -> void:
	for id: int in _newcomers.keys():
		_newcomers[id] += delta
		if _manager.is_accepted(id) or not _peers.has(id):
			_newcomers.erase(id)
		elif _newcomers[id] > HELLO_TIMEOUT:
			_newcomers.erase(id)
			_peers[id].close()


func _accept(tcp: StreamPeerTCP) -> void:
	if _peers.size() >= MAX_PEERS:
		return
	tcp.set_no_delay(true)
	var ws := WebSocketPeer.new()
	ws.heartbeat_interval = HEARTBEAT
	ws.outbound_buffer_size = OUT_BUFFER
	if ws.accept_stream(tcp) == OK:
		_peers[_next_id] = ws
		_newcomers[_next_id] = 0.0
		_next_id += 1


func _poll(id: int) -> void:
	var ws := _peers[id]
	ws.poll()
	match ws.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			for i in mini(ws.get_available_packet_count(), PACKETS_PER_FRAME):
				var packet := ws.get_packet()
				if packet.size() <= MAX_PACKET:
					var msg: Variant = bytes_to_var(packet)
					if msg is Dictionary:
						_manager.handle(id, msg)
		WebSocketPeer.STATE_CLOSED:
			_peers.erase(id)
			_manager.disconnect_peer(id)


func _send(id: int, msg: Dictionary) -> void:
	var ws: WebSocketPeer = _peers.get(id)
	if ws == null or ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	# Позиции устаревают сразу, медленному клиенту их можно не досылать.
	if msg.t == "state" and ws.get_current_outbound_buffered_amount() > SLOW_PEER_BUFFER:
		return
	ws.send(var_to_bytes(msg))
