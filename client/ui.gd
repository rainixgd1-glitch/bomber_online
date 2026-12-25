class_name UI
## Заготовки элементов интерфейса, чтобы экраны выглядели одинаково.

const GAP := 14


static func label(text: String, font_size := 28) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 8)
	return l


static func button(text: String, action: Callable, width := 320.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(width, 68)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 28)
	b.pressed.connect(action)
	return b


static func text_field(text: String, placeholder: String, max_length := 0) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.placeholder_text = placeholder
	e.max_length = max_length
	e.custom_minimum_size = Vector2(420, 60)
	e.alignment = HORIZONTAL_ALIGNMENT_CENTER
	e.add_theme_font_size_override("font_size", 26)
	return e


static func row(children: Array) -> HBoxContainer:
	return _box(HBoxContainer.new(), children)


static func column(children: Array) -> VBoxContainer:
	return _box(VBoxContainer.new(), children)


static func scroll(content: Control, min_size: Vector2) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.custom_minimum_size = min_size
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(content)
	return s


## Растянуть экран на всё окно и поставить содержимое по центру.
static func fill_centered(screen: Control, content: Control) -> void:
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	screen.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.add_child(content)


static func clear(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


static func rule_name(rule: String) -> String:
	return "до последнего" if rule == Proto.RULE_LAST else "до смерти всех"


static func mob_name(kind: int) -> String:
	return ["Обычный", "Быстрый", "Охотник", "Призрак", "Подрывник", "Слизень", "Пожиратель"][kind]


static func item_name(kind: int) -> String:
	return ["+1 бомба", "+1 к взрыву", "+скорость", "+1 блок", "щит"][kind]


static func effect_name(kind: int) -> String:
	return ["Бомбы ставятся сами", "Замедление", "Бомбы заблокированы"][kind]


static func _box(box: BoxContainer, children: Array) -> BoxContainer:
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", GAP)
	for child: Control in children:
		box.add_child(child)
	return box
