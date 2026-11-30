extends Node2D

# Main2d: minimal gameplay scaffold.
# Spawns the party (PartyConfig: the selected hero + companions; HP-only
# stats from SaveManager/PlayerStats; Tab/portrait selects who moves) into
# a per-floor seeded MapGenerator map (fallback: FALLBACK_LAYOUT) built by
# RoomManager, drives the DoorTurnSystem stub
# (global turn advances on door-open, ticks ResourceManager, reveals rooms),
# and wires the pause/death overlays. No combat, cards, or real enemy/dungeon-
# generation systems.

const PLAYER_SCENE := preload("res://scenes/entities/Player.tscn")
const RELIC_SCENE := preload("res://scenes/world/Relic.tscn")
const TILE_RENDERER_SCENE := preload("res://scenes/world/MapTileRenderer.tscn")
const DOOR_SCENE := preload("res://scenes/world/Door.tscn")
## Party cap with recruits (GameSession; preloaded: autoload names aren't identifiers in --script tests).
const MAX_PARTY: int = preload("res://scripts/autoload/GameSession.gd").MAX_PARTY
## Relic sits above the start room's center: the lit start room's MAJOR build
## slot occupies the center itself (RoomZone.BUILDING_SLOT_OFFSETS[0]).
const RELIC_OFFSET := Vector2(0, -56)
## Hand-authored map (the pre-workshop 5-room layout). Used when
## force_fallback_layout is on or the generated map fails validation.
const FALLBACK_LAYOUT: MapLayout = preload("res://resources/maps/fallback_layout.tres")

## Debug: skip MapGenerator and always play FALLBACK_LAYOUT.
@export var force_fallback_layout: bool = false
## Debug/tests: floor index used when run without the Main orchestrator.
@export var standalone_floor: int = 1
## Heroes spawned every floor (session 12).
@export var party_config: PartyConfig = preload("res://resources/characters/party_config.tres")

# ─────────────────────────────────────────────
# NODES
# ─────────────────────────────────────────────
@onready var floor_layer: TileMapLayer = $Floor
@onready var room_manager: RoomManager = $RoomManager
@onready var player_action_controller: PlayerActionController = $PlayerActionController
@onready var doors_root: Node2D = $Doors
@onready var pause_menu: PauseMenu = $PauseMenu
@onready var death_overlay: DeathOverlay = $DeathOverlay
@onready var victory_overlay: VictoryOverlay = $VictoryOverlay

var game_state_manager: GameStateManager
## Party in spawn order; `player` = heroes[0] (the hero picked in
## HeroSelectMenu, holder of the only camera) — not the selected one.
var heroes: Array[Player] = []
var player: Player
var camera: GameCamera
var door_turn_system: DoorTurnSystem
var enemy_manager: EnemyManager
var extraction_manager: ExtractionManager
var floor_manager: FloorManager
var exit_indicator: ExitIndicator
var relic: Relic
var relic_controller: RelicController
var map_layout: MapLayout
var tile_renderer: MapTileRenderer

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────
var _is_dead: bool = false
var pause_controller: PauseController
var hero_input: HeroInputController
var loot_spawner: LootSpawner
var prisoner_spawner: PrisonerSpawner
var hazard_spawner: HazardSpawner
var net_sync: NetSync
## intro-tutorial-17: only in the menu's Tutorial.
var tutorial: Tutorial
## zone_id -> AltarShrine (progresion-10).
var altars: Dictionary = {}

