@abstract
class_name Transport
extends Node
## Связь клиента с сервером. Клиенту всё равно, где этот сервер находится.

@warning_ignore_start("unused_signal")
signal opened
signal received(msg: Dictionary)
signal closed ## связь потеряна или не установилась
@warning_ignore_restore("unused_signal")


@abstract func send(msg: Dictionary) -> void


## Закрыть связь по желанию игрока, сигнал closed не придёт.
@abstract func close() -> void
