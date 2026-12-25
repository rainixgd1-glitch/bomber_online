class_name MenuScreen
extends Control
## Главное меню.

signal create_pressed
signal join_pressed
signal solo_pressed


func _ready() -> void:
	var name_field := UI.text_field(Prefs.player_name, "Ваше имя", Proto.NAME_LENGTH)
	name_field.text_changed.connect(func(text: String) -> void:
		Prefs.player_name = text
		Prefs.save_all())
	var server_field := UI.text_field(Prefs.server_url, "Адрес сервера (пусто = авто)")
	server_field.text_changed.connect(func(text: String) -> void:
		Prefs.server_url = text.strip_edges()
		Prefs.save_all())
	UI.fill_centered(self, UI.column([
		UI.label("bomber_online", 64),
		name_field,
		UI.button("Создать игру", create_pressed.emit),
		UI.button("Присоединиться", join_pressed.emit),
		UI.button("Одиночная игра", solo_pressed.emit),
		server_field,
	]))