# ─────────────────────────────────────────────
# INIT
# ─────────────────────────────────────────────
func _ready() -> void:
	# Main (and so WorldContainer) is ALWAYS: the world must opt out to freeze with
	# the Esc menu and the end screens. Only these stay alive on a paused tree (plus
	# PauseMenu, GameStateManager, NetSync and PauseController, which say so themselves).
	process_mode = Node.PROCESS_MODE_PAUSABLE
	death_overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	victory_overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("main2d")

	_ensure_game_state_manager()
	_setup_door_turn_system()
	_setup_floor_manager()
	_setup_room_manager()
	_setup_enemy_manager()
	_setup_extraction_manager()
	_register_groups_and_doors()
	_setup_exit_indicator()
	_spawn_heroes()
	_spawn_relic()
	_setup_player_action_controller()
	_setup_controllers()
	_connect_signals()
	var audio := ManagerLocator.get_audio()
	var theme := floor_manager.theme()
	if audio and theme:
		audio.play_music(theme.music_path)
	# audio-18: the Reliquia is taken -> extraction theme (every peer gets phase_changed)
	extraction_manager.phase_changed.connect(func(phase: int, _old: int) -> void:
		var a := ManagerLocator.get_audio()
		if a and phase == ExtractionManager.Phase.EXTRACTION:
			a.play_music(a.MUSIC_EXTRACTION))

func _setup_controllers() -> void:
	pause_controller = PauseController.new()
	pause_controller.name = "PauseController"
	add_child(pause_controller)
	move_child(pause_controller, 0)  # _input runs last-child-first: PauseMenu's panels see Esc before it
	pause_controller.setup(game_state_manager)

	hero_input = HeroInputController.new()
	hero_input.name = "HeroInputController"
	add_child(hero_input)
	hero_input.setup(heroes, camera, _is_gameplay_active)

	loot_spawner = LootSpawner.new()
	loot_spawner.name = "LootSpawner"
	add_child(loot_spawner)
	loot_spawner.setup(room_manager, door_turn_system, floor_manager)

	prisoner_spawner = PrisonerSpawner.new()
	prisoner_spawner.name = "PrisonerSpawner"
	add_child(prisoner_spawner)
	prisoner_spawner.setup(room_manager, door_turn_system, floor_manager, recruit_hero, loot_spawner)

	hazard_spawner = HazardSpawner.new()
	hazard_spawner.name = "HazardSpawner"
	add_child(hazard_spawner)
	hazard_spawner.setup(room_manager, door_turn_system, floor_manager)

	if is_tutorial():
		tutorial = Tutorial.new()
		tutorial.name = "Tutorial"
		add_child(tutorial)
		tutorial.setup(self)

	if Net.is_online():  # coop-12: snapshots/state/events host <-> clients
		net_sync = NetSync.new()
		net_sync.name = "NetSync"
		add_child(net_sync)
		net_sync.setup(self)
		var session := Net.session()
		if not Net.is_authority() and session:
			session.session_ended.connect(_on_session_ended)

func _ensure_game_state_manager() -> void:
	game_state_manager = get_node_or_null("GameStateManager") as GameStateManager
	if game_state_manager == null:
		game_state_manager = GameStateManager.new()
		game_state_manager.name = "GameStateManager"
		add_child(game_state_manager)

## Every hero in the start room, like every floor. clear_party() first, so the
## first hero registered (heroes[0]) starts selected; run levels carry over.
func _spawn_heroes() -> void:
	var ps := ManagerLocator.get_player_stats()
	if ps:
		ps.clear_party()
	var session := ManagerLocator.get_game_session()
	var ids: Array[String]
	if session and session.has_selection():
		ids = session.get_party_ids()
	else:  # no HeroSelectMenu pick (standalone floor, tests): saved hero + PartyConfig companions
		var save_mgr := ManagerLocator.get_save_manager()
		ids = party_config.get_party_ids(save_mgr.get_selected_character_id() if save_mgr else CharacterDatabase.get_default_id())
	# juego-22: a co-op party (1 hero per player with 3-4 players) is capped by resolve_party
	# (MAX_PARTY), not by the single-player party_size: players 3-4 got no hero.
	if not Net.is_online():
		ids.resize(mini(ids.size(), party_config.party_size))
	if session:  # + recruits, - heroes lost on earlier floors (heroes-9)
		ids = session.resolve_party(ids)
	var spawn_zone_id := room_manager.get_start_zone_id()
	for i in ids.size():
		spawn_hero(ids[i], spawn_zone_id)
	player = heroes[0]
	camera = player.get_node("Camera2D") as GameCamera
	var selection := ManagerLocator.get_selection_manager()
	if selection:
		selection.on_party_spawned(ids)
	camera.follow(_primary_hero())
	QuestLogger.info(QuestLogger.Category.GENERAL, "Main2d: spawned party %s at zone '%s'" % [ids, spawn_zone_id])


