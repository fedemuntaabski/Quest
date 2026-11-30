extends CanvasLayer
class_name HUDController

const TOOLTIP_IRON := "Hierro: Se utiliza para construir obras en las salas."
const TOOLTIP_FOOD := "Comida: Se utiliza para subir de nivel a los héroes (clic derecho en su retrato)."
const TOOLTIP_LORE := "Saber: Se gasta en investigaciones (botón Investigar), en rescatar prisioneros y, si falta Comida, en subir de nivel (2 de Saber por cada Comida)."
const TOOLTIP_EMBERS := "Brasas: Se utilizan para iluminar salas oscuras y evitar la aparición de enemigos. Son también la vida de la Reliquia: cada golpe que recibe quita una y, si un golpe se lleva la última, se pierde. Encender salas nunca gasta la última."

const _STAT_BAR_PATH := "Control/BottomBar/BottomRow/ResourcePanel/MarginContainer/StatPanelUI"
const _BUILD_BUTTONS_PATH := "Control/BottomBar/BottomRow/BuildPanel/MarginContainer/BuildButtons"

@onready var stat_panel: StatPanelUI = get_node(_STAT_BAR_PATH)
@onready var stats_hud_panel: PanelContainer = $Control/BottomBar/BottomRow/ResourcePanel
@onready var portraits: VBoxContainer = $Control/Portraits

@onready var stat_tooltip: PanelContainer = get_node_or_null("Control/StatTooltip")
@onready var stat_tooltip_label: Label = get_node_or_null("Control/StatTooltip/Label")

@onready var chip_iron: Control = get_node_or_null(_STAT_BAR_PATH + "/ChipIron")
@onready var chip_food: Control = get_node_or_null(_STAT_BAR_PATH + "/ChipFood")
@onready var chip_lore: Control = get_node_or_null(_STAT_BAR_PATH + "/ChipLore")
@onready var chip_embers: Control = get_node_or_null(_STAT_BAR_PATH + "/ChipEmbers")

@onready var invasion_flash: ColorRect = get_node_or_null("Control/InvasionFlash")
@onready var building_menu: BuildingMenu = get_node_or_null("Control/BottomBar/BuildingMenu")
@onready var floor_label: Label = get_node_or_null("Control/TopLeft/FloorLabel")
@onready var production_button: Button = get_node_or_null(_BUILD_BUTTONS_PATH + "/ProductionButton")
@onready var defense_button: Button = get_node_or_null(_BUILD_BUTTONS_PATH + "/DefenseButton")
@onready var research_button: Button = get_node_or_null(_BUILD_BUTTONS_PATH + "/ResearchButton")

const INVASION_FLASH_ALPHA := 0.3
const ALERT_COLOR := Color(0.95, 0.3, 0.25)
const PAUSE_TEXT := "PAUSA  (X: velocidad)"
const ALERT_BEEP_HZ := 660.0
const ALERT_BEEP_SEC := 0.18
const ALERT_BEEP_RATE := 22050
const INVASION_FLASH_HALF_TIME := 0.25

const HINT_WIDTH := 440.0  # at text scale 1; grows with it up to HINT_MAX_WIDTH, then wraps more lines
const HINT_MAX_WIDTH := 640.0
const HINT_TOP := 72
const HINT_HOLD := 8.0
const HINT_FADE := 0.6

const TOOLTIP_GAP := 12.0
const TOOLTIP_SCREEN_PADDING := 8.0

var _bound_player_stats: PlayerStats

var _tooltip_anchor: Vector2 = Vector2.ZERO
var _tooltip_grow_up: bool = false
var _invasion_tween: Tween
var _alert_player: AudioStreamPlayer
## One per hero, in party order. hero_id → HeroPortrait.
var _portraits: Dictionary = {}
var character_popup: CharacterPopup
var building_popup: BuildingPopup
var pause_label: Label
var _stash_label: Label
var _hint_panel: PanelContainer
var _hint_title: Label
var _hint_body: Label
var _hint_tween: Tween
var boss_bar: BossBar
## Red blinking screen border while raiders hit the Relic (Relic.under_attack_changed).
var relic_alert: Panel
var _alert_tween: Tween
## Code-built, docked in BottomBar next to BuildingMenu (session 10).
var research_panel: ResearchPanel
var minimap: Minimap
## coop-12 (online only): player list + ping, short chat.
var player_list: PlayerList
var chat_panel: ChatPanel
## calidad-13: shortcut list (show_help / H) and the sound caption line.
var controls_help: ControlsHelp
var caption_label: Label
## primera-partida-16: always-on steps + first-time help (left column).
var objective_panel: ObjectivePanel
var help_card: HelpCard
var _caption_tween: Tween
const CAPTION_HOLD := 3.0


