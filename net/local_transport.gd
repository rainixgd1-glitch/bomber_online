class_name LocalTransport
extends Transport
## Одиночная игра: сервер работает прямо в клиенте.
## Сообщения всё равно проходят через байты, чтобы поведение не отличалось от онлайна.

const MY_ID := 1

var manager := RoomManager.new()


func _ready() -> void:
	manager.outgoing.connect(_on_outgoing)
	opened.emit.call_deferred()


func _process(delta: float) -> void:
	manager.advance(delta)


func send(msg: Dictionary) -> void:
	manager.handle(MY_ID, bytes_to_var(var_to_bytes(msg)))


func close() -> void:
	set_process(false)
	queue_free()


func _on_outgoing(_id: int, msg: Dictionary) -> void:
	received.emit(bytes_to_var(var_to_bytes(msg)))