## Spawns one hero of the party at `zone_id`'s center (floor start, or a recruit
## freed from a Prisoner room). Registers it with PlayerStats, which adds its
## HUD portrait. Only heroes[0] keeps the Camera2D (it follows the selection).
func spawn_hero(hero_id: String, zone_id: String) -> Player:
	var data := CharacterDatabase.get_by_id(hero_id)
	if data == null:
		return null
	var index := heroes.size()
	var hero := PLAYER_SCENE.instantiate() as Player
	hero.name = "Player" if index == 0 else "Player%d" % (index + 1)
	hero.configure(data)
	hero.sprite_offset = party_config.sprite_offset(index, maxi(index + 1, 2))
	if index > 0:
		# ponytail: one camera, on heroes[0], following the selection. Downed heroes
		# stay in the tree, so heroes[0] is never freed mid-floor.
		hero.get_node("Camera2D").free()
	add_child(hero)
	hero.set_zone(zone_id, room_manager.get_center(zone_id), floor_layer)
	heroes.append(hero)
	return hero


## Prisoner room: the freed hero joins at once (portrait, F-key) and on every
## next floor (GameSession.recruited_ids).
func recruit_hero(hero_id: String, zone_id: String) -> Player:
	var session := ManagerLocator.get_game_session()
	if heroes.size() >= MAX_PARTY:
		return null
	var hero := spawn_hero(hero_id, zone_id)
	if hero and session:
		session.add_recruit(hero_id)
	if hero and loot_spawner:
		loot_spawner.watch_hero(hero)
	if hero and hazard_spawner:
		hazard_spawner.watch_hero(hero)
	if hero and player_action_controller:
		player_action_controller.refresh_zones()
	QuestLogger.info(QuestLogger.Category.GENERAL, "Main2d: recruited '%s' in '%s'." % [hero_id, zone_id])
	return hero


## The primary selected hero (SelectionManager); heroes[0] as a fallback.
func _primary_hero() -> Player:
	var selection := ManagerLocator.get_selection_manager()
	var id: String = selection.get_primary_id() if selection else ""
	for hero in heroes:
		if hero.stats.hero_id == id:
			return hero
	return heroes[0]


## Any selection change (click, portrait, F-keys, group, Tab): the primary hero
## takes the controller's highlight and the camera.
func _on_selection_changed(_selected_ids: Array[String]) -> void:
	var primary := _primary_hero()
	player_action_controller.set_player(primary)
	camera.follow(primary)

func _setup_door_turn_system() -> void:
	door_turn_system = DoorTurnSystem.new()
	door_turn_system.name = "DoorTurnSystem"
	add_child(door_turn_system)
	door_turn_system.room_revealed.connect(_on_room_revealed)

func _setup_room_manager() -> void:
	room_manager.setup(floor_layer, door_turn_system)
	map_layout = _build_map_layout()
	room_manager.build_from_map(map_layout)
	floor_manager.room_manager = room_manager
	# Art: tiles are drawn by the renderer; `Floor` stays as the hidden logical grid.
	tile_renderer = TILE_RENDERER_SCENE.instantiate() as MapTileRenderer
	tile_renderer.name = "MapTileRenderer"
	add_child(tile_renderer)
	tile_renderer.build(map_layout, room_manager.visual_config)
	room_manager.tile_renderer = tile_renderer
	room_manager.attach_flames()
	floor_layer.visible = false
	_apply_floor_theme()