func _ready() -> void:
	add_to_group("hud")

	_wire_chip_tooltip(chip_iron, TOOLTIP_IRON)
	_wire_chip_tooltip(chip_food, TOOLTIP_FOOD)
	_wire_chip_tooltip(chip_lore, TOOLTIP_LORE)
	_wire_chip_tooltip(chip_embers, TOOLTIP_EMBERS)

	if stat_tooltip:
		stat_tooltip.grow_vertical = Control.GROW_DIRECTION_BEGIN
		if not stat_tooltip.resized.is_connected(_reposition_tooltip):
			stat_tooltip.resized.connect(_reposition_tooltip)

	var ps := ManagerLocator.get_player_stats()
	if ps:
		_bind_player_stats(ps)

	var rm := ManagerLocator.get_resource_manager()
	if rm:
		if not rm.resource_changed.is_connected(_on_resource_changed):
			rm.resource_changed.connect(_on_resource_changed)
		if not rm.production_changed.is_connected(_refresh_gains):
			rm.production_changed.connect(_refresh_gains)
		for key in rm.KEYS:
			_on_resource_changed(key, rm.get_resource(key), 0)
		_refresh_gains()

	var em := ManagerLocator.get_enemy_manager()
	if em:
		if not em.invasion_triggered.is_connected(_on_invasion_triggered):
			em.invasion_triggered.connect(_on_invasion_triggered)
		if not em.enemies_appeared.is_connected(_on_enemies_appeared):
			em.enemies_appeared.connect(_on_enemies_appeared)
		if not em.boss_spawned.is_connected(_on_boss_spawned):
			em.boss_spawned.connect(_on_boss_spawned)
	else:
		QuestLogger.warn(QuestLogger.Category.UI, "HUD: EnemyManager not found; invasion alert disabled.")

	# Floor index is fixed for a Main2d instance (a new floor = new Main2d + new
	# HUD), so one read at bind time is enough — no signal needed.
	var fm := ManagerLocator.get_floor_manager()
	if fm and floor_label:
		floor_label.text = "Piso %d/%d" % [fm.floor_index, fm.config.max_floors]

	# Bottom-bar build entry: tab index == Building.SlotType.
	_add_research_panel()
	if building_menu:
		if production_button:
			production_button.pressed.connect(building_menu.open_category.bind(int(Building.SlotType.MAJOR)))
		if defense_button:
			defense_button.pressed.connect(building_menu.open_category.bind(int(Building.SlotType.MINOR)))
		# The Investigación tab docks the ResearchPanel; closing the panel (Esc, right click) closes the menu.
		building_menu.research_tab_changed.connect(func(shown: bool) -> void:
			if shown:
				research_panel.open()
			else:
				research_panel.close())
		research_panel.visibility_changed.connect(func() -> void:
			if not research_panel.visible and building_menu.visible and building_menu.tabs.current_tab == BuildingMenu.RESEARCH_TAB:
				building_menu.close_menu())
	if research_button:
		research_button.pressed.connect(_on_research_pressed)

	_add_stash_counter()
	_add_minimap()
	var room_manager := ManagerLocator.get_room_manager()
	if room_manager:
		room_manager.slot_clicked.connect(_on_slot_clicked)
		room_manager.building_clicked.connect(_on_building_clicked)
	_add_hint_panel()  # before the popups: a hint never covers the hero sheet
	character_popup = CharacterPopup.new()
	character_popup.name = "CharacterPopup"
	$Control.add_child(character_popup)
	building_popup = BuildingPopup.new()
	building_popup.name = "BuildingPopup"
	$Control.add_child(building_popup)
	_add_pause_label()
	_add_relic_alert()
	_add_guidance()
	_add_coop_widgets()
	_add_caption_label()
	controls_help = ControlsHelp.new()
	controls_help.name = "ControlsHelp"
	$Control.add_child(controls_help)
	var cursor := VirtualCursor.new()
	cursor.name = "VirtualCursor"
	add_child(cursor)
	var bestiary := ManagerLocator.get_bestiary()
	if bestiary and not bestiary.entry_unlocked.is_connected(_on_bestiary_unlocked):
		bestiary.entry_unlocked.connect(_on_bestiary_unlocked)

	# Death/victory: nothing modal may stay open over the overlays. A single
	# hero falling no longer ends the run (heroes-9), so this keys off the
	# DEAD state, not PlayerStats.player_died.
	var gsm := ManagerLocator.get_game_state_manager()
	if gsm and not gsm.victory_entered.is_connected(close_popups):
		gsm.victory_entered.connect(close_popups)
	if gsm and not gsm.state_changed.is_connected(_on_game_state_changed):
		gsm.state_changed.connect(_on_game_state_changed)


func _on_game_state_changed(new_state: GameStateManager.State, _old: GameStateManager.State) -> void:
	if new_state == GameStateManager.State.DEAD:
		close_popups()


