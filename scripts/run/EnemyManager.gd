extends Node
class_name EnemyManager

## EnemyManager: spawns/tracks Enemy instances. Scene-instantiated per
## Main2d (per-run state), not an autoload — same reasoning as DoorTurnSystem.

const ENEMY_SCENE := preload("res://scenes/entities/Enemy.tscn")
## Used when there is no FloorManager / no pool (standalone scenes, tests).
const FALLBACK_TYPE: EnemyType = preload("res://resources/enemies/goblin.tres")

## Spots of _spawn_spot and the room (px) an enemy needs on them.
const SPAWN_SPOTS := 8
const SPAWN_GAP := 20.0

signal invasion_triggered(spawn_rooms: Array[RoomZone], enemy_count: int)
## Telegraph: enemies just spawned in these zones (source = "door" | "wave"). HUD
## text/sound and the minimap alert listen to this, not to invasion_triggered.
signal enemies_appeared(zone_ids: Array[String], count: int, source: String)
## Every spawned Enemy (the bestiary counts the first one as "seen").
signal enemy_spawned(enemy: Enemy)
## progresion-10: the floor's boss appeared in the exit room (HUD boss bar).
signal boss_spawned(boss: Enemy)

var room_manager: RoomManager
var door_turn_system: DoorTurnSystem
## Optional: null = floor-1 baseline (no scaling).
var floor_manager: FloorManager
var _enemies: Array[Enemy] = []
var _enemies_root: Node2D
var _spawn_count: int = 0
## The floor's boss (null until the exit room is discovered, or no boss / dead).
var boss: Enemy


func _ready() -> void:
	add_to_group("enemy_manager")
	_enemies_root = Node2D.new()
	_enemies_root.name = "Enemies"
	add_child(_enemies_root)
	invasion_triggered.connect(_on_invasion_triggered)
	enemy_spawned.connect(_on_enemy_spawned)


func _process(delta: float) -> void:
	if Net.is_authority():  # coop-12: clients take the host's clock from the snapshots
		Enemy.game_time_msec += delta * 1000.0


func setup(p_room_manager: RoomManager, p_door_turn_system: DoorTurnSystem = null, p_floor_manager: FloorManager = null) -> void:
	room_manager = p_room_manager
	door_turn_system = p_door_turn_system
	floor_manager = p_floor_manager
	if door_turn_system and not door_turn_system.turn_advanced.is_connected(_on_turn_advanced):
		door_turn_system.turn_advanced.connect(_on_turn_advanced)
	if door_turn_system and not door_turn_system.room_revealed.is_connected(_on_room_revealed):
		door_turn_system.room_revealed.connect(_on_room_revealed)


## progresion-10: the exit room's discovery wakes the floor's boss (FloorTheme.boss).
func _on_room_revealed(group_id: String, _cells: Array[Vector2i]) -> void:
	var theme := floor_manager.theme() if floor_manager else null
	if theme == null or theme.boss == null or boss != null:
		return
	for zone_id in room_manager.get_group_zone_ids(group_id):
		if room_manager.is_exit_room(zone_id):
			spawn_boss(zone_id, theme.boss)


## The boss ignores the enemy cap and never gets a room-type multiplier.
func spawn_boss(zone_id: String, type: EnemyType) -> Enemy:
	boss = _spawn_enemy(zone_id, room_manager.get_center(zone_id), type, true)
	if boss:
		boss_spawned.emit(boss)
		enemies_appeared.emit([zone_id] as Array[String], 1, "boss")
		QuestLogger.info(QuestLogger.Category.ENEMY, "Boss '%s' spawned in '%s'." % [type.id, zone_id])
	return boss


func is_boss_alive() -> bool:
	return is_instance_valid(boss) and boss.is_alive()


## Boss phase 2 (BossBrain): `count` enemies of `type` around `zone_id` (cap applies).
func spawn_minions(zone_id: String, type: EnemyType, count: int) -> int:
	var spawned := 0
	for i in count:
		if _spawn_enemy(zone_id, room_manager.get_center(zone_id), type) == null:
			break
		spawned += 1
	if spawned > 0:
		enemies_appeared.emit([zone_id] as Array[String], spawned, "summon")
	return spawned


