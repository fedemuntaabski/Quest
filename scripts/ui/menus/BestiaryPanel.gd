extends Control
class_name BestiaryPanel

## BestiaryPanel: the pause menu's encyclopedia, tabs Enemigos and Objetos (found items, silhouettes
## for the rest; reliquia-49). Enemies: grid of every EnemyType
## (silhouette until seen) + a detail column that unlocks by tier: seen = sprite,
## name, behavior; killed = stats + description; mastered (3 kills) = damage to
## buildings/Relic, role, floors it appears on, lore. Data from BestiaryService;
## stats are the base x multipliers of the deepest floor it was seen on.
## Same open()/close()/`closed` contract as OptionsMenu; Esc closes only this panel.

signal closed

const PANEL_SIZE := Vector2(940, 560)
const GRID_COLUMNS := 4
const PREVIEW_SIZE := Vector2(160, 160)
const ANIM_FPS := 6.0

var is_open: bool = false

var _counter: Label
var _grid: GridContainer
var _items: Dictionary = {}
var _selected: EnemyType
var _sprite: TextureRect
var _name_label: Label
var _info: Label
var _frames: Array[Texture2D] = []
var _bestiary: BestiaryService
var _tabs: Array[Button] = []
var _scroll: ScrollContainer
var _item_grid: GridContainer
var _item_cells: Dictionary = {}
var _selected_item: ItemData
var _tab: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_bestiary = ManagerLocator.get_bestiary()
	_build()


func open() -> void:
	is_open = true
	visible = true
	_refresh()


func close() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	closed.emit()


func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if visible and _frames.size() > 1:
		_sprite.texture = _frames[int(Time.get_ticks_msec() / (1000.0 / ANIM_FPS)) % _frames.size()]


# ---------------- build ----------------

func _build() -> void:
	var veil := ColorRect.new()
	veil.color = Color(0, 0, 0, 0.6)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(veil)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = PANEL_SIZE
	UiStyles.style_menu_frame(panel, 18)  # menu-33
	center.add_child(panel)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	panel.add_child(content)

	var header := HBoxContainer.new()
	content.add_child(header)
	var title := Label.new()
	title.text = "BESTIARIO"
	title.add_theme_font_size_override("font_size", Accessibility.font(34))
	title.add_theme_color_override("font_color", QuestPalette.GOLD)
	header.add_child(title)
	for label: String in ["Enemigos", "Objetos"]:
		var tab := Button.new()
		tab.text = label
		tab.toggle_mode = true
		tab.custom_minimum_size = Vector2(130, 40)
		tab.pressed.connect(show_tab.bind(_tabs.size()))
		header.add_child(tab)
		_tabs.append(tab)
	header.add_theme_constant_override("separation", 10)
	_counter = Label.new()
	_counter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_counter.add_theme_font_size_override("font_size", Accessibility.font(22))
	_counter.add_theme_color_override("font_color", QuestPalette.PARCHMENT)
	header.add_child(_counter)
	var back := Button.new()
	back.text = "Volver"
	back.custom_minimum_size = Vector2(120, 40)
	back.pressed.connect(close)
	header.add_child(back)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 18)
	content.add_child(body)

	var grids := VBoxContainer.new()
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(GRID_COLUMNS * (BestiaryListItem.SIZE.x + 8.0) + 12.0, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = GRID_COLUMNS
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	scroll.add_child(grids)
	grids.add_child(_grid)
	_item_grid = GridContainer.new()
	_item_grid.columns = GRID_COLUMNS
	_item_grid.add_theme_constant_override("h_separation", 8)
	_item_grid.add_theme_constant_override("v_separation", 8)
	grids.add_child(_item_grid)
	for item in _sorted_items():
		_item_grid.add_child(_make_item_cell(item))
	_scroll = scroll
	if _bestiary:
		for type in _bestiary.get_all_ordered():
			var item := BestiaryListItem.new()
			_grid.add_child(item)
			item.setup(type, BestiaryEntry.Tier.UNKNOWN)
			item.chosen.connect(_select)
			_items[type.id] = item

	var detail := VBoxContainer.new()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.add_theme_constant_override("separation", 8)
	body.add_child(detail)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UiStyles.build_panel_style(QuestPalette.DUNGEON_STONE, QuestPalette.UI_PANEL_BORDER, 2, 8, 6))
	frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	detail.add_child(frame)
	_sprite = TextureRect.new()
	_sprite.custom_minimum_size = PREVIEW_SIZE
	_sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	frame.add_child(_sprite)
	_name_label = Label.new()
	_name_label.add_theme_font_size_override("font_size", Accessibility.font(28))
	_name_label.add_theme_color_override("font_color", QuestPalette.GOLD)
	detail.add_child(_name_label)
	_info = Label.new()
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_info.add_theme_color_override("font_color", QuestPalette.PARCHMENT_LIGHT)
	detail.add_child(_info)


