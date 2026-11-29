extends Node
class_name FloorManager

## FloorManager: per-floor facade over FloorConfig. Scene-instantiated per
## Main2d (group "floor_manager"), like EnemyManager/ExtractionManager — so it
## does NOT own the run's floor counter: that survives Main2d reloads on the
## Main orchestrator (Main.current_floor), which passes it in via setup().
## Systems read their scaled numbers from here; nothing else touches FloorConfig.

signal floor_completed(floor_index: int)

const DEFAULT_CONFIG: FloorConfig = preload("res://resources/floors/default_floor_config.tres")
## Discovery banner: above the room center (reward text floats at the center).
const BANNER_OFFSET := Vector2(0, -56)
const BANNER_INTENSITY := 1.5
const DESCRIPTION_OFFSET := Vector2(0, -32)
const DOOR_REWARD_OFFSET := Vector2(0, 28)

@export var config: FloorConfig = DEFAULT_CONFIG

var floor_index: int = 1
## Deterministic MapGenerator seed for this floor (run seed + floor index).
var map_seed: int = 0
## Set by Main2d; read by on_room_discovered (room types, loop groups).
## Null = no map info: every discovery pays plain embers (as before session 11).
var room_manager: RoomManager
var _completed: bool = false
## progresion-10: the run's difficulty (GameSession.difficulty), multiplied over the curve.
var difficulty: DifficultyLevel
## Types whose long hint was already shown this run (survives floors).
static var _seen_types: Dictionary = {}
## Rest rooms (heroes-9): game seconds accumulated towards the next heal tick,
## and whether "no Comida" was already said on this floor.
var _rest_clock: float = 0.0
var _rest_food_warned: bool = false


func _ready() -> void:
	add_to_group("floor_manager")


func setup(p_floor_index: int, run_seed: int = 0) -> void:
	floor_index = maxi(p_floor_index, 1)
	map_seed = hash([run_seed, floor_index])
	difficulty = resolve_difficulty()
	players = PlayerScaling.current_players()
	var session := ManagerLocator.get_game_session()
	if session:
		session.run_stats["floor_reached"] = maxi(int(session.run_stats.get("floor_reached", 1)), floor_index)
	if floor_index > 1 and config.embers_bonus_on_descend > 0:
		var resource_manager := ManagerLocator.get_resource_manager()
		if resource_manager:
			resource_manager.add_resource("embers", config.embers_bonus_on_descend)
	var food := descent_food()
	if food > 0:
		var resources := ManagerLocator.get_resource_manager()
		if resources:
			resources.add_resource("food", food)  # host only (add_resource); every peer shows the hint
		_announce_descent_food.call_deferred(food)  # the floor's HUD is added right after Main2d
	QuestLogger.info(QuestLogger.Category.MAP, "Floor %d/%d started (enemy HP x%.2f, dmg x%.2f)." % [floor_index, config.max_floors, enemy_hp_multiplier(), enemy_damage_multiplier()])


## Comida paid on reaching this floor: FloorConfig.food_bonus_on_descend (from food_bonus_from_floor)
## + PlayerScaling.descent_food for this run's players (juego-28). 0 on floor 1.
func descent_food() -> int:
	if floor_index < 2:
		return 0
	var food := scaling.food_on_descend(players)
	if floor_index >= config.food_bonus_from_floor:
		food += config.food_bonus_on_descend
	return food


## juego-28: the descent Comida used to raise the counter with no word.
func _announce_descent_food(food: int) -> void:
	var hud := ManagerLocator.get_hud()
	if hud:
		hud.show_local_hint("Provisiones", descent_food_text(floor_index, food), QuestPalette.GOLD_LIGHT)


static func descent_food_text(floor_number: int, food: int) -> String:
	return "Al bajar al piso %d: +%d Comida." % [floor_number, food]


## Called once when this floor's exit is reached (ExtractionManager.victory_declared).
func complete_floor() -> void:
	if _completed:
		return
	_completed = true
	QuestLogger.info(QuestLogger.Category.MAP, "Floor %d completed." % floor_index)
	_lose_downed_heroes()
	_grant_floor_end_loot()
	var session := ManagerLocator.get_game_session()
	if session:
		session.add_stat("floors_cleared")
	floor_completed.emit(floor_index)