## Dark rooms enemies may spawn in: RoomManager.get_dark_rooms() minus room
## types whose RoomTypeRule blocks spawns (Rest). Lit or not is the only
## light check, and it lives in get_dark_rooms().
func get_spawn_rooms() -> Array[RoomZone]:
	var rooms: Array[RoomZone] = []
	for room in room_manager.get_dark_rooms():
		if not _spawns_blocked(room.zone_id):
			rooms.append(room)
	return rooms


func _room_rule(zone_id: String) -> RoomTypeRule:
	return floor_manager.room_type_rule(room_manager.get_room_type(zone_id)) if floor_manager else null


func _spawns_blocked(zone_id: String) -> bool:
	var rule := _room_rule(zone_id)
	return rule != null and rule.blocks_spawns


## Door threat (DoorRollConfig): `current_turn` is the count of doors opened on this
## floor (the turn only moves when a door opens), so the chance grows door by door.
func _on_turn_advanced(current_turn: int) -> void:
	if room_manager == null or not Net.is_authority():
		return
	var dark_rooms: Array[RoomZone] = get_spawn_rooms()
	if dark_rooms.is_empty():
		return

	var door_roll := _door_roll()
	var spawn_chance: float = floor_manager.threat_chance(current_turn) if floor_manager else door_roll.threat_chance(current_turn, 1)
	var enemy_count: int = floor_manager.threat_enemy_count(current_turn) if floor_manager else door_roll.enemy_count(current_turn, 1)
	var roll: float = randf()
	if roll > spawn_chance:
		QuestLogger.info(QuestLogger.Category.ENEMY, "Turn %d: no invasion (chance %.1f%%, roll %.3f)." % [current_turn, spawn_chance * 100.0, roll])
		return

	dark_rooms.shuffle()
	var selected_spawns: Array[RoomZone] = []
	for i in range(mini(enemy_count, dark_rooms.size())):
		selected_spawns.append(dark_rooms[i])

	var names: Array[String] = []
	for room in selected_spawns:
		names.append(room.zone_id)
	QuestLogger.info(QuestLogger.Category.ENEMY, "Turn %d: INVASION (chance %.1f%%, roll %.3f, count %d, rooms %s)." % [current_turn, spawn_chance * 100.0, roll, enemy_count, names])
	invasion_triggered.emit(selected_spawns, enemy_count)


func _on_invasion_triggered(spawn_rooms: Array[RoomZone], enemy_count: int) -> void:
	_spawn_group(spawn_rooms, enemy_count, "door")


## Extraction wave: `count` enemies (plus the extras of _spawn_group), each in a random dark room (rooms
## may repeat); stops at the floor's cap. Returns how many spawned.
func spawn_wave(count: int) -> int:
	if room_manager == null:
		return 0
	return _spawn_group(get_spawn_rooms(), count, "wave")


## `count` enemies in random `rooms`, then (reliquia-50) extras while the group is weaker than
## DoorRollConfig.strength_budget x count x the floor's mean: one at a time, each in the room with the least
## strength, up to max_extra_per_room there and the floor's cap. Returns how many spawned.
func _spawn_group(rooms: Array[RoomZone], count: int, source: String) -> int:
	if rooms.is_empty():
		return 0
	var zones: Array[String] = []
	var spawned := 0
	var strength := 0.0
	for i in range(count):
		var room := rooms.pick_random() as RoomZone
		var enemy := _spawn_enemy(room.zone_id, _spawn_spot(room))
		if enemy == null:
			break
		spawned += 1
		strength += enemy.type.strength()
		if not zones.has(room.zone_id):
			zones.append(room.zone_id)
	if spawned == count and spawned > 0 and floor_manager:
		var roll := _door_roll()
		var budget := roll.strength_budget(floor_manager.floor_index) * count * floor_manager.config.mean_strength(floor_manager.floor_index)
		var max_extra := roll.max_extra_per_room(floor_manager.floor_index)
		var extras := {}
		while true:
			var open := rooms.filter(func(r: RoomZone) -> bool: return int(extras.get(r.zone_id, 0)) < max_extra)
			if open.is_empty():
				break
			var room: RoomZone = open[0]
			for r: RoomZone in open:
				if _room_strength(r.zone_id) < _room_strength(room.zone_id):
					room = r
			var type := _roll_type(room.zone_id)
			if strength + type.strength() > budget + 0.001 or _spawn_enemy(room.zone_id, _spawn_spot(room), type, false, true) == null:
				break
			extras[room.zone_id] = int(extras.get(room.zone_id, 0)) + 1
			spawned += 1
			strength += type.strength()
			if not zones.has(room.zone_id):
				zones.append(room.zone_id)
	if spawned > 0:
		enemies_appeared.emit(zones, spawned, source)
	return spawned