# ---------------- refresh ----------------

func _refresh() -> void:
	if _bestiary == null:
		return
	_grid.visible = _tab == 0
	_item_grid.visible = _tab == 1
	for i in _tabs.size():
		_tabs[i].set_pressed_no_signal(i == _tab)
	if _tab == 1:
		_refresh_items()
		return
	var types := _bestiary.get_all_ordered()
	_counter.text = "%d / %d descubiertos" % [_bestiary.unlocked_count(), types.size()]
	for type in types:
		(_items[type.id] as BestiaryListItem).set_tier(_bestiary.get_tier(type.id))
	if _selected == null and not types.is_empty():
		_selected = types[0]
	_select(_selected)


# ---------------- Objetos (reliquia-49) ----------------

## 0 = Enemigos, 1 = Objetos.
func show_tab(index: int) -> void:
	_tab = index
	_scroll.scroll_vertical = 0
	_refresh()


## By type (weapons first), then rarity.
static func _sorted_items() -> Array[ItemData]:
	var order := EquipmentSection.SLOT_ORDER
	var out: Array[ItemData] = []
	out.assign(ItemCatalog.get_default().items)
	out.sort_custom(func(a: ItemData, b: ItemData) -> bool:
		if a.slot != b.slot:
			return order.find(a.slot) < order.find(b.slot)
		return a.rarity < b.rarity or (a.rarity == b.rarity and a.display_name < b.display_name))
	return out


func _make_item_cell(item: ItemData) -> Button:
	var cell := Button.new()
	cell.custom_minimum_size = BestiaryListItem.SIZE
	cell.expand_icon = true
	cell.icon = item.icon
	cell.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cell.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
	cell.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	cell.focus_mode = Control.FOCUS_NONE
	cell.pressed.connect(_select_item.bind(item))
	_item_cells[item.id] = cell
	return cell


func _refresh_items() -> void:
	var items := _sorted_items()
	var known := items.filter(func(item: ItemData) -> bool: return _bestiary.is_item_known(item.id)).size()
	_counter.text = "%d / %d descubiertos" % [known, items.size()]
	_select_item(_selected_item if _selected_item else items[0])


func _select_item(item: ItemData) -> void:
	_selected_item = item
	for other in _sorted_items():
		var cell: Button = _item_cells[other.id]
		var found := _bestiary.is_item_known(other.id)
		cell.tooltip_text = other.display_name if found else "???"
		for state in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
			cell.add_theme_color_override(state, Color.WHITE if found else Color.BLACK)
		var border: Color = QuestPalette.GOLD if other == item else ItemData.SLOT_COLORS[other.slot]
		for state in ["normal", "hover", "pressed"]:
			cell.add_theme_stylebox_override(state, UiStyles.build_panel_style(QuestPalette.DUNGEON_MUD if found else QuestPalette.DUNGEON_STONE, border, 3 if other == item or state != "normal" else 2, 6, 6))
	var known := _bestiary.is_item_known(item.id)
	_frames = []
	_sprite.texture = item.icon
	_sprite.modulate = Color.WHITE if known else Color.BLACK
	_name_label.text = item.display_name if known else "???"
	_name_label.add_theme_color_override("font_color", item.color() if known else QuestPalette.GOLD)
	_info.text = item_text(item, known)


static func item_text(item: ItemData, known: bool) -> String:
	var lines: Array[String] = ["Tipo: %s" % ItemData.SLOT_LABELS[item.slot]]
	if not known:
		lines.append("Todavía no encontraste este objeto.")
		return "\n".join(lines)
	lines.append("Rareza: %s" % ItemData.RARITY_LABELS[item.rarity])
	for text: String in [item.describe_stats(), item.describe_restriction(), "\n" + item.description]:
		if text != "":
			lines.append(text)
	return "\n".join(lines)


func _select(type: EnemyType) -> void:
	if type == null or _bestiary == null:
		return
	_selected = type
	for id: String in _items:
		(_items[id] as BestiaryListItem).set_selected(id == type.id)
	var entry := _bestiary.get_entry(type.id)
	var known := entry.tier() != BestiaryEntry.Tier.UNKNOWN
	_frames = _idle_frames(type) if known else _idle_frames(null)
	_sprite.texture = BestiaryListItem.first_frame(type)
	_sprite.modulate = Color.WHITE if known else Color.BLACK
	_name_label.text = (boss_label(type) + ": " if type.is_boss else "") + (type.display_name if known else "???")
	_name_label.add_theme_color_override("font_color", QuestPalette.BLOOD_LIGHT if type.is_boss else QuestPalette.GOLD)
	_info.text = detail_text(type, entry)


