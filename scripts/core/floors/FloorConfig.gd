extends Resource
class_name FloorConfig

## FloorConfig: per-floor difficulty scaling for a run. Floor indices are
## 1-based; floor 1 is always the unscaled baseline. All growth is linear in
## (floor_index - 1). Consumed by FloorManager — gameplay systems ask
## FloorManager, never this Resource directly.

@export_group("Run curve")
## progresion-10: per-floor identity + difficulty (theme, pool, multipliers, cap,
## raider ratio, boss, trap). When set it wins over the linear growth/arrays below,
## which stay as the fallback for configs without a curve.
@export var run_curve: RunCurve = preload("res://resources/floors/run_curve.tres")

@export_group("Progression")
## Floors in a run. Clearing this floor ends the run with the normal victory.
@export var max_floors: int = 5
## Embers granted when descending to a new floor (floor 2+).
@export var embers_bonus_on_descend: int = 10
## juego-26: Comida granted when descending to a new floor (from food_bonus_from_floor on).
@export var food_bonus_on_descend: int = 0
## juego-27: first floor that pays food_bonus_on_descend (2 = every descent).
@export var food_bonus_from_floor: int = 2
## balance-51: added on the last descent (floor max_floors).
@export var food_bonus_last_floor: int = 10
## juego-26: Comida granted when a floor boss dies (floors 3 and 5).
@export var boss_food_reward: int = 0

@export_group("Map")
## Rooms on floor 1 (MapGenerator room_count); grows per floor up to max.
## Session 7: 6 → 8 (max 12 → 14), bigger floors. Loops/room types never
## change the room count.
@export var base_room_count: int = 8
@export var rooms_per_floor: float = 1.0
@export var max_room_count: int = 14
## MapGenerator branch_chance: higher = more side branches/dead ends.
@export var base_branch_chance: float = 0.25
@export var branch_chance_per_floor: float = 0.1
## Session 11: loops (MapGenerator.add_loops) — extra corridors between rooms
## in adjacent slots the tree didn't join. Each of max_loops() quota slots rolls
## loop_chance(); a map without a valid pair just gets fewer/no loops.
@export var base_loop_chance: float = 0.5
@export var loop_chance_per_floor: float = 0.1
@export var base_max_loops: int = 1
## +X loop slots per floor (fractional, floored).
@export var max_loops_per_floor: float = 0.5
## progresion-10: chance of a secret room (MapGenerator.add_secret_room) per floor.
@export_range(0.0, 1.0) var secret_room_chance: float = 0.6

@export_group("Room types")
## One RoomTypeRule per special type (Rest/Loot/Elite), applied in order by
## MapGenerator.assign_room_types. Start/Exit are fixed by the workshop;
## every other room is Combat.
@export var room_types: Array[RoomTypeRule] = []

@export_group("Loot")
## Chance that a room WITHOUT a RoomTypeRule (plain Combat rooms) holds a chest.
@export_range(0.0, 1.0) var default_loot_chance: float = 0.08
## Chance of an item as the floor's completion reward (straight to the stash).
@export_range(0.0, 1.0) var floor_end_loot_chance: float = 1.0

@export_group("Doors")
## Threat roll and reward of every opened door (session bucle-7). Discovery embers
## lives here now (door_roll.embers_reward), tuned so a floor lights some rooms,
## not all (lighting costs RoomZone.get_light_cost(), base 10 and rising).
@export var door_roll: DoorRollConfig = preload("res://resources/floors/door_roll_config.tres")

@export_group("Light")
## Extra embers per room already lit (the free start room does not count).
@export var light_cost_step: int = 2

@export_group("Enemy scaling")
## +X enemy max HP per floor (0.25 = +25% each floor).
@export var enemy_hp_growth: float = 0.25
## +X enemy damage (hero contact + building attacks) per floor.
@export var enemy_damage_growth: float = 0.2

@export_group("Enemy pools")
## One EnemyPool per floor (index = floor - 1; floors past the end reuse the last).
@export var enemy_pools: Array[EnemyPool] = []