## A free place on the ring around the room's centre (heroes' ring radius): a group never stacks on one point.
func _spawn_spot(room: RoomZone) -> Vector2:
	var here := _enemies.filter(func(e: Variant) -> bool: return is_instance_valid(e) and e.current_zone_id == room.zone_id)
	var best := room.center_position
	for i in SPAWN_SPOTS:
		var spot := room.center_position + Vector2.from_angle(TAU * i / SPAWN_SPOTS) * Enemy.RING_RADIUS
		if here.all(func(e: Enemy) -> bool: return e.global_position.distance_to(spot) >= SPAWN_GAP):
			return spot
		best = spot
	return best


## Strength of the enemies standing in `zone_id` now.
func _room_strength(zone_id: String) -> float:
	return _enemies.reduce(func(acc: float, e: Variant) -> float:
		return acc + (e.type.strength() if is_instance_valid(e) and e.type and e.current_zone_id == zone_id else 0.0), 0.0)


## coop-12 (client): a puppet of a host enemy (no AI, no hitbox), keyed by `slot`.
func spawn_puppet(slot: int, type_id: String, zone_id: String, pos: Vector2, max_hp: int) -> Enemy:
	var type: EnemyType = null
	var bestiary := ManagerLocator.get_bestiary()
	if bestiary:
		type = bestiary.get_type(type_id)
	var enemy := ENEMY_SCENE.instantiate() as Enemy
	_enemies_root.add_child(enemy)
	enemy.setup(pos)
	enemy.slot = slot
	enemy.configure(Enemy.Variant.SWARM, zone_id, 1.0, 1.0, type if type else FALLBACK_TYPE)
	enemy.max_hp = max_hp
	enemy.current_hp = max_hp
	_enemies.append(enemy)
	var theme := floor_manager.theme() if floor_manager else null
	if theme and theme.boss and theme.boss.id == type_id:  # boss_spawned isn't relayed: the bar needs it
		boss = enemy
		boss_spawned.emit(enemy)
	return enemy


func get_enemies() -> Array[Enemy]:
	alive_count()
	return _enemies


## Enemies alive now (freed ones are pruned).
func alive_count() -> int:
	var alive: Array[Enemy] = []
	for enemy in _enemies:
		if is_instance_valid(enemy):
			alive.append(enemy)
	_enemies = alive
	return alive.size()


func _door_roll() -> DoorRollConfig:
	return floor_manager.config.door_roll if floor_manager else FloorManager.DEFAULT_CONFIG.door_roll


## Null when the floor's simultaneous cap is reached (`ignore_cap`: bosses).
## `forced_type` skips the role/pool roll (bosses, summons) and, unless `room_rule`, the room type's multipliers.
func _spawn_enemy(zone_id: String, world_position: Vector2, forced_type: EnemyType = null, ignore_cap: bool = false, room_rule: bool = false) -> Enemy:
	if not Net.is_authority():  # coop-12: a client mirrors the host, never mutates
		return null
	if floor_manager and not ignore_cap and alive_count() >= floor_manager.max_enemies():
		QuestLogger.debug(QuestLogger.Category.ENEMY, "Spawn refused: cap of %d enemies reached." % floor_manager.max_enemies())
		return null
	var enemy := ENEMY_SCENE.instantiate() as Enemy
	_enemies_root.add_child(enemy)
	enemy.setup(world_position)
	enemy.slot = _spawn_count
	_spawn_count += 1
	var type := forced_type if forced_type else _roll_type(zone_id)
	var is_boss := type != null and type.is_boss
	var hp_mult: float = floor_manager.enemy_hp_multiplier(is_boss) if floor_manager else 1.0
	var dmg_mult: float = floor_manager.enemy_damage_multiplier(is_boss) if floor_manager else 1.0
	var rule := _room_rule(zone_id) if forced_type == null or room_rule else null  # Elite rooms: tougher enemies
	if rule:
		hp_mult *= rule.enemy_hp_mult
		dmg_mult *= rule.enemy_damage_mult
	enemy.configure(Enemy.Variant.SWARM, zone_id, hp_mult, dmg_mult, type)
	enemy.died.connect(_on_enemy_died)
	_enemies.append(enemy)
	var vfx := ManagerLocator.get_vfx_manager()
	if vfx:  # host only (returned above on clients); VfxManager relays it
		vfx.play(&"enemy_spawn", enemy.global_position)
	enemy_spawned.emit(enemy)
	return enemy