## heroes-9: a hero still downed when the floor ends is lost for the rest of
## the run (GameSession.lost_ids: Main2d won't spawn it on the next floors).
func _lose_downed_heroes() -> void:
	var player_stats := ManagerLocator.get_player_stats()
	var session := ManagerLocator.get_game_session()
	if player_stats == null or session == null:
		return
	var hud := ManagerLocator.get_hud()
	for hero_id in player_stats.get_downed_ids():
		session.mark_lost(hero_id)
		var hero_stats := player_stats.get_hero_stats(hero_id)
		QuestLogger.info(QuestLogger.Category.GENERAL, "Hero '%s' lost (downed at floor end)." % hero_id)
		if hud:
			hud.show_hint("Héroe perdido", "%s quedó atrás: no estará en los próximos pisos." % hero_stats.character_name, QuestPalette.BLOOD_LIGHT)


## Rest rooms heal over time (RoomTypeRule.heal_per_tick), paying heal_food_per_tick Comida (0 = free, juego-42).
## Game time: frozen in the tactical pause and with the tree (Esc, end screens).
func _process(delta: float) -> void:
	var state := ManagerLocator.get_game_state_manager()
	if room_manager == null or (state and not state.is_active()) or not Net.is_authority():
		return
	_rest_clock += delta
	var tick := INF
	for rule in config.room_types:
		if rule.heal_per_tick > 0:
			tick = minf(tick, maxf(rule.heal_tick_sec, 0.05))
	if tick == INF or _rest_clock < tick:
		return
	_rest_clock -= tick
	rest_tick()


## One heal tick for every living wounded hero standing in a resting room
## (juego-42: not during the extraction, nor with a living enemy in that room).
## Returns the HP healed in total (tests).
func rest_tick() -> int:
	var extraction := ManagerLocator.get_extraction_manager()
	if extraction and extraction.current_phase == ExtractionManager.Phase.EXTRACTION:
		return 0
	var resources := ManagerLocator.get_resource_manager()
	var enemy_manager := ManagerLocator.get_enemy_manager()
	var foe_zones := {}
	if enemy_manager:
		for enemy in enemy_manager.get_enemies():
			if enemy.is_alive():
				foe_zones[enemy.current_zone_id] = true
	var healed := 0
	for hero in ManagerLocator.get_heroes():
		if not hero.stats.is_alive() or hero.stats.current_hp >= hero.stats.max_hp or foe_zones.has(hero.current_zone_id):
			continue
		var rule := config.get_room_type_rule(room_manager.get_room_type(hero.current_zone_id))
		if rule == null or rule.heal_per_tick <= 0:
			continue
		if rule.heal_food_per_tick > 0 and (resources == null or not resources.spend_resource("food", rule.heal_food_per_tick)):
			_warn_rest_food()
			continue
		var before := hero.stats.current_hp
		hero.stats.heal(rule.heal_per_tick)
		healed += hero.stats.current_hp - before
		var vfx := ManagerLocator.get_vfx_manager()
		if vfx:
			vfx.play(&"heal_glow", hero.global_position, Color(0.5, 1.0, 0.6))
	return healed


func _warn_rest_food() -> void:
	if _rest_food_warned:
		return
	_rest_food_warned = true
	var hud := ManagerLocator.get_hud()
	if hud:
		hud.show_hint("Descanso", "Sin Comida para descansar: la sala no cura.", QuestPalette.UI_TEXT_BLOCKED)


## Completion reward: an item straight into the party stash (the run keeps it on the next floor).
## Seeded like chests. A full stash says so instead of losing it silently.
func _grant_floor_end_loot() -> void:
	var inventory := ManagerLocator.get_party_inventory()
	if inventory == null:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([map_seed, "floor_end"])
	if rng.randf() >= config.floor_end_loot_chance:
		return
	var item := LootSpawner.roll_item(rng, floor_index)
	if item == null:
		return
	var hud := ManagerLocator.get_hud()
	if inventory.add_item(item):
		QuestLogger.info(QuestLogger.Category.MAP, "Floor reward: %s." % item.id)
		if hud:
			hud.show_hint("Botín del piso", item.rarity_label(), item.color())
	elif hud:
		hud.show_hint("Botín del piso perdido", "La mochila está llena: no cabe %s." % item.display_name, QuestPalette.UI_TEXT_BLOCKED)