## Screen y of the top of the visible BottomBar (resources, open menus):
## ExitIndicator keeps its edge arrow above it. INF when there is none.
func get_bottom_bar_top() -> float:
	var top := INF
	for child in $Control/BottomBar.get_children():
		if child is Control and child.visible:
			top = minf(top, child.get_global_transform_with_canvas().origin.y)
	return top


func close_popups() -> void:
	character_popup.close()
	building_popup.close()
	research_panel.close()
	if help_card:
		help_card.clear()
	if controls_help:
		controls_help.hide()
	if building_menu:
		building_menu.close_menu()


## Inside BuildingMenu's frame, under its tabs, like the Mayores/Menores cards
## (visual-24: docked apart, the tab strip floated over the room). Without a
## BuildingMenu, above the resource row.
func _add_research_panel() -> void:
	research_panel = ResearchPanel.new()
	research_panel.name = "ResearchPanel"
	research_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	if building_menu:
		building_menu.options.get_parent().add_child(research_panel)
		research_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())  # the menu's frame is enough
		return
	var bar := $Control/BottomBar
	bar.add_child(research_panel)
	bar.move_child(research_panel, $Control/BottomBar/BottomRow.get_index())


func _on_research_pressed() -> void:
	if building_menu == null:
		research_panel.toggle()
	elif building_menu.visible and building_menu.tabs.current_tab == BuildingMenu.RESEARCH_TAB:
		building_menu.close_menu()
	else:
		building_menu.open_category(BuildingMenu.RESEARCH_TAB)


## build_major / build_minor / build_research (B / V / R by default, remappable since
## calidad-13) open Mayores / Menores / Investigación (1-9 pick a card once open).
func _unhandled_key_input(event: InputEvent) -> void:
	if building_menu == null or not (event is InputEventKey and event.pressed and not event.echo) or event.ctrl_pressed:
		return
	if event.is_action_pressed("chat") and chat_panel and Net.is_online():  # coop-12: chat menu
		chat_panel.toggle_menu()
		get_viewport().set_input_as_handled()
		return
	var gsm := ManagerLocator.get_game_state_manager()
	if gsm and not gsm.is_active():  # the HUD processes on a paused tree
		return
	var tab := -1
	if event.is_action_pressed("build_major"):
		tab = 0
	elif event.is_action_pressed("build_minor"):
		tab = 1
	elif event.is_action_pressed("build_research"):
		tab = BuildingMenu.RESEARCH_TAB
	if tab >= 0:
		building_menu.open_category(tab)
		get_viewport().set_input_as_handled()


## "Mochila 3/20" at the end of the bottom row: how full the party stash is (red when full).
func _add_stash_counter() -> void:
	var inventory := ManagerLocator.get_party_inventory()
	if inventory == null:
		return
	_stash_label = Label.new()
	_stash_label.name = "StashCounter"
	_stash_label.size_flags_vertical = Control.SIZE_SHRINK_END
	_stash_label.mouse_filter = Control.MOUSE_FILTER_STOP
	_stash_label.tooltip_text = "Mochila del grupo: objetos de los cofres. Equípalos desde la ficha del héroe (clic derecho en su retrato)."
	$Control/BottomBar/BottomRow.add_child(_stash_label)
	inventory.stash_changed.connect(_refresh_stash_counter)
	_refresh_stash_counter()


func _refresh_stash_counter() -> void:
	var inventory := ManagerLocator.get_party_inventory()
	var full: bool = inventory.stash_size() >= inventory.STASH_CAPACITY
	_stash_label.text = "Mochila %d/%d" % [inventory.stash_size(), inventory.STASH_CAPACITY]
	_stash_label.add_theme_color_override("font_color", QuestPalette.UI_TEXT_BLOCKED if full else QuestPalette.PARCHMENT)


## Tactical pause banner (PauseController → ManagerLocator.get_hud().set_pause_label).
func _add_pause_label() -> void:
	pause_label = Label.new()
	pause_label.name = "PauseLabel"
	pause_label.text = PAUSE_TEXT
	pause_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pause_label.add_theme_font_size_override("font_size", Accessibility.font(32))
	pause_label.visible = false
	$Control.add_child(pause_label)
	pause_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 24)


func _add_relic_alert() -> void:
	relic_alert = Panel.new()
	relic_alert.name = "RelicAlert"
	relic_alert.mouse_filter = Control.MOUSE_FILTER_IGNORE
	relic_alert.visible = false
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.border_color = QuestPalette.BLOOD
	style.set_border_width_all(10)
	relic_alert.add_theme_stylebox_override("panel", style)
	$Control.add_child(relic_alert)
	relic_alert.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var relic := ManagerLocator.get_relic()
	if relic:
		relic.under_attack_changed.connect(set_relic_alert)
		relic.hit_taken.connect(stat_panel.show_embers_loss)