## Role by the floor's ratio, then a type of that role. A raider that could
## reach the Relic sooner than raider_min_arrival_sec from here is swapped for a hunter.
func _roll_type(zone_id: String) -> EnemyType:
	if floor_manager == null:
		return FALLBACK_TYPE
	var role := floor_manager.roll_role()
	var type := floor_manager.roll_enemy_type(role)
	if type == null:
		return FALLBACK_TYPE
	if type.role == EnemyType.Role.RAIDER and raider_arrival_sec(zone_id, type) < floor_manager.config.raider_min_arrival_sec:
		type = floor_manager.roll_enemy_type(EnemyType.Role.HUNTER)
	return type if type else FALLBACK_TYPE


## Seconds a `type` raider spawned in `zone_id` needs to reach the Relic (INF = unreachable).
func raider_arrival_sec(zone_id: String, type: EnemyType) -> float:
	var relic := ManagerLocator.get_relic()
	if relic == null or room_manager == null:
		return INF
	var path := room_manager.find_zone_path(zone_id, relic.get_target_zone(room_manager))
	if path.is_empty():
		return INF
	var length := 0.0
	for i in range(1, path.size()):
		length += room_manager.get_center(path[i - 1]).distance_to(room_manager.get_center(path[i]))
	return length / (Enemy.resolved_speed(type) * type.speed_mult)


func spawn_enemies_in_room(group_id: String, count: int) -> void:
	if room_manager == null:
		return
	var room_zone_id := room_manager.get_room_zone_id_in_group(group_id)
	if room_zone_id == "" or _spawns_blocked(room_zone_id):
		return

	for i in range(count):
		_spawn_enemy(room_zone_id, room_manager.get_center(room_zone_id))

	QuestLogger.debug(QuestLogger.Category.ENEMY, "Spawned %d enemies in room '%s'." % [count, room_zone_id])


func _floor_index() -> int:
	return floor_manager.floor_index if floor_manager else 1


func _on_enemy_spawned(enemy: Enemy) -> void:
	var bestiary := ManagerLocator.get_bestiary()
	if bestiary and enemy.type:
		bestiary.register_seen(enemy.type, _floor_index())


## `died` is only emitted for deaths by damage (hero or defense): those are kills.
func _on_enemy_died(enemy: Enemy) -> void:
	_enemies.erase(enemy)
	var bestiary := ManagerLocator.get_bestiary()
	if bestiary and enemy.killed_by_damage and enemy.type:
		bestiary.register_kill(enemy.type, _floor_index())
	var session := ManagerLocator.get_game_session()
	if session and enemy.killed_by_damage:
		session.add_stat("kills")
	if enemy == boss:
		_on_boss_defeated()


## The exit is free: a Relic carrier already waiting there wins at once.
func _on_boss_defeated() -> void:
	var reward := floor_manager.config.boss_food_reward if floor_manager else 0
	var resources := ManagerLocator.get_resource_manager()
	if reward > 0 and resources:
		resources.add_resource("food", reward)  # host only (add_resource ignores clients)
	var hud := ManagerLocator.get_hud()
	if hud:
		var food := " +%d Comida." % reward if reward > 0 else ""
		hud.show_hint("¡Jefe derrotado!", "%s cayó. La salida está libre.%s" % [boss.type.display_name, food], QuestPalette.GOLD_LIGHT)
	var extraction := ManagerLocator.get_extraction_manager()
	for hero in ManagerLocator.get_heroes():
		if extraction and hero.is_carrying_relic and hero.stats.is_alive() and room_manager.is_exit_room(hero.current_zone_id):
			extraction.declare_victory()
			return