## DoorTurnSystem.room_revealed listener: every discovered room pays embers,
## regardless of invasions. Amount scales per floor (FloorConfig "Discovery").
## Fires once per group, so room-type rewards/heals are one-time. A loop
## corridor group (group id = corridor zone id) discovers no room: nothing.
func on_room_discovered(room_id: String, _cells: Array[Vector2i]) -> void:
	var resource_manager := ManagerLocator.get_resource_manager()
	if resource_manager == null:
		return
	if not Net.is_authority():  # coop-12: rewards are the host's; a client only sees the banner
		if room_manager and room_manager.get_zone_kind(room_id) != "corridor":
			_show_room_banner(room_id)
		return
	_grant_door_bonus(room_id, resource_manager)
	if room_manager and room_manager.get_zone_kind(room_id) == "corridor":
		return
	var amount := config.discovery_embers(floor_index) + roundi(resource_manager.get_bonus(ResearchEntry.Effect.DISCOVERY_EMBERS))
	if amount > 0:
		resource_manager.add_resource("embers", amount)
		QuestLogger.info(QuestLogger.Category.MAP, "Discovered '%s': +%d embers." % [room_id, amount])
	_apply_hero_passives(resource_manager)
	if room_manager:
		_show_room_banner(room_id)
		_apply_room_type_discovery(room_id, resource_manager)


## {"key": resource, "amount": n}: the extra reward of opening group `group_id`.
func door_bonus(group_id: String) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([map_seed, "door_reward", group_id])
	return {"key": config.door_roll.roll_bonus_resource(floor_index, rng), "amount": config.door_roll.bonus_amount(floor_index)}


## Every door pays one random resource besides the embers (DoorRollConfig "Reward"),
## loop corridors included. Seeded per door so a floor replays the same.
func _grant_door_bonus(group_id: String, resource_manager: ResourceManager) -> void:
	var bonus := door_bonus(group_id)
	var key: String = bonus["key"]
	var amount: int = bonus["amount"]
	if key == "" or amount <= 0:
		return
	resource_manager.add_resource(key, amount)
	QuestLogger.info(QuestLogger.Category.MAP, "Door '%s': +%d %s." % [group_id, amount, key])
	if room_manager:
		FloatingTextManager.say(room_manager.get_center(group_id) + DOOR_REWARD_OFFSET, "+%d %s" % [amount, Building.RESOURCE_LABELS.get(key, key)], Color.WHITE)


## Living heroes' discovery passives (Mente Analítica: Saber, Paso Ligero: Brasas).
func _apply_hero_passives(resource_manager: ResourceManager) -> void:
	for hero in ManagerLocator.get_heroes():
		if hero.abilities == null or not hero.stats.is_alive():
			continue
		var bonus := hero.abilities.passive_discovery_bonus()
		for key in bonus:
			resource_manager.add_resource(key, int(bonus[key]))


static func reset_seen_types() -> void:
	_seen_types.clear()


## Brief floating name + one-line effect of a special room, once, when it is
## discovered (RoomTypeVisual.banner_text/description), above the reward text so
## they don't overlap. The first time a type shows up its long hint opens on the HUD.
func _show_room_banner(room_id: String) -> void:
	var type := room_manager.get_room_type(room_id)
	var visual := room_manager.visual_config.room_type_visual(type)
	if visual == null or visual.banner_text == "":
		return
	var center := room_manager.get_center(room_id)
	FloatingTextManager.say(center + BANNER_OFFSET, visual.banner_text, visual.color, true, BANNER_INTENSITY)
	if visual.description != "":
		FloatingTextManager.say(center + DESCRIPTION_OFFSET, visual.description, visual.color)
	var hud := ManagerLocator.get_hud()
	if visual.hint != "" and not _seen_types.has(type) and hud:
		_seen_types[type] = true
		hud.show_hint(visual.display_name, visual.hint, visual.color)


func _apply_room_type_discovery(room_id: String, resource_manager: ResourceManager) -> void:
	var type := room_manager.get_room_type(room_id)
	var rule := config.get_room_type_rule(type)
	if rule == null:
		return
	var visual := room_manager.visual_config.room_type_visual(type)
	var name_of_type := visual.display_name if visual else ""
	var reward := rule.reward_at(floor_index)
	if reward > 0 and rule.reward_resource != "":
		resource_manager.add_resource(rule.reward_resource, reward)
		FloatingTextManager.say(room_manager.get_center(room_id), "%s: +%d %s" % [name_of_type, reward, Building.RESOURCE_LABELS.get(rule.reward_resource, rule.reward_resource)], room_manager.visual_config.room_type_color(type))
		QuestLogger.info(QuestLogger.Category.MAP, "Room type reward in '%s': +%d %s." % [room_id, reward, rule.reward_resource])
	var player_stats := ManagerLocator.get_player_stats()
	if rule.heal_on_discovery > 0 and player_stats:
		for hero_stats in player_stats.get_all_stats():
			if hero_stats.is_alive():
				hero_stats.heal(rule.heal_on_discovery)
	var vfx := ManagerLocator.get_vfx_manager() if rule.heal_on_discovery > 0 else null
	if vfx:
		for hero in ManagerLocator.get_heroes():
			if hero.stats.is_alive():
				vfx.play(&"heal_glow", hero.global_position)