func set_relic_alert(active: bool) -> void:
	if _alert_tween:
		_alert_tween.kill()
	relic_alert.visible = active
	stat_panel.set_embers_alert(active)
	if not active:
		return
	relic_alert.modulate.a = 1.0
	show_caption("Alerta: la Reliquia está bajo ataque")
	show_help("reliquia")
	if Accessibility.reduce_flashes:
		return  # steady border, no blinking
	_alert_tween = create_tween().set_loops().set_ignore_time_scale()
	_alert_tween.tween_property(relic_alert, "modulate:a", 0.25, 0.3)
	_alert_tween.tween_property(relic_alert, "modulate:a", 1.0, 0.3)


## Objective + help, and what triggers each help. Left column: nothing here covers
## the map's center or takes clicks.
func _add_guidance() -> void:
	var top_left := get_node_or_null("Control/TopLeft")
	if top_left == null:
		return
	objective_panel = ObjectivePanel.new()
	objective_panel.name = "ObjectivePanel"
	top_left.add_child(objective_panel)
	help_card = HelpCard.new()
	help_card.name = "HelpCard"
	top_left.add_child(help_card)
	var tutorial := ManagerLocator.get_tutorial()
	if tutorial:  # intro-tutorial-17: the steps own the card
		tutorial.step_changed.connect(func(_step: int) -> void: _show_tutorial_step(tutorial))
		_show_tutorial_step(tutorial)
	show_help("controles")
	var rooms := ManagerLocator.get_room_manager()
	if rooms and rooms.door_turn_system:
		rooms.door_turn_system.room_revealed.connect(_on_room_revealed)
	var ps := ManagerLocator.get_player_stats()
	if ps:
		ps.hero_downed.connect(func(_id: String) -> void: show_help("heroe_caido"))
	var extraction := ManagerLocator.get_extraction_manager()
	if extraction:
		extraction.phase_changed.connect(_on_extraction_phase)
	var relic := ManagerLocator.get_relic()
	if relic:
		relic.drop_changed.connect(_on_relic_drop_changed)


func _show_tutorial_step(tutorial: Tutorial) -> void:
	help_card.show_pinned("tutorial_%d" % tutorial.step, tutorial.help_title(), tutorial.help_body())


## Once per install; local to each player (never relayed to the others).
## The Tutorial's own cards replace them (and do not spend them).
func show_help(id: String) -> void:
	var settings := ManagerLocator.get_settings_manager()
	if help_card == null or settings == null or not settings.should_show_help(id):
		return
	if ManagerLocator.get_tutorial():
		return
	settings.mark_help_seen(id)
	help_card.enqueue(id)


func _on_room_revealed(group_id: String, _cells: Array[Vector2i]) -> void:
	var rooms := ManagerLocator.get_room_manager()
	for zone_id in rooms.get_group_zone_ids(group_id):
		if rooms.get_zone_kind(zone_id) == "room" and not rooms.is_zone_lit(zone_id):
			show_help("sala_oscura")


func _on_extraction_phase(new_phase: ExtractionManager.Phase, _old: ExtractionManager.Phase) -> void:
	if new_phase != ExtractionManager.Phase.EXTRACTION:
		return
	var relic := ManagerLocator.get_relic()
	var carrier := relic.get_carrier() if relic else null
	var who := carrier.character_data.display_name if carrier and carrier.character_data else "Un héroe"
	show_local_hint("¡Reliquia recogida!", "%s la lleva. Las puertas se bloquean y llegan oleadas: llevala a la salida." % who, QuestPalette.GOLD_LIGHT)


func _on_relic_drop_changed(dropped: bool) -> void:
	var relic := ManagerLocator.get_relic()
	if dropped and relic:
		show_local_hint("¡Reliquia caída!", "Quedó en %s. Cualquier héroe en esa sala puede tomarla: clic en ella." % _room_label(ManagerLocator.get_room_manager(), relic.drop_zone_id), QuestPalette.GOLD_LIGHT)


## A refused action: on the hint card, readable, for this player only.
func show_refusal(reason: String) -> void:
	show_local_hint("No se puede", reason, QuestPalette.UI_TEXT_BLOCKED)


## First-discovery tip of a room type (FloorManager → ManagerLocator.get_hud().show_hint):
## top-center card that fades by itself; a newer hint replaces the old one.
func _add_hint_panel() -> void:
	_hint_panel = PanelContainer.new()
	_hint_panel.name = "HintPanel"
	_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# juego-44: own opaque card (the engine default panel is 60 % see-through: over a lit room the text didn't read)
	_hint_panel.add_theme_stylebox_override("panel", UiStyles.build_panel_style(Color(0.06, 0.05, 0.05, 0.94), QuestPalette.GOLD_DARK, 2, 6))
	_hint_panel.visible = false
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_title = Label.new()
	_hint_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_body = Label.new()
	_hint_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_hint_title)
	box.add_child(_hint_body)
	margin.add_child(box)
	_hint_panel.add_child(margin)
	$Control.add_child(_hint_panel)
	_hint_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, HINT_TOP)