## Detail text for `type` at the entry's tier (also what the tests read).
static func detail_text(type: EnemyType, entry: BestiaryEntry) -> String:
	var tier := entry.tier()
	if tier == BestiaryEntry.Tier.UNKNOWN:
		return "Un guardián aguarda en las profundidades." if type.is_boss else "Todavía no has visto a este enemigo."
	var profile := type.get_target_profile()
	var lines: Array[String] = ["Objetivo: %s" % profile.goal_label(), "Comportamiento: %s" % profile.display_name, profile.description]
	if type.is_boss:  # progresion-10: special card, the pattern is shown from the first sighting
		lines = ["%s — %d fase%s" % [boss_label(type).to_upper(), type.boss_phases, "s" if type.boss_phases > 1 else ""], "Objetivo: %s" % profile.goal_label(), "Patrón: %s" % type.boss_pattern]
	lines.append("Visto por primera vez en el piso %d (más profundo: %d)." % [entry.first_seen_floor, entry.max_floor_seen])
	lines.append("Muertes: %d" % entry.kill_count)
	if tier == BestiaryEntry.Tier.SEEN:
		lines.append("\nDerrótalo para conocer sus estadísticas.")
		return "\n".join(lines)
	var floor_index := maxi(entry.max_floor_seen, 1)
	var config: FloorConfig = FloorManager.DEFAULT_CONFIG
	var hp_mult := config.enemy_hp_multiplier(floor_index) * type.hp_mult
	var dmg_mult := config.enemy_damage_multiplier(floor_index) * type.damage_mult
	lines.append("\nEstadísticas (piso %d)" % floor_index)
	lines.append("Vida: %d" % maxi(1, roundi(Enemy.resolved_hp(type) * hp_mult)))
	lines.append("Velocidad: %d" % roundi(Enemy.resolved_speed(type) * type.speed_mult))
	lines.append("Daño por contacto: %d" % maxi(1, roundi(Enemy.resolved_contact_damage(type) * dmg_mult)))
	if type.description != "":
		lines.append("\n%s" % type.description)
	if tier == BestiaryEntry.Tier.KILLED:
		lines.append("\n(%d muertes más para saberlo todo)" % (BestiaryEntry.MASTER_KILLS - entry.kill_count))
		return "\n".join(lines)
	lines.append("Daño a obras: %d" % maxi(1, roundi(Enemy.resolved_building_damage(type) * dmg_mult)))
	if type.damage_vs_relic > 0:
		lines.append("Daño a la Reliquia: %d" % maxi(1, roundi(type.damage_vs_relic * dmg_mult)))
	lines.append("Rol: %s" % ("Saqueador" if type.role == EnemyType.Role.RAIDER else "Cazador"))
	lines.append(_floor_range_text(type, config))
	if type.lore != "":
		lines.append("\n\"%s\"" % type.lore)
	return "\n".join(lines)


static func boss_label(type: EnemyType) -> String:
	return "Jefe" if type.boss_tier == 1 else "Minijefe"


static func _floor_range_text(type: EnemyType, config: FloorConfig) -> String:
	for f in range(1, config.max_floors + 1):
		var theme := config.theme(f)
		if theme and theme.boss == type:
			return "Guarda la salida del piso %d (%s)" % [f, theme.display_name]
	var floors: Array[int] = []
	for f in range(1, config.max_floors + 1):
		var pool := config.enemy_pool(f)
		if pool and type in pool.types and not floors.has(f):
			floors.append(f)
	if floors.is_empty():
		return "Aparece en: sin piso fijo"
	if floors.size() == 1:
		return "Aparece en el piso %d" % floors[0]
	return "Aparece en los pisos %d a %d" % [floors[0], floors[-1]]


static func _idle_frames(type: EnemyType) -> Array[Texture2D]:
	var out: Array[Texture2D] = []
	var frames := type.sprite_frames if type else null
	if frames == null:
		return out
	var names := frames.get_animation_names()
	var anim: StringName = &"idle" if frames.has_animation(&"idle") else (names[0] if names.size() > 0 else &"")
	if anim != &"":
		for i in frames.get_frame_count(anim):
			out.append(frames.get_frame_texture(anim, i))
	return out