## RoomTypeRule for `type` on this run's config (null for Combat/Start/Exit).
func room_type_rule(type: RoomData.RoomType) -> RoomTypeRule:
	return config.get_room_type_rule(type)


## Weighted EnemyType from this floor's pool (null = no pool configured).
## `role` (EnemyType.Role, -1 = any) restricts it; no type of that role = any type.
func roll_enemy_type(role: int = -1, rng: RandomNumberGenerator = null) -> EnemyType:
	var pool := config.enemy_pool(floor_index)
	if pool == null:
		return null
	var type := pool.roll(rng, role) if role >= 0 else null
	return type if type else pool.roll(rng)


func raider_ratio() -> float:
	return config.raider_ratio(floor_index)


## Role of the next spawn: RAIDER with probability raider_ratio().
func roll_role(rng: RandomNumberGenerator = null) -> EnemyType.Role:
	var roll := rng.randf() if rng else randf()
	return EnemyType.Role.RAIDER if roll < raider_ratio() else EnemyType.Role.HUNTER


func is_final_floor() -> bool:
	return floor_index >= config.max_floors


## The difficulty picked for this run (GameSession.difficulty), Normal by default.
static func resolve_difficulty() -> DifficultyLevel:
	var session := ManagerLocator.get_game_session()
	var cfg := DifficultyConfig.get_default()
	return cfg.get_level(session.difficulty if session else "normal") if cfg else DifficultyLevel.new()


## This floor's FloorTheme (name, tint, music, boss, trap); null without a RunCurve.
func theme() -> FloorTheme:
	return config.theme(floor_index)


## calidad-13: enemy multipliers by human players (PlayerScaling), over the curve
## and the difficulty. `players` is fixed at setup (a drop mid-floor keeps it).
var scaling: PlayerScaling = PlayerScaling.get_default()
var players: int = 1


## `boss`: a boss skips the difficulty's multipliers when DifficultyLevel.scales_bosses is off.
func enemy_hp_multiplier(boss: bool = false) -> float:
	return config.enemy_hp_multiplier(floor_index) * (difficulty.hp_mult if difficulty.scales_bosses or not boss else 1.0) * scaling.hp(players)


func enemy_damage_multiplier(boss: bool = false) -> float:
	return config.enemy_damage_multiplier(floor_index) * (difficulty.damage_mult if difficulty.scales_bosses or not boss else 1.0) * scaling.damage(players)


## Threat chance / enemy count of a door opened as the `doors_opened`-th of this floor
## (DoorRollConfig x the floor's threat_mult x the difficulty's, capped at max_chance).
func threat_chance(doors_opened: int) -> float:
	var chance := config.door_roll.threat_chance(doors_opened, floor_index) * config.threat_multiplier(floor_index) * difficulty.threat_mult * scaling.threat(players)
	return clampf(chance, 0.0, config.door_roll.max_chance)


func threat_enemy_count(doors_opened: int) -> int:
	return scaled_wave(config.door_roll.enemy_count(doors_opened, floor_index))


## `count` grown for this run's players (PlayerScaling.wave_mult).
func scaled_wave(count: int) -> int:
	return scaling.wave(count, players)


func max_enemies() -> int:
	return config.max_enemies(floor_index) + difficulty.extra_max_enemies + scaling.extra_enemies(players)


## Brasas a hit of `damage` on the Relic takes (reliquia-49); a tougher Relic (difficulty, players) loses fewer.
func relic_hit_cost(damage: int) -> int:
	return config.relic_hit_cost(damage, difficulty.relic_hp_mult * scaling.relic_hp(players))


func carrier_speed_mult() -> float:
	return config.carrier_speed_mult


func extraction_interval() -> float:
	return config.extraction_interval(floor_index)