var _last_hint := ""
var _last_hint_msec := 0


func show_hint(title: String, text: String, color: Color) -> void:
	NetSync.broadcast("hint", {"title": title, "text": text, "color": color})  # coop-12: shared notices
	show_local_hint(title, text, color)


func show_local_hint(title: String, text: String, color: Color) -> void:
	# coop-12: a client may get the same notice locally and from the host: show it once.
	var key := title + "|" + text
	if not Net.is_authority() and key == _last_hint and Time.get_ticks_msec() - _last_hint_msec < 3000:
		return
	_last_hint = key
	_last_hint_msec = Time.get_ticks_msec()
	if _hint_panel == null:
		return
	_hint_title.text = title
	_hint_title.add_theme_color_override("font_color", color)
	_hint_body.text = text
	# sized on each show: the text scale can change mid-run (Opciones)
	var width := minf(HINT_WIDTH * Accessibility.text_scale, HINT_MAX_WIDTH) - 24.0
	_hint_title.add_theme_font_size_override("font_size", Accessibility.font(20))
	_hint_title.custom_minimum_size.x = width
	_hint_body.custom_minimum_size.x = width
	_fit_hint_panel()
	_fit_hint_panel.call_deferred()  # again once the labels re-wrapped at the new width (else it keeps a tall first guess)
	if _hint_tween:
		_hint_tween.kill()
	_hint_panel.modulate.a = 1.0
	_hint_panel.visible = true
	_hint_tween = create_tween().set_ignore_time_scale()
	_hint_tween.tween_interval(HINT_HOLD)
	_hint_tween.tween_property(_hint_panel, "modulate:a", 0.0, HINT_FADE)
	_hint_tween.tween_callback(_hint_panel.hide)


func _fit_hint_panel() -> void:
	_hint_panel.reset_size()
	_hint_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, HINT_TOP)


const BESTIARY_TIER_TEXT := {
	BestiaryEntry.Tier.SEEN: "Descubierto",
	BestiaryEntry.Tier.KILLED: "Estadísticas desbloqueadas",
	BestiaryEntry.Tier.MASTERED: "Registro completo",
}


## "Nuevo registro" toast when a bestiary entry reaches a new tier.
func _on_bestiary_unlocked(enemy_id: String, tier: BestiaryEntry.Tier) -> void:
	var bestiary := ManagerLocator.get_bestiary()
	var type := bestiary.get_type(enemy_id) if bestiary else null
	if type and not _hint_panel.visible:  # a toast never replaces a notice being read
		show_hint("Nuevo registro", "%s: %s" % [type.display_name, BESTIARY_TIER_TEXT.get(tier, "")], QuestPalette.GOLD)


func toggle_controls_help() -> void:
	if controls_help:
		controls_help.toggle()


## Bottom-center caption for important sounds ("♪ ..."), only with sound_captions.
func _add_caption_label() -> void:
	caption_label = Label.new()
	caption_label.name = "SoundCaption"
	caption_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption_label.add_theme_font_size_override("font_size", Accessibility.font(18))
	caption_label.add_theme_color_override("font_color", QuestPalette.PARCHMENT)
	caption_label.add_theme_color_override("font_outline_color", Color.BLACK)
	caption_label.add_theme_constant_override("outline_size", 6)
	caption_label.visible = false
	$Control.add_child(caption_label)
	caption_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 230)


func show_caption(text: String) -> void:
	if caption_label == null or not Accessibility.sound_captions:
		return
	caption_label.text = "♪ " + text
	caption_label.reset_size()
	caption_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 230)
	caption_label.modulate.a = 1.0
	caption_label.visible = true
	if _caption_tween:
		_caption_tween.kill()
	_caption_tween = create_tween().set_ignore_time_scale()
	_caption_tween.tween_interval(CAPTION_HOLD)
	_caption_tween.tween_property(caption_label, "modulate:a", 0.0, 0.4)
	_caption_tween.tween_callback(caption_label.hide)


## Banner: "PAUSA" while frozen, "2x" while running fast, hidden at plain 1x.
func set_pause_label(v: bool, speed: int = 1) -> void:
	if pause_label:
		pause_label.text = PAUSE_TEXT if v else "%dx" % speed
		pause_label.visible = v or speed > 1


## coop-12: an open tactical-pause vote ("PAUSA? 1/2" or "SEGUIR? 1/2").
func set_pause_vote(votes: int, needed: int, paused: bool) -> void:
	if pause_label:
		pause_label.text = "%s? %d/%d  (Espacio: votar)" % ["SEGUIR" if paused else "PAUSA", votes, needed]
		pause_label.visible = true