## progresion-10: the floor's tint on the drawn map and the dark canvas.
func _apply_floor_theme() -> void:
	var theme := floor_manager.theme()
	if theme == null:
		return
	tile_renderer.modulate = theme.tint
	var dark := room_manager.get_node_or_null("DarkCanvas") as CanvasModulate
	if dark:
		dark.color = room_manager.visual_config.dark_canvas_color * theme.tint


func _build_map_layout() -> MapLayout:
	if force_fallback_layout or is_tutorial():
		return FALLBACK_LAYOUT
	var layout := MapGenerator.generate_floor(floor_manager.map_seed, floor_manager.config, floor_manager.floor_index)
	var problems := layout.validate()
	if not problems.is_empty():
		QuestLogger.error(QuestLogger.Category.MAP, "Main2d: generated map (seed %d) invalid, using fallback: %s" % [layout.map_seed, problems])
		return FALLBACK_LAYOUT
	return layout

func _setup_enemy_manager() -> void:
	enemy_manager = EnemyManager.new()
	enemy_manager.name = "EnemyManager"
	add_child(enemy_manager)
	enemy_manager.setup(room_manager, door_turn_system, floor_manager)

func _setup_floor_manager() -> void:
	floor_manager = FloorManager.new()
	floor_manager.name = "FloorManager"
	add_child(floor_manager)
	var orchestrator := ManagerLocator.get_main_orchestrator()
	if orchestrator:
		floor_manager.setup(orchestrator.current_floor, orchestrator.run_seed)
	else:
		floor_manager.setup(standalone_floor, randi())
	door_turn_system.room_revealed.connect(floor_manager.on_room_discovered)
	floor_manager.floor_completed.connect(_on_floor_completed)

func _setup_extraction_manager() -> void:
	extraction_manager = ExtractionManager.new()
	extraction_manager.name = "ExtractionManager"
	add_child(extraction_manager)
	extraction_manager.setup(room_manager, enemy_manager, floor_manager)
	extraction_manager.victory_declared.connect(floor_manager.complete_floor)

func _setup_exit_indicator() -> void:
	exit_indicator = ExitIndicator.new()
	exit_indicator.name = "ExitIndicator"
	add_child(exit_indicator)
	exit_indicator.setup(room_manager, door_turn_system, extraction_manager)


func _spawn_relic() -> void:
	relic = RELIC_SCENE.instantiate() as Relic
	relic.name = "Relic"
	relic.global_position = room_manager.get_center(room_manager.get_start_zone_id()) + RELIC_OFFSET
	relic.full_embers = floor_manager.config.relic_full_embers(floor_manager.floor_index) if floor_manager and floor_manager.config else relic.full_embers
	add_child(relic)
	relic.destroyed.connect(_on_player_died)  # same defeat as a dead hero

	relic_controller = RelicController.new()
	relic_controller.name = "RelicController"
	add_child(relic_controller)
	relic_controller.setup(relic, room_manager)

func _register_groups_and_doors() -> void:
	var start_group := room_manager.get_group_id(room_manager.get_start_zone_id())
	for group_id in room_manager.get_group_ids():
		door_turn_system.register_room(group_id, room_manager.get_group_cells(group_id), group_id == start_group)

	# One Door per corridor, at room_a's wall; opening it reveals the corridor's
	# group (room_b's group, or the loop corridor alone).
	for corridor in map_layout.corridors:
		var door := DOOR_SCENE.instantiate() as Door
		door.name = "Door_%s" % corridor.id
		door.door_id = corridor.id
		door.target_room_id = room_manager.get_group_id(corridor.id)
		door.from_zone_id = corridor.room_a
		door.cell = corridor.door_cell
		var room_a := map_layout.get_room(corridor.room_a)
		door.east_west = corridor.is_east_west(room_a)
		door.faces_east = room_a.pos.x < corridor.door_cell.x
		door.is_secret = corridor.is_secret
		doors_root.add_child(door)
		room_manager.register_door(door)

	# Room-type build slots (Workshop room: a second MAJOR slot).
	for room in map_layout.rooms:
		var rule := floor_manager.room_type_rule(room.get_room_type()) if floor_manager else null
		if rule and rule.extra_major_slots > 0:
			room_manager.get_zone_node(room.id).extra_major_slots = rule.extra_major_slots

	room_manager.refresh_visibility()
	room_manager.validate_graph()
	# The start room is lit for free (no embers paid → nothing to refund) and stays lit.
	room_manager.set_zone_lit(room_manager.get_start_zone_id(), true)
	room_manager.get_zone_node(room_manager.get_start_zone_id()).always_lit = true