@export_group("Relic")
## reliquia-49: the Relic's life is the party's Brasas. Brasas that make it whole (cracks and bar).
## Index = floor - 1, past the end reuses the last: 20 on floor 1 (balance-51), what a run starts with.
@export var relic_full_embers_by_floor: PackedInt32Array = PackedInt32Array([20, 40])
## Brasas a hit takes per point of damage_vs_relic (after floor and type multipliers), at least 1
## (0 = always 1, the owner's pick in reliquia-50). No hit takes any during the extraction (Relic.take_damage).
@export var relic_embers_per_damage: float = 0.0
## Cap of Brasas per hit (0 = none).
@export var relic_max_embers_per_hit: int = 1
## Brasas in every chest.
@export var chest_embers: int = 4
## Speed of the hero carrying the Relic (0.85 = 15 % slower).
@export_range(0.1, 1.0) var carrier_speed_mult: float = 0.85

@export_group("Enemy cap")
## Max enemies alive at once, per floor (index = floor - 1, past the end reuses the last).
## Door invasions and extraction waves stop spawning at the cap.
@export var max_enemies_by_floor: PackedInt32Array = PackedInt32Array([6, 8, 10, 12, 14])

@export_group("Enemy roles")
## Share of spawns that are RAIDERS (go for the Relic); the rest are HUNTERS.
## Index = floor - 1, floors past the end reuse the last. Early floors: almost only hunters.
@export var raider_ratio_by_floor: PackedFloat32Array = PackedFloat32Array([0.05, 0.2, 0.35, 0.5, 0.6])
## A raider never spawns where it could reach the Relic sooner than this (seconds
## at its own speed); that spawn becomes a hunter. Time for the player to react.
@export var raider_min_arrival_sec: float = 4.0

@export_group("Wave scaling")
## Extraction waves (after the Relic is taken): stage 0 starts at pickup and the
## stage rises every extraction_stage_sec up to extraction_stage_count - 1, so the
## waves keep growing until the exit. Each wave = wave_base + floor(wave_growth * stage)
## enemies spread over dark rooms; the gap between waves is extraction_interval(floor)
## minus extraction_stage_interval_step per stage (never below min_extraction_spawn_interval).
@export var extraction_spawn_interval: float = 5.0
## Seconds shaved off the extraction wave timer per floor.
@export var extraction_interval_reduction_per_floor: float = 0.5
@export var min_extraction_spawn_interval: float = 2.0
@export var extraction_stage_sec: float = 20.0
@export var extraction_stage_count: int = 4
@export var extraction_stage_interval_step: float = 0.5
@export var extraction_wave_base: int = 1
@export var extraction_wave_growth: float = 1.0


## The floor's FloorTheme (null without a run_curve).
func theme(floor_index: int) -> FloorTheme:
	return run_curve.theme(floor_index) if run_curve else null


func enemy_hp_multiplier(floor_index: int) -> float:
	var t := theme(floor_index)
	return t.hp_mult if t else 1.0 + enemy_hp_growth * _steps(floor_index)


func enemy_damage_multiplier(floor_index: int) -> float:
	var t := theme(floor_index)
	return t.damage_mult if t else 1.0 + enemy_damage_growth * _steps(floor_index)


## Multiplier of the door threat chance on `floor_index` (1 without a curve).
func threat_multiplier(floor_index: int) -> float:
	var t := theme(floor_index)
	return t.threat_mult if t else 1.0


## The roster of `floor_index` (clamped to the configured pools); null if none.
func enemy_pool(floor_index: int) -> EnemyPool:
	var t := theme(floor_index)
	if t and t.enemy_pool:
		return t.enemy_pool
	if enemy_pools.is_empty():
		return null
	return enemy_pools[clampi(floor_index - 1, 0, enemy_pools.size() - 1)]


func raider_ratio(floor_index: int) -> float:
	var t := theme(floor_index)
	if t:
		return clampf(t.raider_ratio, 0.0, 1.0)
	if raider_ratio_by_floor.is_empty():
		return 0.0
	return clampf(raider_ratio_by_floor[clampi(floor_index - 1, 0, raider_ratio_by_floor.size() - 1)], 0.0, 1.0)