## coop-12: player list (top-left, under the floor label), chat (bottom-left) and
## join/leave notices. Only for a co-op session; offline nothing is added.
func _add_coop_widgets() -> void:
	var session := Net.session()
	if session == null or not session.is_online():
		return
	player_list = PlayerList.new()
	player_list.name = "PlayerList"
	var top_left := get_node_or_null("Control/TopLeft")
	if top_left:
		top_left.add_child(player_list)
	chat_panel = ChatPanel.new()
	chat_panel.name = "ChatPanel"
	$Control.add_child(chat_panel)
	chat_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 16)
	chat_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	# Only the host emits these; show_hint relays the notice to the clients.
	session.player_joined.connect(func(_peer: int, player_name: String) -> void:
		show_hint("Jugadores", "%s se unió a la partida" % player_name, QuestPalette.GOLD_LIGHT))
	session.player_left.connect(func(_peer: int, player_name: String) -> void:
		show_hint("Jugadores", "%s salió de la partida" % player_name, QuestPalette.PARCHMENT))


## coop-12: chat line or map ping (NetCommands._social on the host, NetSync event
## on a client). data.peer = who sent it.
func on_social(kind: String, data: Dictionary) -> void:
	var session := Net.session()
	var peer: int = data.get("peer", 1)
	var color: Color = session.player_color(peer) if session else QuestPalette.GOLD_LIGHT
	match kind:
		"chat":
			var messages: Array[String] = session.config.chat_messages if session else []
			var i: int = data.get("i", -1)
			if chat_panel and i >= 0 and i < messages.size():
				chat_panel.add_message(session.player_name(peer), color, messages[i])
		"map_ping":
			var zone_id: String = data.get("zone", "")
			if minimap:
				minimap.add_map_ping(zone_id, color)
			var rm := ManagerLocator.get_room_manager()
			if rm and rm.zones.has(zone_id):
				var marker := MapPingMarker.new().setup(color)
				marker.position = rm.zones[zone_id]["center_position"]
				rm.add_child(marker)


## Built in code (not in HUD.tscn): bottom-right corner, self-wiring.
func _add_minimap() -> void:
	minimap = Minimap.new()
	minimap.name = "Minimap"
	$Control.add_child(minimap)
	minimap.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_KEEP_SIZE, 16)


# ---------------- PLAYER STATS BINDING ----------------

func _bind_player_stats(ps: PlayerStats) -> void:
	if ps == null:
		return

	if _bound_player_stats and _bound_player_stats.stats_changed.is_connected(_on_player_stats_changed):
		_bound_player_stats.stats_changed.disconnect(_on_player_stats_changed)

	_bound_player_stats = ps

	if not ps.stats_changed.is_connected(_on_player_stats_changed):
		ps.stats_changed.connect(_on_player_stats_changed)
	var selection := ManagerLocator.get_selection_manager()
	if selection and not selection.selection_changed.is_connected(_refresh_selection):
		selection.selection_changed.connect(_refresh_selection)
	if selection and not selection.groups_changed.is_connected(_refresh_groups):
		selection.groups_changed.connect(_refresh_groups)

	for stats in ps.get_all_stats():
		_on_player_stats_changed(stats)


## One portrait per hero id; a new CharacterStats for a hero that already has
## one (re-register) just rebinds it.
func _on_player_stats_changed(stats: CharacterStats) -> void:
	if stats == null:
		return

	var portrait: HeroPortrait = _portraits.get(stats.hero_id)
	if portrait == null:
		var owner_player := stats.get_parent() as Player
		add_hero_portrait(stats, owner_player.character_data if owner_player else null)
	elif portrait.stats != stats:
		portrait.bind_stats(stats)


# ---------------- PORTRAITS ----------------

## Stacks one more portrait in the top-right column (multi-hero ready).
func add_hero_portrait(stats: CharacterStats, data: CharacterData) -> HeroPortrait:
	var portrait := HeroPortrait.new()
	portrait.setup(stats, data)
	var owner_player := stats.get_parent() as Player
	if owner_player and owner_player.abilities:
		portrait.bind_abilities(owner_player.abilities)
	if owner_player and owner_player.inventory:
		portrait.bind_inventory(owner_player.inventory)
	portrait.portrait_clicked.connect(_on_portrait_clicked)
	portrait.portrait_ctrl_clicked.connect(_on_portrait_ctrl_clicked)
	portrait.portrait_right_clicked.connect(open_hero_sheet)
	portraits.add_child(portrait)
	if owner_player:
		portrait.bind_carrier(owner_player)
	_portraits[stats.hero_id] = portrait
	_refresh_selection()
	_refresh_groups()
	return portrait


