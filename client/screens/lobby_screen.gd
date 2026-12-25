class_name LobbyScreen
extends Control
## Комната ожидания: код, участники и настройки. Менять настройки может владелец.

signal send(msg: Dictionary)
signal exit_pressed

var solo := false ## в одиночной игре код, доступ и лимит игроков не нужны
var _room: Dictionary
var _content := UI.column([])


func _ready() -> void:
	UI.fill_centered(self, _content)


func update(room: Dictionary) -> void:
	_room = room
	UI.clear(_content)
	_content.add_child(UI.row([_members_panel(), _settings_panel()]))
	var buttons := UI.row([UI.button("Выйти", exit_pressed.emit, 200)])
	if _is_owner():
		buttons.add_child(UI.button("Начать игру", send.emit.bind({"t": "start"})))
	else:
		buttons.add_child(UI.label("Ждём, когда владелец начнёт игру", 24))
	_content.add_child(buttons)


func _is_owner() -> bool:
	return _room.owner == _room.you


func _members_panel() -> Control:
	var list := UI.column([])
	list.alignment = BoxContainer.ALIGNMENT_BEGIN
	for m: Dictionary in _room.members:
		var text: String = m.name
		if m.id == _room.owner:
			text += "  [владелец]"
		if m.kills > 0:
			text += "  убито: %d" % m.kills
		var line := UI.label(text, 26)
		line.add_theme_color_override("font_color", WorldView.player_color(m.id))
		list.add_child(line)
	var panel := UI.column([])
	if solo:
		panel.add_child(UI.label("Одиночная игра", 40))
	else:
		panel.add_child(UI.label("Код: %s" % _room.code, 52))
		panel.add_child(UI.button("Скопировать код", DisplayServer.clipboard_set.bind(_room.code), 280))
		panel.add_child(UI.label("Игроков: %d из %d" % [_room.members.size(), _room.settings.max_players]))
	if _room.winner != "":
		panel.add_child(UI.label("Победитель: %s" % _room.winner, 26))
	panel.add_child(UI.scroll(list, Vector2(520, 280)))
	return panel


func _settings_panel() -> Control:
	var s: Dictionary = _room.settings
	var panel := UI.column([
		UI.label("Настройки"),
		_number_row("Ширина", "w", 2, 10),
		_number_row("Высота", "h", 2, 10),
	])
	if not solo:
		panel.add_child(_number_row("Максимум", "max_players", 1, 5))
		panel.add_child(_choice("Доступ: " + ("публичный" if s.public else "по коду"), "public", not s.public))
		var other_rule := Proto.RULE_ALL if s.rule == Proto.RULE_LAST else Proto.RULE_LAST
		panel.add_child(_choice("Раунд: " + UI.rule_name(s.rule), "rule", other_rule))
	return panel


func _number_row(title: String, key: String, small_step: int, big_step: int) -> Control:
	var value: int = _room.settings[key]
	var title_label := UI.label(title, 26)
	title_label.custom_minimum_size.x = 150
	var value_label := UI.label(str(value), 34)
	value_label.custom_minimum_size.x = 80
	if not _is_owner():
		return UI.row([title_label, value_label])
	var step := func(by: int) -> Button:
		return UI.button("%+d" % by, _change.bind(key, value + by), 76)
	return UI.row([title_label, step.call(-big_step), step.call(-small_step),
		value_label, step.call(small_step), step.call(big_step)])


## Настройка из двух вариантов: у владельца кнопка, у остальных просто текст.
func _choice(text: String, key: String, other_value: Variant) -> Control:
	if _is_owner():
		return UI.button(text, _change.bind(key, other_value), 440)
	return UI.label(text, 26)


func _change(key: String, value: Variant) -> void:
	send.emit({"t": "settings", "settings": {key: value}})