## Max enemies alive at once on `floor_index` (0 entries = no cap).
func max_enemies(floor_index: int) -> int:
	var t := theme(floor_index)
	if t:
		return t.max_enemies
	if max_enemies_by_floor.is_empty():
		return 1 << 30
	return max_enemies_by_floor[clampi(floor_index - 1, 0, max_enemies_by_floor.size() - 1)]


## Seconds between extraction waves on `floor_index` at the start (stage 0).
func extraction_interval(floor_index: int) -> float:
	return maxf(min_extraction_spawn_interval, extraction_spawn_interval - extraction_interval_reduction_per_floor * _steps(floor_index))


## Seconds between waves at extraction `stage` (shrinks per stage, floored).
func extraction_stage_interval(floor_index: int, stage: int) -> float:
	return maxf(min_extraction_spawn_interval, extraction_interval(floor_index) - extraction_stage_interval_step * stage)


## Enemies per extraction wave at `stage`.
func extraction_wave_size(stage: int) -> int:
	return maxi(1, extraction_wave_base + int(floor(extraction_wave_growth * stage)))


func room_count(floor_index: int) -> int:
	return mini(max_room_count, base_room_count + int(floor(rooms_per_floor * _steps(floor_index))))


func branch_chance(floor_index: int) -> float:
	return clampf(base_branch_chance + branch_chance_per_floor * _steps(floor_index), 0.0, 1.0)


func loop_chance(floor_index: int) -> float:
	return clampf(base_loop_chance + loop_chance_per_floor * _steps(floor_index), 0.0, 1.0)


func max_loops(floor_index: int) -> int:
	return maxi(0, base_max_loops + int(floor(max_loops_per_floor * _steps(floor_index))))


## The rule for `type`, or null (Combat/Start/Exit, or not configured).
func get_room_type_rule(type: RoomData.RoomType) -> RoomTypeRule:
	for rule in room_types:
		if rule and rule.type == type:
			return rule
	return null


## Chest chance of a room type: its rule's loot_chance, else default_loot_chance.
## Start and Exit rooms never hold one.
func loot_chance(type: RoomData.RoomType) -> float:
	if type == RoomData.RoomType.START or type == RoomData.RoomType.EXIT:
		return 0.0
	var rule := get_room_type_rule(type)
	return rule.loot_chance if rule else default_loot_chance


## Mean EnemyType.strength() of what spawns on `floor_index`: the pool's weights within each role, the roles by
## raider_ratio (a role the pool lacks = the whole pool). `by_role` false = the pool's weights alone (BalanceSim).
func mean_strength(floor_index: int, by_role: bool = true) -> float:
	var pool := enemy_pool(floor_index)
	if pool == null:
		return 0.0
	if not by_role:
		return pool.mean_strength()
	return lerpf(pool.mean_strength(EnemyType.Role.HUNTER), pool.mean_strength(EnemyType.Role.RAIDER), raider_ratio(floor_index))


## Embers a door that reveals a room pays (DoorRollConfig "Reward").
func discovery_embers(floor_index: int) -> int:
	return door_roll.embers_reward(floor_index)


func relic_full_embers(floor_index: int) -> int:
	return relic_full_embers_by_floor[clampi(floor_index - 1, 0, relic_full_embers_by_floor.size() - 1)]


## Comida paid on reaching `floor_index`, without the players' share (PlayerScaling.descent_food).
func descent_food(floor_index: int) -> int:
	if floor_index < 2 or floor_index < food_bonus_from_floor:
		return 0
	return food_bonus_on_descend + (food_bonus_last_floor if floor_index == max_floors else 0)


## Brasas a hit on the Relic takes (relic_embers_per_damage).
func relic_hit_cost(damage: int) -> int:
	var cost := maxi(1, roundi(damage * relic_embers_per_damage))
	return mini(cost, relic_max_embers_per_hit) if relic_max_embers_per_hit > 0 else cost


func _steps(floor_index: int) -> int:
	return maxi(floor_index - 1, 0)