## Left click: select only that hero; on the sole selected one, open its sheet
## (single-hero play: always the sheet, as before session 12).
func _on_portrait_clicked(portrait: HeroPortrait) -> void:
	var selection := ManagerLocator.get_selection_manager()
	if selection and portrait.stats and not selection.is_only(portrait.stats.hero_id):
		hide_simple_tooltip()
		selection.select_only(portrait.stats.hero_id)
	else:
		open_hero_sheet(portrait)


## Ctrl + left click: add/remove that hero.
func _on_portrait_ctrl_clicked(portrait: HeroPortrait) -> void:
	var selection := ManagerLocator.get_selection_manager()
	if selection and portrait.stats:
		selection.toggle(portrait.stats.hero_id)


## CharacterPopup for this portrait's hero (not necessarily the selected one).
func open_hero_sheet(portrait: HeroPortrait) -> void:
	hide_simple_tooltip()
	character_popup.open_for(portrait.stats, portrait.character_data)


func _refresh_selection(_selected_ids: Array[String] = []) -> void:
	var selection := ManagerLocator.get_selection_manager()
	for hero_id: String in _portraits:
		(_portraits[hero_id] as HeroPortrait).set_selected(selection != null and selection.is_selected(hero_id))


func _refresh_groups() -> void:
	var selection := ManagerLocator.get_selection_manager()
	for hero_id: String in _portraits:
		(_portraits[hero_id] as HeroPortrait).set_groups(selection.group_of(hero_id) if selection else [])


func _on_resource_changed(key: String, amount: int, _delta: int) -> void:
	if stat_panel:
		stat_panel.update_resource(key, amount)


func _refresh_gains() -> void:
	var rm := ManagerLocator.get_resource_manager()
	if rm == null or stat_panel == null:
		return
	for key in rm.KEYS:
		stat_panel.update_gain(key, rm.get_turn_yield(key))


# ---------------- BUILDING MENU ----------------

## Armed-mode slot pick (RoomManager.slot_clicked); a no-op unless a building is armed.
func _on_slot_clicked(_zone_id: String, slot: BuildingSlot) -> void:
	if slot.is_empty():
		open_building_menu(slot)


## A built building was clicked: repair/demolish popup (never while a building is armed).
func _on_building_clicked(_zone_id: String, slot: BuildingSlot) -> void:
	if building_menu and building_menu.is_armed():
		return
	if slot.built_building is Building:
		building_popup.open_for(slot.built_building)


func open_building_menu(slot: BuildingSlot) -> void:
	if building_menu == null:
		QuestLogger.warn(QuestLogger.Category.UI, "HUD: BuildingMenu node missing.")
		return
	building_menu.open_menu(slot)


# ---------------- INVASION ALERT ----------------

func _on_invasion_triggered(_spawn_rooms: Array[RoomZone], _enemy_count: int) -> void:
	trigger_invasion_alert()


## Telegraph of any spawn (door invasion or extraction wave): where they appeared
## (top hint + a floating mark on each room), the red flash for waves (door
## invasions already flash through invasion_triggered) and a placeholder beep.
func _on_enemies_appeared(zone_ids: Array[String], count: int, source: String) -> void:
	var room_manager := ManagerLocator.get_room_manager()
	var names: Array[String] = []
	for zone_id in zone_ids:
		names.append(_room_label(room_manager, zone_id))
		if room_manager:
			FloatingTextManager.say(room_manager.get_center(zone_id), "¡Enemigos!", ALERT_COLOR, true)
	if source == "boss":
		pass  # _on_boss_spawned says it
	elif source == "summon":
		show_hint("Invocación", "El jefe llama refuerzos en: %s" % ", ".join(names), ALERT_COLOR)
	elif source == "wave":
		show_hint("Oleada", "%s por: %s" % [_enemy_count_text(count) + (" entra" if count == 1 else " entran"), ", ".join(names)], ALERT_COLOR)
		trigger_invasion_alert()
	else:
		show_hint("Invasión", "%s en: %s" % [_enemy_count_text(count) + (" apareció" if count == 1 else " aparecieron"), ", ".join(names)], ALERT_COLOR)
	_play_alert("Alerta: enemigos en %s" % ", ".join(names))


func _enemy_count_text(count: int) -> String:
	return "1 enemigo" if count == 1 else "%d enemigos" % count


## progresion-10: the floor's boss woke up in the exit room.
func _on_boss_spawned(boss: Enemy) -> void:
	if boss_bar == null:
		boss_bar = BossBar.new()
		boss_bar.name = "BossBar"
		$Control.add_child(boss_bar)
	boss_bar.track(boss)
	show_hint(boss.type.display_name, "Custodia la salida: derrótalo para poder extraer la Reliquia.", QuestPalette.BLOOD_LIGHT)
	trigger_invasion_alert()


