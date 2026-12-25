class_name WsTransport
extends Transport
## Онлайн-игра: связь с сервером по WebSocket. Работает и в браузере.

const CONNECT_TIMEOUT := 15.0
const IN_BUFFER := 1 << 20 ## карта 201 x 201 приходит одним сообщением

var _url: String
var _ws := WebSocketPeer.new()
var _is_open := false
var _waiting := 0.0


func _init(url: String) -> void:
	_url = url


func _ready() -> void:
	_ws.inbound_buffer_size = IN_BUFFER
	if _ws.connect_to_url(_url) != OK:
		_fail.call_deferred()


func _process(delta: float) -> void:
	_ws.poll()
	match _ws.get_ready_state():
		WebSocketPeer.STATE_CONNECTING:
			_waiting += delta
			if _waiting > CONNECT_TIMEOUT:
				_fail()
		WebSocketPeer.STATE_OPEN:
			if not _is_open:
				_is_open = true
				opened.emit()
			while is_processing() and _ws.get_available_packet_count() > 0:
				var msg: Variant = bytes_to_var(_ws.get_packet())
				if msg is Dictionary:
					received.emit(msg)
		WebSocketPeer.STATE_CLOSED:
			_fail()


func send(msg: Dictionary) -> void:
	if _is_open:
		_ws.send(var_to_bytes(msg))


func close() -> void:
	set_process(false)
	_ws.close()
	_ws.poll()
	queue_free()


func _fail() -> void:
	set_process(false)
	closed.emit()