func _on_room_revealed(group_id: String, _cells: Array[Vector2i]) -> void:
	room_manager.on_group_revealed(group_id)

	if player_action_controller:
		player_action_controller.refresh_zones()
	for zone_id in room_manager.get_group_zone_ids(group_id):
		if room_manager.get_room_type(zone_id) == RoomData.RoomType.ALTAR and not altars.has(zone_id):
			_spawn_altar(zone_id)
	_check_secret_rooms.call_deferred()  # after this discovery's own rewards/listeners


## progresion-10: Altar rooms get an AltarShrine on discovery.
func _spawn_altar(zone_id: String) -> AltarShrine:
	var rule := floor_manager.room_type_rule(RoomData.RoomType.ALTAR)
	var altar := AltarShrine.new()
	altar.name = "Altar_%s" % zone_id
	altar.setup(zone_id, rule.altar_hp_pct if rule else 0.3, rule.altar_min_rarity if rule else ItemData.Rarity.RARE, floor_manager.floor_index, floor_manager.map_seed)
	altar.position = room_manager.get_center(zone_id) + Vector2(0, -40)
	add_child(altar)
	altars[zone_id] = altar
	return altar


## progresion-10: a secret room opens by itself (no turn, no threat) once both
## rooms next to it are discovered — "two adjacent doors opened".
func _check_secret_rooms() -> void:
	for room in map_layout.rooms:
		if room.get_room_type() != RoomData.RoomType.SECRET or room_manager.is_zone_revealed(room.id):
			continue
		var ready := room.neighbors.size() >= 2
		for neighbor in room.neighbors:
			ready = ready and room_manager.is_zone_revealed(neighbor)
		if not ready:
			continue
		for corridor in map_layout.corridors:
			if corridor.is_secret and corridor.room_b == room.id:
				var group := room_manager.get_group_id(corridor.id)
				var door := room_manager.get_door_for_group(group)
				if door:
					door.disable_door()
				door_turn_system.reveal_room(group)
		room_manager.refresh_door_visibility()
		var hud := ManagerLocator.get_hud()
		if hud:
			hud.show_hint("¡Sala secreta!", "Al abrir las dos salas vecinas se reveló un pasaje oculto.", QuestPalette.GOLD_LIGHT)

func _setup_player_action_controller() -> void:
	if player_action_controller:
		player_action_controller.setup(_primary_hero(), floor_layer, room_manager, door_turn_system)