## "Sala 3" for plain rooms, the type name ("Élite", "Botín"...) for special ones.
func _room_label(room_manager: RoomManager, zone_id: String) -> String:
	if room_manager:
		var type := room_manager.get_room_type(zone_id)
		var visual := room_manager.visual_config.room_type_visual(type) if room_manager.visual_config else null
		if type != RoomData.RoomType.COMBAT and visual and visual.display_name != "":
			return visual.display_name
	return "Sala %s" % zone_id.get_slice("_", 1) if zone_id.begins_with("room_") else zone_id


## Alert sound: AudioDirector "alert" (sfx/alert.ogg) when the file exists, else a short generated beep.
## Runs on every peer (enemies_appeared is relayed), so it is not a host-relayed key.
func _play_alert(caption: String = "Alerta: enemigos") -> void:
	show_caption(caption)
	var audio := ManagerLocator.get_audio()
	if audio:
		audio.play_sfx(&"alert")
		if audio.has_sfx(&"alert"):
			return
	if _alert_player == null:
		_alert_player = AudioStreamPlayer.new()
		_alert_player.name = "AlertPlayer"
		_alert_player.bus = &"SFX"
		_alert_player.stream = _load_alert_stream()
		add_child(_alert_player)
	_alert_player.play()


func _load_alert_stream() -> AudioStream:
	var samples := int(ALERT_BEEP_RATE * ALERT_BEEP_SEC)
	var data := PackedByteArray()
	data.resize(samples * 2)
	for i in samples:
		var envelope := 1.0 - float(i) / samples
		data.encode_s16(i * 2, int(sin(TAU * ALERT_BEEP_HZ * i / ALERT_BEEP_RATE) * 0.35 * envelope * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = ALERT_BEEP_RATE
	wav.data = data
	return wav


## Emergency-light pulse: red overlay alpha 0 -> 0.3 -> 0 (none with reduce_flashes:
## the hint and the minimap ring already say it).
func trigger_invasion_alert() -> void:
	if invasion_flash == null or Accessibility.reduce_flashes:
		return
	if _invasion_tween and _invasion_tween.is_valid():
		_invasion_tween.kill()
	invasion_flash.color.a = 0.0
	_invasion_tween = create_tween()
	_invasion_tween.tween_property(invasion_flash, "color:a", INVASION_FLASH_ALPHA, INVASION_FLASH_HALF_TIME)
	_invasion_tween.tween_property(invasion_flash, "color:a", 0.0, INVASION_FLASH_HALF_TIME)


# ---------------- CHIP TOOLTIPS ----------------

func _wire_chip_tooltip(chip: Control, text: String) -> void:
	if chip == null:
		return
	chip.mouse_entered.connect(_on_chip_hovered.bind(chip, text))
	chip.mouse_exited.connect(hide_simple_tooltip)


## Resource bar sits at the bottom → tooltip grows up above the chip.
func _on_chip_hovered(chip: Control, text: String) -> void:
	var chip_rect := chip.get_global_rect()
	show_simple_tooltip(text, chip_rect.position - Vector2(0.0, TOOLTIP_GAP), true)


# ---------------- TOOLTIP ----------------

## `global_pos` is the anchor point the tooltip grows from. When `grow_up` is
## true (bottom HUD bar), the tooltip's bottom edge sits at that point instead
## of its top-left, and the panel is clamped to stay fully on-screen.
func show_simple_tooltip(text: String, global_pos: Variant = null, grow_up: bool = false) -> void:
	if stat_tooltip == null or stat_tooltip_label == null:
		return

	stat_tooltip_label.text = text
	stat_tooltip.visible = true

	if global_pos != null:
		_tooltip_anchor = global_pos
	else:
		var panel_rect := stats_hud_panel.get_global_rect() if stats_hud_panel else stat_panel.get_global_rect()
		_tooltip_anchor = panel_rect.position + Vector2(panel_rect.size.x + 12.0, 0.0)

	_tooltip_grow_up = grow_up
	stat_tooltip.grow_vertical = Control.GROW_DIRECTION_BEGIN if grow_up else Control.GROW_DIRECTION_END
	stat_tooltip.reset_size()
	_reposition_tooltip()


func hide_simple_tooltip() -> void:
	if stat_tooltip:
		stat_tooltip.visible = false


func _reposition_tooltip() -> void:
	if stat_tooltip == null or not stat_tooltip.visible:
		return

	var size := stat_tooltip.size
	var vp := stat_tooltip.get_viewport_rect().size
	var pos := _tooltip_anchor

	if _tooltip_grow_up:
		pos.y -= size.y

	pos.x = clampf(pos.x, TOOLTIP_SCREEN_PADDING, maxf(TOOLTIP_SCREEN_PADDING, vp.x - size.x - TOOLTIP_SCREEN_PADDING))
	pos.y = clampf(pos.y, TOOLTIP_SCREEN_PADDING, maxf(TOOLTIP_SCREEN_PADDING, vp.y - size.y - TOOLTIP_SCREEN_PADDING))

	stat_tooltip.global_position = pos