# ─────────────────────────────────────────────
# SIGNALS
# ─────────────────────────────────────────────
func _connect_signals() -> void:
	var player_stats := ManagerLocator.get_player_stats()
	if player_stats and not player_stats.player_died.is_connected(_on_hero_died):
		player_stats.player_died.connect(_on_hero_died)
	var selection := ManagerLocator.get_selection_manager()
	if selection and not selection.selection_changed.is_connected(_on_selection_changed):
		selection.selection_changed.connect(_on_selection_changed)

	death_overlay.retry_requested.connect(_reload_current_scene)
	death_overlay.exit_requested.connect(_go_to_main_menu)
	victory_overlay.next_floor_requested.connect(_go_to_next_floor)
	victory_overlay.return_requested.connect(_go_to_main_menu)
	victory_overlay.new_run_requested.connect(_reload_current_scene)

	if pause_menu:
		pause_menu.close()
		if not pause_menu.exit_requested.is_connected(_go_to_main_menu):
			pause_menu.exit_requested.connect(_go_to_main_menu)

	if game_state_manager and not game_state_manager.victory_entered.is_connected(_on_victory):
		game_state_manager.victory_entered.connect(_on_victory)

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not _is_dead:
		var can_toggle_pause := pause_menu != null \
			and (pause_menu.is_open or (game_state_manager and game_state_manager.is_active()))
		if can_toggle_pause:
			pause_menu.toggle()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("tactical_pause") and _is_gameplay_active():
		pause_controller.toggle()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("game_speed") and _is_gameplay_active():
		pause_controller.toggle_speed()
		get_viewport().set_input_as_handled()
	elif _is_gameplay_active() and hero_input.handle_key(event):
		get_viewport().set_input_as_handled()
	elif (event.is_action_pressed("hero_cycle_prev") or event.is_action_pressed("hero_cycle")) and _is_gameplay_active():
		# Consumed so Tab never also moves GUI focus (ui_focus_next). Prev first:
		# Shift+Tab also matches hero_cycle (Tab) with inexact matching.
		var player_stats := ManagerLocator.get_player_stats()
		if player_stats:
			player_stats.cycle_active_hero(-1 if event.is_action_pressed("hero_cycle_prev") else 1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("show_help") and _is_gameplay_active():
		var hud := ManagerLocator.get_hud()
		if hud:
			hud.toggle_controls_help()
		get_viewport().set_input_as_handled()

## Closes the run: stats + fallen heroes, records into the save slot. Returns
## {stats, new_records, records} for the end screen's RunSummary.
func finish_run(victory: bool) -> Dictionary:
	var session := ManagerLocator.get_game_session()
	var stats: Dictionary = session.run_stats.duplicate() if session else {}
	stats["victory"] = victory
	var fallen: Array[String] = []
	var player_stats := ManagerLocator.get_player_stats()
	var ids: Array[String] = session.lost_ids.duplicate() if session else []
	if player_stats:
		for id in player_stats.get_downed_ids():
			if not ids.has(id):
				ids.append(id)
	for id in ids:
		var data := CharacterDatabase.get_by_id(id)
		fallen.append(data.display_name if data else id)
	stats["heroes_fallen"] = fallen
	var save_mgr := ManagerLocator.get_save_manager()
	var tutorial := session != null and session.tutorial  # intro-tutorial-17: no records
	var new_records: Array[String] = []
	if save_mgr and not tutorial:
		new_records = save_mgr.record_run(stats)
		save_mgr.clear_run()  # guardado-19: a finished run (won or lost) can't be continued
	var records: Dictionary = save_mgr.get_records(str(stats.get("difficulty", "normal"))) if save_mgr and save_mgr.slot_loaded else {}
	var audio := ManagerLocator.get_audio()
	if audio:
		audio.stop_music()
		audio.play_sfx(&"victory" if victory else &"defeat")
	return {"stats": stats, "new_records": new_records, "records": records}


func _exit_tree() -> void:
	var vfx := get_tree().get_first_node_in_group("vfx_manager") if is_inside_tree() else null
	if vfx:
		vfx.clear()

func _is_gameplay_active() -> bool:
	return not _is_dead and (game_state_manager == null or game_state_manager.is_active())


func _is_victory() -> bool:
	return game_state_manager != null and game_state_manager.current_state == GameStateManager.State.VICTORY

# ─────────────────────────────────────────────
# GAME EVENTS
# ─────────────────────────────────────────────
## A hero fell (PlayerStats.player_died). Only when every hero is down is the run lost;
## a fallen Relic carrier leaves the Relic on the floor for another hero to pick up.
func _on_hero_died() -> void:
	if not Net.is_authority():
		return  # coop-12: the host decides drops and defeats (NetSync relays them)
	var survivors := false
	for hero in ManagerLocator.get_heroes():
		if hero.stats.is_alive():
			survivors = true
		elif hero.is_carrying_relic:
			hero.is_carrying_relic = false
			relic.drop_at(hero.current_zone_id, hero.global_position)
	if not survivors:
		_on_player_died()

## Defeat: every hero dead, or the Relic destroyed. coop-12: on a client only the
## host's "defeat" event (from_host) ends the run.
func _on_player_died(from_host: bool = false) -> void:
	if _is_dead or (not Net.is_authority() and not from_host) or _is_victory():
		return
	NetSync.broadcast("defeat", {})

	_is_dead = true

	if game_state_manager:
		game_state_manager.request_death()
	else:
		if pause_menu:
			pause_menu.close()
		get_tree().paused = true

	var result := finish_run(false)
	death_overlay.summary.fill(result["stats"], result["new_records"], result["records"])
	death_overlay.show_screen()

## coop-12: a client lost its host mid-run. The run ends here with its summary
## (records/bestiary stay local); only the main menu is offered.
func _on_session_ended(reason: String) -> void:
	if reason != "host_lost" or _is_dead or not is_inside_tree() or _is_victory():
		return  # on a victory screen the summary is already up and "Volver" still works
	_is_dead = true
	QuestLogger.warn(QuestLogger.Category.NETWORK, "Host lost: the run ends")
	if game_state_manager:
		game_state_manager.request_death()
	var result := finish_run(false)
	death_overlay.summary.fill(result["stats"], result["new_records"], result["records"])
	death_overlay.show_host_lost()
	death_overlay.show_screen()

func _on_victory() -> void:
	if pause_menu:
		pause_menu.close()
	if floor_manager.is_final_floor():
		var result := finish_run(true)
		victory_overlay.summary.fill(result["stats"], result["new_records"], result["records"])
		victory_overlay.summary.visible = true
	else:
		var audio := ManagerLocator.get_audio()
		if audio:
			audio.play_sfx(&"victory")

	victory_overlay.show_screen()

## Fires before victory_entered (ExtractionManager emits victory_declared
## before requesting the VICTORY state), so the overlay is ready when shown.
func _on_floor_completed(completed_floor: int) -> void:
	if is_tutorial():
		victory_overlay.set_tutorial_result()
		return
	victory_overlay.set_floor_result(completed_floor, not floor_manager.is_final_floor())


## intro-tutorial-17: the menu's Tutorial (GameSession.tutorial).
func is_tutorial() -> bool:
	var session := ManagerLocator.get_game_session()
	return session != null and session.tutorial

# ─────────────────────────────────────────────
# PAUSE / SCENE FLOW
# ─────────────────────────────────────────────
func _go_to_main_menu() -> void:
	var orchestrator := _get_orchestrator()
	if orchestrator:
		orchestrator.return_to_main_menu()

func _go_to_next_floor() -> void:
	if Net.is_online():  # coop-12: the host moves everyone
		if Net.is_authority():
			Net.session().advance_floor()
		return
	var orchestrator := _get_orchestrator()
	if orchestrator:
		orchestrator.advance_floor()

func _reload_current_scene() -> void:
	if Net.is_online():  # coop-12: a new run with a new seed for everyone
		if Net.is_authority():
			Net.session().restart_run()
		return
	var orchestrator := _get_orchestrator()
	if orchestrator:
		orchestrator.reload_gameplay()

func _get_orchestrator() -> Main:
	var orchestrator := ManagerLocator.get_main_orchestrator()
	if orchestrator == null:
		QuestLogger.error(QuestLogger.Category.UI, "Main2d: no Main orchestrator in group 'main_orchestrator' — run the project via scenes/Main.tscn (F5), not this scene standalone (F6).")
	return orchestrator
