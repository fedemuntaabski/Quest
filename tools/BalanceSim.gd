extends RefCounted
class_name BalanceSim

## BalanceSim: pure-math duel / wave / Relic model over the real data (.tres
## heroes, EnemyTypes, FloorConfig, UpgradeConfig) and the real formulas
## (Enemy.resolved_*, FloorConfig multipliers, UpgradeConfig curves). No scene,
## no randomness: tools/balance_sim.gd exports it as CSV, tests/test_balance.gd
## asserts the targets on it. Model (documented in docs/BALANCE.md):
##  - heroes-9: the hero hits ONE enemy (the nearest) each `interval` (free-running
##    Timer: the first tick lands uniformly within one interval, so the first enemy
##    is exposed for (hits - 0.5) * interval on average, each next one `hits *
##    interval` longer); enemies hit on contact every CONTACT_HIT_INTERVAL. A RANGED
##    hero (Mage) shoots while the wave walks in: every enemy's exposure shrinks by
##    the approach time (range - CONTACT_PX) / speed. Damage taken is the
##    expectation (no rounding to whole ticks);
##  - an encounter = the floor's invasion wave at turn WAVE_TURN, all arriving at
##    once, split over the starting party (PARTY_SIZE heroes in the room: each
##    hero faces wave / PARTY_SIZE enemies on average, a fraction weighting the last);
##  - hero level on floor f = f - 1 (one level-up bought per floor).

const HERO_IDS: Array[String] = ["warrior", "mage", "rogue", "tank", "ranger", "cleric"]
const FLOORS := 5
const WAVE_TURN := 5
const LAYOUT_SEEDS := 30
const FLOOR_CONFIG_PATH := "res://resources/floors/default_floor_config.tres"
const UPGRADE_CONFIG_PATH := "res://resources/upgrades/run_upgrade_config.tres"
## Sapper/raider hit-the-Relic timer (Enemy.attack_speed default).
const RELIC_TICK_SEC := 1.0
## ResourceManager.reset_resources() default embers at the start of a run.
const RESET_EMBERS := 20
## Distance (px) at which an enemy's contact hitbox reaches a hero (radius ~24 + reach).
const CONTACT_PX := 40.0
## progresion-10: difficulty applied over the run curve by enemy_stats (null = Normal).
## Set by difficulty_rows() while it runs; every other table stays on Normal.
static var difficulty: DifficultyLevel
## calidad-13: human players (1-4) applied by enemy_stats / encounter_loss through
## PlayerScaling; 1 = every table except scaling_rows().
static var players: int = 1
## Heroes in the party per player count (NetSession.heroes_per_player: 2 alone, 1 each in co-op).
const PARTY_BY_PLAYERS := [2, 2, 3, 4]
## Party used for the boss time-to-kill (the two heroes picked by default).
const BOSS_PARTY: Array[String] = ["warrior", "mage"]


static func floor_config() -> FloorConfig:
	return load(FLOOR_CONFIG_PATH) as FloorConfig


static func upgrade_config() -> UpgradeConfig:
	return load(UPGRADE_CONFIG_PATH) as UpgradeConfig


static func hero_data(hero_id: String) -> CharacterData:
	return load("res://resources/characters/%s.tres" % hero_id) as CharacterData


## What PlayerStats applies: base + per-level bonuses (+ passives, see passive_*).
## `mods` = summed item modifiers (PartyInventory.get_equipment_bonus; juego-25), applied like
## PlayerStats._apply_run_attack: after the level curve, HP capped at StatBalance.PLAYER_MAX_HP.
static func hero_stats(hero_id: String, level: int, mods: Dictionary = {}) -> Dictionary:
	var data := hero_data(hero_id)
	var up := data.upgrade_override if data.upgrade_override else upgrade_config()  # PlayerStats._config_for
	var damage := up.damage_at(data.attack_damage, level)
	var interval := up.interval_at(data.attack_interval, level)
	var hp := data.base_hp + up.hp_per_level * level
	if not mods.is_empty():
		damage += int(mods.get("attack_damage", 0))
		interval = maxf(up.min_attack_interval, interval + float(mods.get("attack_interval", 0.0)))
		hp = mini(hp + int(mods.get("hp", 0)), StatBalance.PLAYER_MAX_HP)
	var reduction := damage_reduction_pct(data)
	var dps := damage / interval
	var ehp := hp / maxf(1.0 - reduction, 0.01)
	var active := data.active
	var active_dps := dps
	var active_ehp := ehp
	if active:
		var uptime := minf(active.duration / maxf(active.cooldown, 0.001), 1.0)
		match active.effect:
			AbilityData.Effect.TEAM_ATTACK_BUFF:
				active_dps = dps * (1.0 + active.value * uptime)
			AbilityData.Effect.BURST_STRIKE:
				active_dps = dps + damage * active.value / active.cooldown
			AbilityData.Effect.TEAM_SHIELD:
				active_ehp = ehp / (1.0 - active.value * uptime)
	return {
		"hero": hero_id, "level": level, "hp": hp, "damage": damage, "interval": interval,
		"dps": dps, "range": data.attack_range + float(mods.get("attack_range", 0.0)), "armor": int(mods.get("armor", 0)),
		"ranged": data.attack_style == CharacterData.AttackStyle.RANGED,
		"speed": MoveAction.DEFAULT_SPEED_PX * data.move_speed_mult,
		"reduction_pct": reduction,
		"ehp": ehp,
		"active_dps": active_dps, "active_ehp": active_ehp,
	}


## Always-on passive reduction (Piel de Hierro). Position-dependent ones
## (Muro Viviente, only near the Relic) are not counted: conservative.
static func damage_reduction_pct(data: CharacterData) -> float:
	if data.passive and data.passive.effect == AbilityData.Effect.DAMAGE_REDUCTION_PCT:
		return data.passive.value
	return 0.0


## juego-24: effective-HP multiplier of `armor` flat armor on floor `f` (pool-weighted contact
## hits, each minus the armor, at least 1). Ignores the order with percentage reductions.
static func armor_ehp_mult(armor: int, f: int) -> float:
	var pool := floor_config().enemy_pool(f)
	var raw := 0.0
	var kept := 0.0
	for i in pool.types.size():
		var e := enemy_stats(pool.types[i], f)
		var hit := int(e["shot"]) if pool.types[i].special == EnemyType.Special.RANGED else int(e["contact"])  # personajes-46
		raw += pool.weight_of(i) * hit
		kept += pool.weight_of(i) * maxi(1, hit - armor)
	return raw / maxf(kept, 0.001)


## Enemy numbers after floor + type multipliers, exactly as Enemy.configure() applies them.
static func enemy_stats(type: EnemyType, floor_index: int) -> Dictionary:
	var cfg := floor_config()
	var scaling := PlayerScaling.get_default()
	var diff := difficulty != null and (difficulty.scales_bosses or not type.is_boss)  # FloorManager.enemy_hp_multiplier(boss)
	var hp_mult := cfg.enemy_hp_multiplier(floor_index) * type.hp_mult * (difficulty.hp_mult if diff else 1.0) * scaling.hp(players)
	var dmg_mult := cfg.enemy_damage_multiplier(floor_index) * type.damage_mult * (difficulty.damage_mult if diff else 1.0) * scaling.damage(players)
	return {
		"enemy": type.id, "floor": floor_index, "role": "raider" if type.role == EnemyType.Role.RAIDER else "hunter",
		"hp": maxi(1, roundi(Enemy.resolved_hp(type) * hp_mult)),
		"contact": maxi(1, roundi(Enemy.resolved_contact_damage(type) * dmg_mult)),
		"relic": maxi(1, roundi(type.damage_vs_relic * dmg_mult)) if type.damage_vs_relic > 0 else 0,
		"building": maxi(1, roundi(Enemy.resolved_building_damage(type) * dmg_mult)),
		"shot": maxi(1, roundi(type.shot_damage * dmg_mult)) if type.special == EnemyType.Special.RANGED else 0,
		"speed": Enemy.resolved_speed(type) * type.speed_mult,
	}


static func pool_types(floor_index: int) -> Array[EnemyType]:
	var pool := floor_config().enemy_pool(floor_index)
	return pool.types if pool else ([] as Array[EnemyType])


static func wave_size(floor_index: int) -> int:
	return floor_config().door_roll.enemy_count(WAVE_TURN, floor_index)


## Hero (level) vs one enemy of `floor_index`: hits/time to kill it, time to be killed by it.
static func duel(hero_id: String, level: int, type: EnemyType, floor_index: int, mods: Dictionary = {}) -> Dictionary:
	var hero := hero_stats(hero_id, level, mods)
	var enemy := enemy_stats(type, floor_index)
	var hits := ceili(float(enemy["hp"]) / float(hero["damage"]))
	var ttk_enemy := hits * float(hero["interval"])
	var hit := maxi(1, roundi(int(enemy["contact"]) * (1.0 - float(hero["reduction_pct"]))) - int(hero["armor"]))  # HeroAbilities.incoming_damage
	var ttk_hero := ceili(float(hero["hp"]) / float(hit)) * Enemy.CONTACT_HIT_INTERVAL
	var hit_taken := float(hit)
	if type.special == EnemyType.Special.RANGED:  # personajes-46: its shots instead of contact, from out of reach
		var shot := maxi(1, roundi(int(enemy["shot"]) * (1.0 - float(hero["reduction_pct"]))) - int(hero["armor"]))
		hit_taken = shot * Enemy.CONTACT_HIT_INTERVAL / maxf(type.shot_interval, 0.1)
	var exposure := (hits - 0.5) * float(hero["interval"])
	return {
		"hero": hero_id, "level": level, "enemy": type.id, "floor": floor_index,
		"enemy_hp": enemy["hp"], "hero_dmg": hero["damage"], "hits_to_kill": hits,
		"ttk_enemy_s": ttk_enemy, "ttk_hero_s": ttk_hero,
		"enemy_dps": float(hit) / Enemy.CONTACT_HIT_INTERVAL, "hero_dps": hero["dps"],
		"exposure_s": exposure,
		"hp_lost": hit_taken * exposure / Enemy.CONTACT_HIT_INTERVAL,
		"hit_taken": hit_taken,
	}


## Fraction of the hero's max HP lost to its share of the wave, killed one by one
## (single target): enemy i stays (hits - 0.5 + (i - 1) * hits) * interval, minus the
## approach a ranged hero shoots through.
static func encounter_loss(hero_id: String, level: int, type: EnemyType, floor_index: int) -> float:
	var d := duel(hero_id, level, type, floor_index)
	var hero := hero_stats(hero_id, level)
	var enemy := enemy_stats(type, floor_index)
	var approach := _approach(hero_id, hero, type, float(enemy["speed"]))
	var per_kill := int(d["hits_to_kill"]) * float(hero["interval"])
	var share := float(PlayerScaling.get_default().wave(wave_size(floor_index), players)) / party_size()
	var exposure := 0.0
	for i in ceili(share):
		var weight := minf(share - i, 1.0)
		exposure += weight * maxf(float(d["exposure_s"]) + i * per_kill - approach, 0.0)
	return float(d["hit_taken"]) * exposure / Enemy.CONTACT_HIT_INTERVAL / float(hero["hp"])


## Seconds a ranged hero shoots before the enemy reaches contact (0 for melee).
static func approach_sec(hero: Dictionary, enemy_speed: float) -> float:
	if not hero.get("ranged", false):
		return 0.0
	return maxf(float(hero["range"]) - CONTACT_PX, 0.0) / maxf(enemy_speed, 1.0)


## personajes-46: approach_sec, but a ranged enemy shoots from beyond the hero's reach (no free
## approach) and a SNARE active (Red de Caza) slows the walk-in for its uptime (Enemy.slow_factor()).
static func _approach(hero_id: String, hero: Dictionary, type: EnemyType, enemy_speed: float) -> float:
	if type.special == EnemyType.Special.RANGED:
		return 0.0
	var active := hero_data(hero_id).active
	if active and active.effect == AbilityData.Effect.SNARE:
		var uptime := minf(active.duration / maxf(active.cooldown, 0.001), 1.0)
		enemy_speed *= 1.0 - (1.0 - Enemy.slow_factor()) * uptime
	return approach_sec(hero, enemy_speed)


## Weighted mean of encounter_loss over the floor's pool.
static func pool_encounter_loss(hero_id: String, level: int, floor_index: int) -> float:
	var pool := floor_config().enemy_pool(floor_index)
	if pool == null:
		return 0.0
	var total := 0.0
	var loss := 0.0
	for i in pool.types.size():
		var w := pool.weight_of(i)
		total += w
		loss += w * encounter_loss(hero_id, level, pool.types[i], floor_index)
	return loss / maxf(total, 0.001)


static func encounter_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for hero_id in HERO_IDS:
		for f in range(1, FLOORS + 1):
			rows.append({
				"hero": hero_id, "floor": f, "level": f - 1, "wave": wave_size(f),
				"hp": hero_stats(hero_id, f - 1)["hp"],
				"loss_pct": snappedf(pool_encounter_loss(hero_id, f - 1, f) * 100.0, 0.1),
			})
	return rows


## heroes-9 roles per floor (level = floor - 1), weighted over the floor's pool:
## ttk_s = mean seconds to kill one enemy (single target); ttd_1_s / ttd_3_s =
## seconds to fall to 1 / 3 enemies hitting at once (their hits already reduced by
## the always-on passive, duel()["enemy_dps"]);
## dps, hp, speed (px/s). The Tank must outlast everyone and kill slowest; the
## Rogue must be the most fragile, the fastest and hit hardest per second.
static func hero_matchup_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for f in range(1, FLOORS + 1):
		var pool := floor_config().enemy_pool(f)
		for hero_id in HERO_IDS:
			var hero := hero_stats(hero_id, f - 1)
			var ttk := 0.0
			var enemy_dps := 0.0
			var total := 0.0
			for i in pool.types.size():
				var w := pool.weight_of(i)
				var d := duel(hero_id, f - 1, pool.types[i], f)
				ttk += w * float(d["ttk_enemy_s"])
				enemy_dps += w * float(d["enemy_dps"])
				total += w
			ttk /= maxf(total, 0.001)
			enemy_dps /= maxf(total, 0.001)
			rows.append({
				"hero": hero_id, "floor": f, "level": f - 1, "hp": hero["hp"],
				"dps": snappedf(float(hero["dps"]), 0.01),
				"ttk_s": snappedf(ttk, 0.01),
				"ttd_1_s": snappedf(float(hero["hp"]) / maxf(enemy_dps, 0.001), 0.1),
				"ttd_3_s": snappedf(float(hero["hp"]) / maxf(enemy_dps * 3.0, 0.001), 0.1),
				"speed": hero["speed"],
				"ranged": hero["ranged"],
			})
	return rows


static func duel_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for f in range(1, FLOORS + 1):
		for type in pool_types(f):
			for hero_id in HERO_IDS:
				var d := duel(hero_id, f - 1, type, f)
				for key in ["ttk_enemy_s", "ttk_hero_s", "enemy_dps", "hero_dps", "exposure_s", "hp_lost"]:
					d[key] = snappedf(float(d[key]), 0.01)
				rows.append(d)
	return rows


static func hero_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for hero_id in HERO_IDS:
		for level in [0, 5]:
			var s := hero_stats(hero_id, level)
			for key in ["dps", "ehp", "active_dps", "active_ehp"]:
				s[key] = snappedf(float(s[key]), 0.01)
			rows.append(s)
	return rows


## Centers (px) are the room rect centers; a path = the chain of entry corridors
## up to the start room (a tree, so it is the only way for a raider).
static func _arrival_lengths(layout: MapLayout) -> Array[float]:
	var lengths: Array[float] = []
	var cell := float(ArtConfig.CELL_PX)
	for room in layout.rooms:
		if room.is_start:
			continue
		var length := 0.0
		var current := room
		while current != null and not current.is_start:
			var entry := layout.get_entry_corridor(current.id)
			var parent := layout.get_room(entry.room_a) if entry else null
			if parent == null:
				length = INF
				break
			length += (Vector2(current.pos) + Vector2(current.size) / 2.0).distance_to(Vector2(parent.pos) + Vector2(parent.size) / 2.0) * cell
			current = parent
		lengths.append(length)
	return lengths


## Per raider type in the floor's pool: seconds to reach the Relic from the nearest
## spawnable room (>= raider_min_arrival_sec, the spawn gate) and mean over rooms,
## then seconds to destroy it with 1 and 3 raiders.
static func relic_rows() -> Array[Dictionary]:
	var cfg := floor_config()
	var rows: Array[Dictionary] = []
	for f in range(1, FLOORS + 1):
		var layouts: Array[MapLayout] = []
		for s in range(1, LAYOUT_SEEDS + 1):
			layouts.append(MapGenerator.generate_floor(s, cfg, f))
		for type in pool_types(f):
			if type.role != EnemyType.Role.RAIDER:
				continue
			var e := enemy_stats(type, f)
			var arrivals: Array[float] = []
			for layout in layouts:
				for length in _arrival_lengths(layout):
					var sec := length / float(e["speed"])
					if sec >= cfg.raider_min_arrival_sec and sec < INF:
						arrivals.append(sec)
			arrivals.sort()
			var mean := 0.0
			for a in arrivals:
				mean += a
			rows.append({
				"floor": f, "enemy": type.id, "relic_embers": cfg.relic_full_embers(f), "embers_per_hit": cfg.relic_hit_cost(int(e["relic"])),
				"arrival_min_s": snappedf(arrivals[0], 0.1) if not arrivals.is_empty() else -1.0,
				"arrival_mean_s": snappedf(mean / arrivals.size(), 0.1) if not arrivals.is_empty() else -1.0,
				"destroy_1_s": destroy_sec(cfg.relic_full_embers(f), cfg.relic_hit_cost(int(e["relic"])), 1),
				"destroy_3_s": destroy_sec(cfg.relic_full_embers(f), cfg.relic_hit_cost(int(e["relic"])), 3),
			})
	return rows


## Tower breakers (TargetProfile "tower_breaker") vs one defense, 1v1: the defense
## shoots every fire_rate from the moment the enemy is in range, the breaker hits
## every RELIC_TICK_SEC (Enemy.attack_speed). `defense_hp_lost_pct` = share of the
## defense's HP gone by the time the defense has killed it (100 = the defense dies first).
static func tower_rows() -> Array[Dictionary]:
	var defense: Dictionary = Building.CATALOG[Building.BuildingType.BALLESTA]
	var rows: Array[Dictionary] = []
	for f in range(1, FLOORS + 1):
		for type in pool_types(f):
			if type.get_target_profile().id != &"tower_breaker":
				continue
			var e := enemy_stats(type, f)
			var defense_ttk := ceili(float(e["hp"]) / float(defense["damage"])) * float(defense["fire_rate"])
			var destroy := ceili(float(defense["hp"]) / float(e["building"])) * RELIC_TICK_SEC
			rows.append({
				"floor": f, "enemy": type.id, "enemy_hp": e["hp"], "building_dmg_per_s": e["building"],
				"defense_kills_enemy_s": defense_ttk, "enemy_destroys_defense_s": destroy,
				"defense_hp_lost_pct": snappedf(minf(100.0, 100.0 * defense_ttk / destroy), 0.1),
			})
	return rows


static func destroy_sec(relic_hp: int, dmg_per_tick: int, raiders: int) -> float:
	if dmg_per_tick <= 0:
		return INF
	return ceili(float(relic_hp) / float(dmg_per_tick * raiders)) * RELIC_TICK_SEC


## Door loop (session bucle-7): per floor, opening every room once (rooms - 1 doors).
## chance_* = DoorRollConfig.threat_chance at the 1st / 5th / last door; threats and enemies
## are expectations (enemies capped by FloorConfig.max_enemies per wave, not over time);
## embers/bonus = what the doors pay; lit_rooms = rooms the starting embers + the doors' embers
## can light with the growing cost (RoomZone.LIGHT_COST + light_cost_step per lit room).
static func door_rows() -> Array[Dictionary]:
	var config := floor_config()
	var roll := config.door_roll
	var rows: Array[Dictionary] = []
	for f in range(1, FLOORS + 1):
		var doors := config.room_count(f) - 1
		var threats := 0.0
		var enemies := 0.0
		for n in range(1, doors + 1):
			var chance := roll.threat_chance(n, f)
			threats += chance
			enemies += chance * minf(roll.enemy_count(n, f), config.max_enemies(f))
		var embers := roll.embers_reward(f) * doors
		var budget := RESET_EMBERS + embers
		var lit := 0
		var spent := 0
		while spent + RoomZone.LIGHT_COST + config.light_cost_step * lit <= budget:
			spent += RoomZone.LIGHT_COST + config.light_cost_step * lit
			lit += 1
		rows.append({
			"floor": f, "rooms": doors + 1,
			"chance_door1": snappedf(roll.threat_chance(1, f), 0.01),
			"chance_door5": snappedf(roll.threat_chance(5, f), 0.01),
			"chance_last": snappedf(roll.threat_chance(doors, f), 0.01),
			"threats": snappedf(threats, 0.1), "enemies": snappedf(enemies, 0.1),
			"cap": config.max_enemies(f), "embers": embers, "bonus_each": roll.bonus_amount(f),
			"bonus_total": roll.bonus_amount(f) * doors, "lit_rooms": lit,
		})
	return rows


## Extraction waves per floor and stage: wave size, gap between waves and the spawn rate it implies.
static func extraction_rows() -> Array[Dictionary]:
	var config := floor_config()
	var rows: Array[Dictionary] = []
	for f in range(1, FLOORS + 1):
		for stage in config.extraction_stage_count:
			var size := config.extraction_wave_size(stage)
			var gap := config.extraction_stage_interval(f, stage)
			rows.append({
				"floor": f, "stage": stage, "wave": size, "gap_sec": snappedf(gap, 0.1),
				"enemies_per_min": snappedf(size * 60.0 / gap, 0.1), "cap": config.max_enemies(f),
			})
	return rows


const BUILDING_YIELD := 3
## ResourceManager.reset_resources() defaults: what a run starts with.
const START_RESOURCES: Dictionary = preload("res://scripts/autoload/ResourceManager.gd").START
## Heroes in a run (GameSession.PARTY_SIZE, the picked pair before recruits; they also
## share each invasion wave) and HP a hero loses (and heals back with Comida) per floor.
const PARTY_SIZE := 2
const HEAL_HP_PER_HERO := 30


## Economy (session economia-8): per floor and resource, what a reference player earns and
## what there is to spend it on. Reference player: every lit room (+ the free start room)
## gets its major, split evenly over Forja/Granja/Scriptorium, and 2 minors split over
## Ballesta/Pinchos, bought with the rising cost curve; majors work half the floor's doors on
## average; research (all entries) and hero levels are spread evenly over the floors; Comida
## also heals PARTY_SIZE heroes HEAL_HP_PER_HERO HP per floor; Brasas lights the lit rooms.
## income = doors (DoorRollConfig) + workshops; run_ratio = cumulative income / cumulative
## sink (> 1 = surplus, < 1 = shortfall); a resource with no sink or no income is "useless".
static func economy_rows() -> Array[Dictionary]:
	var config := floor_config()
	var roll := config.door_roll
	var up := upgrade_config()
	var curve := BuildingCostCurve.get_default()
	var research_total := 0
	for entry in (load("res://resources/research/research_config.tres") as ResearchConfig).entries:
		research_total += entry.cost
	var level_total := 0
	for lvl in up.max_level:
		level_total += up.get_cost(lvl)
	var rows: Array[Dictionary] = []
	var income_run := {"iron": 0.0, "food": 0.0, "lore": 0.0, "embers": 0.0}
	var sink_run := {"iron": 0.0, "food": 0.0, "lore": 0.0, "embers": 0.0}
	for f in range(1, FLOORS + 1):
		var doors := config.room_count(f) - 1
		var lit := 0
		var spent := 0
		var budget := RESET_EMBERS + roll.embers_reward(f) * doors
		var embers_sink := 0
		while spent + RoomZone.LIGHT_COST + config.light_cost_step * lit <= budget:
			var cost := RoomZone.LIGHT_COST + config.light_cost_step * lit
			spent += cost
			embers_sink += cost
			lit += 1
		var majors := lit + 1
		var minors := 2 * (lit + 1)
		var weights: Vector3 = roll.bonus_weights_by_floor[clampi(f - 1, 0, roll.bonus_weights_by_floor.size() - 1)]
		var share := {"iron": weights.x / (weights.x + weights.y + weights.z), "food": weights.y / (weights.x + weights.y + weights.z), "lore": weights.z / (weights.x + weights.y + weights.z)}
		var build_sink := 0
		for k in ceili(majors / 3.0):
			build_sink += 3 * curve.cost(Building.CATALOG[Building.BuildingType.FORJA]["cost"], k)
		for k in ceili(minors / 2.0):
			build_sink += 2 * curve.cost(Building.CATALOG[Building.BuildingType.BALLESTA]["cost"], k)
		for key in ["iron", "food", "lore", "embers"]:
			var income := 0.0
			if key == "embers":
				income = roll.embers_reward(f) * doors
			else:
				income = roll.bonus_amount(f) * doors * share[key] + (majors / 3.0) * BUILDING_YIELD * doors / 2.0
			if f == 1:
				income += START_RESOURCES[key]
			var sink := 0.0
			match key:
				"iron":
					sink = build_sink
				"food":
					sink = PARTY_SIZE * level_total / float(FLOORS) + PARTY_SIZE * up.heal_cost(HEAL_HP_PER_HERO)
				"lore":
					sink = research_total / float(FLOORS)
				"embers":
					sink = embers_sink
			income_run[key] += income
			sink_run[key] += sink
			rows.append({
				"floor": f, "resource": key, "income": snappedf(income, 0.1), "sink": snappedf(sink, 0.1),
				"run_ratio": snappedf(income_run[key] / maxf(sink_run[key], 0.001), 0.01),
			})
	return rows


## progresion-10: the run curve per floor in both difficulties: multipliers, door
## threat at WAVE_TURN, cap, Relic HP, mean party loss per encounter (heroes at level
## f - 1) and, on boss floors, the boss's HP, its charge and the seconds BOSS_PARTY
## needs to kill it (sum of DPS, no misses).
static func difficulty_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var cfg := floor_config()
	for level in DifficultyConfig.get_default().levels:
		difficulty = level
		for f in range(1, FLOORS + 1):
			var theme := cfg.theme(f)
			var loss := 0.0
			for hero_id in HERO_IDS:
				loss += pool_encounter_loss(hero_id, f - 1, f)
			var row := {
				"difficulty": level.id, "floor": f, "theme": theme.display_name if theme else "",
				"hp_mult": snappedf(cfg.enemy_hp_multiplier(f) * level.hp_mult, 0.01),
				"dmg_mult": snappedf(cfg.enemy_damage_multiplier(f) * level.damage_mult, 0.01),
				"threat_pct": snappedf(clampf(cfg.door_roll.threat_chance(WAVE_TURN, f) * cfg.threat_multiplier(f) * level.threat_mult, 0.0, cfg.door_roll.max_chance) * 100.0, 0.1),
				"max_enemies": cfg.max_enemies(f) + level.extra_max_enemies,
				"relic_hit": cfg.relic_hit_cost(4),
				"loss_pct": snappedf(loss / HERO_IDS.size() * 100.0, 0.1),
				"boss": "", "boss_hp": 0, "boss_charge": 0, "boss_ttk_s": 0.0,
			}
			if theme and theme.boss:
				var boss := enemy_stats(theme.boss, f)
				var dps := 0.0
				for hero_id in BOSS_PARTY:
					dps += float(hero_stats(hero_id, f - 1)["dps"])
				row["boss"] = theme.boss.id
				row["boss_hp"] = boss["hp"]
				row["boss_charge"] = maxi(1, roundi(theme.boss.charge_damage * cfg.enemy_damage_multiplier(f) * theme.boss.damage_mult * (level.damage_mult if level.scales_bosses else 1.0)))
				row["boss_ttk_s"] = snappedf(float(boss["hp"]) / maxf(dps, 0.01), 0.1)
			rows.append(row)
	difficulty = null
	return rows


static func party_size() -> int:
	return PARTY_BY_PLAYERS[clampi(players - 1, 0, PARTY_BY_PLAYERS.size() - 1)]


## Expected invasions on floor f (one roll per door, rooms - 1 doors), with the
## floor's threat_mult, the difficulty's and the player scaling's (capped like FloorManager).
static func floor_threats(f: int) -> float:
	var cfg := floor_config()
	var mult := cfg.threat_multiplier(f) * (difficulty.threat_mult if difficulty else 1.0) * PlayerScaling.get_default().threat(players)
	var threats := 0.0
	for n in range(1, cfg.room_count(f)):
		threats += clampf(cfg.door_roll.threat_chance(n, f) * mult, 0.0, cfg.door_roll.max_chance)
	return threats


## calidad-13: every floor x difficulty x 1-4 players (party 2/2/3/4, heroes at level
## f - 1). loss_pct = mean HP % a hero loses to its share of one invasion wave;
## floor_loss_pct = that x the floor's expected invasions (the per-hero pressure of a
## floor); parity = floor_loss / the solo floor_loss of the same difficulty and floor
## (1.0 = co-op feels like solo per hero). PlayerScaling is tuned so 2-4 players sit in
## [PARITY_MIN, PARITY_MAX]. relic_destroy_s = seconds 3 of the floor's strongest raider
## need to break the (scaled) Relic; max_enemies = live cap.
const PARITY_MIN := 0.85
const PARITY_MAX := 1.2


static func scaling_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var cfg := floor_config()
	var scaling := PlayerScaling.get_default()
	for level in DifficultyConfig.get_default().levels:
		difficulty = level
		var solo := {}
		for p in range(1, 5):
			players = p
			for f in range(1, FLOORS + 1):
				var loss := 0.0
				for hero_id in HERO_IDS:
					loss += pool_encounter_loss(hero_id, f - 1, f)
				loss /= HERO_IDS.size()
				var floor_loss := loss * floor_threats(f)
				if p == 1:
					solo[f] = floor_loss
				var raider_dmg := 0
				for type in pool_types(f):
					if type.role == EnemyType.Role.RAIDER:
						raider_dmg = maxi(raider_dmg, int(enemy_stats(type, f)["relic"]))
				rows.append({
					"difficulty": level.id, "players": p, "party": party_size(), "floor": f,
					"hp_mult": snappedf(cfg.enemy_hp_multiplier(f) * level.hp_mult * scaling.hp(p), 0.01),
					"threats": snappedf(floor_threats(f), 0.01),
					"max_enemies": cfg.max_enemies(f) + level.extra_max_enemies + scaling.extra_enemies(p),
					"loss_pct": snappedf(loss * 100.0, 0.1),
					"floor_loss_pct": snappedf(floor_loss * 100.0, 0.1),
					"parity": snappedf(floor_loss / maxf(float(solo[f]), 0.0001), 0.01),
					"relic_hit": cfg.relic_hit_cost(raider_dmg),
					"relic_destroy_s": destroy_sec(cfg.relic_full_embers(f), cfg.relic_hit_cost(raider_dmg), 3) if raider_dmg > 0 else -1.0,
				})
	players = 1
	difficulty = null
	return rows


## juego-22: Monte Carlo run model. Per (party, difficulty) RUNS runs of floors 1-5 over the
## real data: a generated map per floor (MapGenerator), doors opened in a random reveal order
## until the exit shows up (turns), each door pays discovery embers + its random resource and
## rolls the threat (DoorRollConfig x floor x difficulty x PlayerScaling, wave capped); a wave
## is rolled from the floor pool and dealt round-robin to the living heroes, each killing its
## share one by one (same exposure model as encounter_loss, per real enemy). Then the carrier
## walks start -> exit at carrier speed under the stage-0 extraction waves; on boss floors the
## whole party hits the boss while it hits one hero (contact + Embestida every charge_cooldown).
## Spending (each floor start, in this order): revive the downed, level every hero up to
## floor - 1, heal with what is left (all Comida); each discovered room is lit when the Brasas
## allow it and gets a Forja/Granja/Scriptorium (round robin) when the Hierro allows it;
## workshops pay BUILDING_YIELD per door; discovery passives pay their Saber/Brasas. After every
## fight a downed hero is revived (Comida) while an ally stands. Actives by uptime (duration /
## cooldown): Golpe Furtivo in the Rogue's active_dps, Grito de Guerra x the living party's DPS,
## Interposición x the damage the party takes. Not modelled: traps, Rest/Elite/Loot rooms,
## items, perks, raiders on the Relic. A floor is lost when every hero is down.
## juego-23, towers (assumption, `towers` true): Ballestas need the "ballesta" research (Saber,
## a working Scriptorium; kept for the run), so until it is done the first workshop of a floor is a
## Scriptorium and the research is bought as soon as the Saber allows it. Once researched, the start
## room gets a Ballesta at floor start and every room lit afterwards gets one BEFORE its workshop (the per-type cost curve applies; buildings
## don't carry over floors). Towers never fall and shoot whatever is in their room (Ballesta
## damage / fire_rate per s, added to the kill rate). A door or extraction wave is fought next to
## a Ballesta with chance (rooms with one / revealed rooms); the boss (born in the dark exit room)
## is drawn back to one Ballesta with chance `boss_near`. The boss's contact + Embestida hit every
## living hero (they stand together; seen in tests/tools/shot_jefe.gd); a share of the Embestidas is dodged (BOSS_PLAY "dodge").
## juego-24, how the boss is played (`play`, defaults BOSS_PLAY; assumptions, see docs/BALANCE.md):
##  - "dodge": share of the Embestidas the party walks out of (they move to the next room on the
##    red telegraph; tests/tools/shot_jefe.gd esquiva). A dodged one hurts nobody, and for
##    "dodge_sec" s per dodge the party is out of contact: neither the heroes nor the boss hit,
##    the Ballesta keeps shooting (2 s reproduces the window: Warrior 17 / Mage 5 left, real 18 / 6).
##  - "heal": before the boss, "comida" = heal every living hero with the Comida left (portrait,
##    UpgradeConfig.heal_cost_per_hp, allowed any time); "rest" = only if a Rest room was revealed
##    this floor, at its rate (heal_food_per_tick per heal_per_tick); "none" = floor start only.
##    juego-42 "rest_first" (default true): "comida" rests in a revealed Rest room (free) before the portrait.
##  - "boss_first": the boss wakes when the exit room is revealed and hunts the party, so it is
##    fought right then and the extraction waves come after (the real order); false = after them.
## Rows per (difficulty, party, floor): win_rate (share of runs that cleared this floor), party
## DPS, hp_lost_pct (damage taken / party max HP), resources at floor end and turns to the exit
## (means over the runs that played the floor); boss floors add boss_hp_in (party HP / max HP
## when the boss fight starts, after the pre-boss heal) and boss_win (share of boss fights won).
const RUNS := 50
## juego-23: chance that the party pulls the boss back to a room with a Ballesta (playtest guess).
const BOSS_NEAR_TOWERS := 0.5
## Average px walked per room on the carrier's path (half a slot pitch of 64 px cells).
const ROOM_WALK_PX := MapGenerator.SLOT_PITCH * 64.0 * 0.5
## balance-51 (owner's pick): share of the door enemies really born raiders, same measure. "role_ratio" true +
## "raider_share" = this, the default; [] = FloorConfig.raider_ratio (what raider_min_arrival_sec mostly turns
## into hunters); "role_ratio" false = the pool's weights, every table before balance-51.
const RAIDER_SHARE := [0.0, 0.076, 0.059, 0.098, 0.116]
## balance-51: seconds from a raider's birth to its first hit on the Relic left alone, per floor (mean of 30 seeds,
## tests/tools/soak_runs.gd raid; no raider was ever born on floor 1, it takes floor 2's).
const RAID_ARRIVAL_SEC := [7.8, 7.8, 8.0, 7.7, 7.4]
static var _duel_cache: Dictionary = {}
static var _towers := true
static var _boss_near := BOSS_NEAR_TOWERS
## juego-24: default boss play (see run_rows). dodge 0.5 = guess (the shot_jefe script dodges all).
## juego-25: "items" = chests, Altars and the floor-end reward become equipment (see run_rows).
## What-ifs for the cause breakdown (off by default): "free_food" = Comida never runs out,
## "no_doors" / "no_extr" = that floor has no door waves / no extraction waves.
## juego-28: "extra_food" = more Comida on each descent from floor 2 to "extra_food_to";
## "free_levels" = levels cost no Comida; "players" &gt; 0 = PlayerScaling of that many
## players whatever the party (1 with the four = offline with recruits, all from floor 1).
## juego-29: "recruit" = up to that many heroes freed from Prisoner rooms (offline; see _recruit);
## "recruit_levels" = a recruit joins at floor - 1 levels for free (what-if; the game: level 1);
## "recruit_cost_mult" scales the price (0 = free);
## "full_hp" = on that floor's start every living hero is healed to full for free.
## juego-30: "research" = research ids bought after the Ballesta, in this order, with the Saber there is
## (needs a Scriptorium that floor, prerequisites first; saves for the next one in the list). Their
## bonuses are read like ResourceManager.get_bonus: Taller yield, Defensa damage, light cost, Brasas
## per room. [] = only the Ballesta (the published tables). RESEARCH_ORDER = the player-like order.
## "lab_first" = with Saber for the next entry and no Scriptorium this floor, the next lit room gets the
## Scriptorium instead of its Ballesta (false: the Ballesta still comes first, the workshop is the Scriptorium).
## "level_lore" = Saber per Comida for a level the Comida can't pay (PlayerStats._level_payment);
## -1 = UpgradeConfig (alt_cost_mult, shipped 2 since juego-30), 0 = Comida only (the old rule).
## juego-41 (always on): Obras per room. The Relic's room and every lit room get a Defensa (_defend) once
## the Ballesta is researched; after the boss the way out gets one per revealed room (Pinchos where it is
## dark). A fight happens in one room (door waves: a revealed one at random; extraction: one on the way
## out) and its working Obras shoot (_room_dps, _room_spikes). Room-type rewards on discovery (Loot Hierro,
## Elite Saber), the heal also runs before the extraction, and raiders in extraction waves wear the
## carried Relic down (0 = defeat, die_relic). Columns: towers = Obras built, dmg_by_towers_pct.
## juego-44 "relic_left": chance per floor that the Relic stays alone in the start room while the party
## explores; then each door wave's raiders go for it instead (_raid_relic). 0 = never (the published tables).
## juego-45 "relic_back_sec": seconds the party takes to walk back to the start room after a door wave;
## the raiders still up by then and the rest of the wave are fought there (_fight, Relic in play). INF = nobody comes.
const BOSS_PLAY := {"dodge": 0.5, "dodge_sec": 2.0, "heal": "comida", "rest_first": true, "boss_first": true,
	"items": true, "free_food": false, "no_doors": 0, "no_extr": 0, "no_boss": 0, "free_levels": false, "players": 0,
	"extra_food": 0, "extra_food_from": 2, "extra_food_to": 5, "recruit": 0, "recruit_levels": false, "recruit_cost_mult": 1.0, "full_hp": 0, "research": [], "lab_first": true, "level_lore": -1.0, "relic_left": 0.0, "relic_back_sec": INF, "ember_reserve": 10, "extraction_burns": false, "role_ratio": true, "start_embers": -1, "raider_share": RAIDER_SHARE}
const RESEARCH_ORDER: Array[String] = ["defense_rifling", "cartography", "dry_tinder", "workshop_tuning", "workshop_bellows"]
const RESEARCH_PATH := "res://resources/research/research_config.tres"
## juego-30: ResearchEntry.Effect -> summed value of the run being simulated (the "research" what-if).
static var _bonus: Dictionary = {}
static var _research: ResearchConfig
const MAX_PARTY: int = preload("res://scripts/autoload/GameSession.gd").MAX_PARTY
static var _play: Dictionary = BOSS_PLAY
## juego-25: hero id -> summed item modifiers of the run being simulated ("items").
static var _gear: Dictionary = {}
static var _keep: Array = []
## An Altar is used when the healthiest hero keeps at least this share of its HP (assumption).
const ALTAR_KEEP_HP := 0.5
## juego-41: enemies one Catapulta shot hits (splash_radius 70 px over the ring around a hero; assumption).
const SPLASH_HITS := 3


## Every hero alone, every pair, every trio and the four.
static func run_parties() -> Array:
	var out: Array = []
	for i in HERO_IDS.size():
		out.append([HERO_IDS[i]])
	for i in HERO_IDS.size():
		for j in range(i + 1, HERO_IDS.size()):
			out.append([HERO_IDS[i], HERO_IDS[j]])
	for size in [3, 4]:  # personajes-46: 6 heroes, every trio and every four (co-op of 3 and 4)
		out.append_array(_combos(HERO_IDS, size))
	return out


static func _combos(ids: Array, size: int, start: int = 0) -> Array:
	if size == 0:
		return [[]]
	var out: Array = []
	for i in range(start, ids.size() - size + 1):
		for rest: Array in _combos(ids, size - 1, i + 1):
			out.append([ids[i]] + rest)
	return out


static func run_rows(runs: int = RUNS, parties: Array = [], levels: Array = [], towers: bool = true, boss_near: float = BOSS_NEAR_TOWERS, play: Dictionary = {}) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	# juego-27: load() re-parses a .tres nobody holds; the item catalog alone cost ~13 ms a chest.
	_keep = [ItemCatalog.get_default(), LootTable.get_default(), PlayerScaling.get_default(), floor_config(), upgrade_config(), BuildingCostCurve.get_default(), load(RESEARCH_PATH)]
	_research = _keep[-1]
	_towers = towers
	_boss_near = boss_near
	_play = BOSS_PLAY.merged(play, true)
	if parties.is_empty():
		parties = run_parties()
	if levels.is_empty():
		levels = DifficultyConfig.get_default().levels
	for level: DifficultyLevel in levels:
		difficulty = level
		for party: Array in parties:
			players = 1 if party.size() <= 2 else party.size()  # alone = 2 heroes; co-op = 1 each
			if int(_play["players"]) > 0:
				players = int(_play["players"])
			_duel_cache.clear()
			var acc: Array[Dictionary] = []
			for f in FLOORS:
				acc.append({"played": 0, "won": 0, "dps": 0.0, "lost": 0.0, "iron": 0.0, "food": 0.0, "lore": 0.0, "embers": 0.0, "turns": 0.0, "towers": 0.0, "boss_in": 0.0, "bosses": 0, "boss_won": 0,
					"die_door": 0, "die_boss": 0, "die_extr": 0, "hp_start": 0.0, "hp_exit": 0.0, "exits": 0, "lvl_gap": 0.0, "food_short": 0.0,
					"dmg_door": 0.0, "dmg_boss": 0.0, "dmg_extr": 0.0, "fights": 0.0, "heroes": 0.0, "items": 0.0, "research": 0.0,
					"die_relic": 0, "relic_end": 0.0, "embers_in": 0.0, "lit": 0.0, "tw": 0.0, "tw_all": 0.0})
			for r in runs:
				var rng := RandomNumberGenerator.new()
				rng.seed = hash(["run", party, level.id, r])
				var item_rng := RandomNumberGenerator.new()  # its own stream: items on/off never moves the map or the waves
				item_rng.seed = hash(["items", party, level.id, r])
				_simulate_run(party, rng, acc, item_rng)
			for f in FLOORS:
				var a: Dictionary = acc[f]
				var n := maxf(float(a["played"]), 1.0)
				rows.append({
					"difficulty": level.id, "party": "+".join(party), "size": party.size(), "floor": f + 1,
					"runs": runs, "win_rate": snappedf(float(a["won"]) / runs, 0.01),
					"dps": snappedf(a["dps"] / n, 0.01), "hp_lost_pct": snappedf(a["lost"] / n * 100.0, 0.1),
					"iron": snappedf(a["iron"] / n, 0.1), "food": snappedf(a["food"] / n, 0.1),
					"lore": snappedf(a["lore"] / n, 0.1), "embers": snappedf(a["embers"] / n, 0.1), "embers_in": snappedf(a["embers_in"] / n, 0.1),
					"turns": snappedf(a["turns"] / n, 0.1), "towers": snappedf(a["towers"] / n, 0.1),
					"boss_hp_in": snappedf(a["boss_in"] / maxf(a["bosses"], 1.0), 0.01),
					"boss_win": snappedf(float(a["boss_won"]) / maxf(a["bosses"], 1.0), 0.01),
					"die_door": snappedf(a["die_door"] / n, 0.01), "die_boss": snappedf(a["die_boss"] / n, 0.01), "die_extr": snappedf(a["die_extr"] / n, 0.01),
					"heroes": snappedf(a["heroes"] / n, 0.01), "lvl_gap": snappedf(a["lvl_gap"] / n, 0.01), "food_short": snappedf(a["food_short"] / n, 0.1),
					"hp_start": snappedf(a["hp_start"] / n, 0.01), "hp_exit": snappedf(a["hp_exit"] / maxf(a["exits"], 1.0), 0.01),
					"door_fights": snappedf(a["fights"] / n, 0.1), "dmg_door_pct": snappedf(a["dmg_door"] / n * 100.0, 0.1),
					"dmg_boss_pct": snappedf(a["dmg_boss"] / n * 100.0, 0.1), "dmg_extr_pct": snappedf(a["dmg_extr"] / n * 100.0, 0.1),
					"items": snappedf(a["items"] / n, 0.1), "research": snappedf(a["research"] / n, 0.1),
					"dmg_by_towers_pct": snappedf(a["tw"] / maxf(a["tw_all"], 1.0) * 100.0, 0.1),
					"die_relic": snappedf(a["die_relic"] / n, 0.01), "relic_hp_end": snappedf(a["relic_end"] / n, 0.01), "lit": snappedf(a["lit"] / n, 0.1),
				})
	players = 1
	difficulty = null
	_towers = true
	_boss_near = BOSS_NEAR_TOWERS
	_play = BOSS_PLAY
	_gear = {}
	_bonus = {}
	_research = null
	_duel_cache.clear()
	_keep = []
	return rows


static func _cached_duel(hero_id: String, lvl: int, type: EnemyType, f: int) -> Dictionary:
	var mods: Dictionary = _gear.get(hero_id, {})
	var key := "%s|%d|%s|%d|%d" % [hero_id, lvl, type.id, f, mods.hash()]
	if not _duel_cache.has(key):
		var d := duel(hero_id, lvl, type, f, mods)
		var hero := hero_stats(hero_id, lvl, mods)
		var e := enemy_stats(type, f)
		d["approach"] = _approach(hero_id, hero, type, float(e["speed"]))
		d["interval"] = float(hero["interval"])
		d["enemy_hp"] = float(e["hp"])
		d["relic"] = float(e["relic"])
		_duel_cache[key] = d
	return _duel_cache[key]


static func _max_hp(id: String, lvl: int) -> float:
	return float(_cached_hero(id, lvl)["hp"])


static func _cached_hero(id: String, lvl: int) -> Dictionary:
	return _cached_stats(id, lvl, _gear.get(id, {}))


static func _cached_stats(id: String, lvl: int, mods: Dictionary) -> Dictionary:
	var key := "hero|%s|%d|%d" % [id, lvl, mods.hash()]
	if not _duel_cache.has(key):
		_duel_cache[key] = hero_stats(id, lvl, mods)
	return _duel_cache[key]


static func _simulate_run(party: Array, rng: RandomNumberGenerator, acc: Array[Dictionary], item_rng: RandomNumberGenerator = null) -> void:
	var cfg := floor_config()
	var up := upgrade_config()
	var scaling := PlayerScaling.get_default()
	var curve := BuildingCostCurve.get_default()
	var res := START_RESOURCES.duplicate()
	for key: String in res:  # juego-25: Main._begin_new_run (Hard starts with x0.75)
		res[key] = roundi(res[key] * difficulty.start_resource_mult)
	if int(_play["start_embers"]) >= 0:  # balance-51 what-if: Brasas the run starts with
		res["embers"] = int(_play["start_embers"])
	var levels := {}
	var hp := {}
	var done := {} if _towers else {"ballesta": true}
	var order: Array[String] = ["ballesta"]
	for id: String in _play["research"]:
		if id not in order:
			order.append(id)
	_bonus = {}
	var items_on: bool = _play["items"] and item_rng != null
	var worn := {}
	var recruits := 0
	party = party.duplicate()  # recruits join it
	_gear = {}
	for id: String in party:
		levels[id] = 0
		hp[id] = _max_hp(id, 0)
	for f in range(1, FLOORS + 1):
		var a: Dictionary = acc[f - 1]
		a["played"] += 1
		res["food"] += cfg.descent_food(f)  # FloorManager (juego-26)
		if f >= 2:
			res["embers"] += cfg.embers_bonus_on_descend  # FloorManager.setup
			res["food"] += scaling.food_on_descend(players)  # FloorManager.descent_food (juego-28)
		if f >= maxi(int(_play["extra_food_from"]), 2) and f <= int(_play["extra_food_to"]):
			res["food"] += int(_play["extra_food"])
		if _play["free_food"]:
			res["food"] = 9999
		a["food_short"] += maxf(_food_wanted(party, levels, hp, f) - res["food"], 0.0)
		for id: String in party:  # revive (a hero lost on an earlier floor stays at -INF)
			if hp[id] == 0.0 and res["food"] >= up.revive_cost(f):
				res["food"] -= up.revive_cost(f)
				hp[id] = _max_hp(id, levels[id]) * up.revive_hp_pct
		for id: String in party:  # level up to floor - 1
			while hp[id] > 0.0 and levels[id] < mini(f - 1, up.max_level) and _pay_level(res, up.get_cost(levels[id])):
				var before := _max_hp(id, levels[id])
				levels[id] += 1
				hp[id] += _max_hp(id, levels[id]) - before
		_heal_with_food(party, levels, hp, res, up.heal_cost_per_hp)  # heal with the rest
		if int(_play["full_hp"]) == f:
			for id: String in party:
				if hp[id] > 0.0:
					hp[id] = _max_hp(id, levels[id])
		var max_total := 0.0
		var dps := 0.0
		for id: String in party:
			a["lvl_gap"] += float(mini(f - 1, up.max_level) - levels[id]) / party.size()
			if hp[id] > 0.0:
				max_total += _max_hp(id, levels[id])
				dps += float(_cached_hero(id, levels[id])["dps"])
				a["heroes"] += 1
		a["dps"] += dps
		a["hp_start"] += _party_hp(party, levels, hp)
		var damage := [0.0]
		var layout := MapGenerator.generate_floor(rng.randi(), cfg, f)
		var start_id := layout.get_start_room_id()
		var revealed := {start_id: true}
		var exit_id := ""
		var types := {}
		for room in layout.rooms:
			types[room.id] = room.get_room_type()
			if room.is_exit:
				exit_id = room.id
		var lit := 0
		var workshops := {"iron": 0, "food": 0, "lore": 0}
		var built := 0
		var obras := {}  # juego-41: room id -> {"lit": bool, BuildingType: count}
		for room in layout.rooms:
			obras[room.id] = {"lit": room.id == start_id}
		var counts := {}  # BuildingType -> built this floor (BuildingCostCurve; Obras don't carry over)
		var relic := [1.0]  # reliquia-49: 0 = a hit took the last Brasa (_burn)
		a["embers_in"] += res["embers"]
		var relic_left := float(_play["relic_left"]) > 0.0 and rng.randf() < float(_play["relic_left"])  # no draw at 0: tables unchanged
		var tw := [0.0, 0.0]  # enemy HP taken by Defensas and Pinchos / by everyone
		_defend(obras[start_id], done, res, counts)  # the Relic's room, lit free
		var turns := 0
		var cage := ""  # juego-29: a revealed Prisoner room still waiting to be paid
		var threat_mult := cfg.threat_multiplier(f) * difficulty.threat_mult * scaling.threat(players)
		var cap := cfg.max_enemies(f) + difficulty.extra_max_enemies + scaling.extra_enemies(players)
		while not revealed.has(exit_id) and _alive(party, hp) and relic[0] > 0.0:
			var frontier: Array[String] = []
			for c in layout.corridors:
				if c.is_secret:
					continue
				if revealed.has(c.room_a) and not revealed.has(c.room_b) and not frontier.has(c.room_b):
					frontier.append(c.room_b)
				elif revealed.has(c.room_b) and not revealed.has(c.room_a) and not frontier.has(c.room_a):
					frontier.append(c.room_a)
			if frontier.is_empty():
				break
			var opened: String = frontier[rng.randi_range(0, frontier.size() - 1)]
			revealed[opened] = true
			turns += 1
			if types[opened] == RoomData.RoomType.PRISONER and recruits < int(_play["recruit"]):
				cage = opened
			if items_on:
				if _room_loot(types[opened], f, party, levels, hp, worn, item_rng):
					res["embers"] += cfg.chest_embers
			var rule := cfg.get_room_type_rule(types[opened])  # juego-41: FloorManager room-type reward on discovery
			if rule and rule.reward_resource != "":
				res[rule.reward_resource] += rule.reward_at(f)
			if rule and rule.heal_on_discovery > 0:
				for id: String in party:
					if hp[id] > 0.0:
						hp[id] = minf(hp[id] + rule.heal_on_discovery, _max_hp(id, levels[id]))
			res["embers"] += cfg.discovery_embers(f) + roundi(_b(ResearchEntry.Effect.DISCOVERY_EMBERS))
			for id: String in party:
				var passive := hero_data(id).passive
				if hp[id] > 0.0 and passive and passive.effect == AbilityData.Effect.LORE_ON_DISCOVERY:
					res["lore"] += roundi(passive.value)
				elif hp[id] > 0.0 and passive and passive.effect == AbilityData.Effect.EMBERS_ON_DISCOVERY:
					res["embers"] += roundi(passive.value)
			var bonus_key := cfg.door_roll.roll_bonus_resource(f, rng)
			if bonus_key != "":
				res[bonus_key] += cfg.door_roll.bonus_amount(f)
			for key in workshops:
				res[key] += roundi(workshops[key] * BUILDING_YIELD * (1.0 + _b(ResearchEntry.Effect.WORKSHOP_YIELD_PCT)))
			if cage != "" and _recruit(party, levels, hp, res, f, layout.map_seed, cage):
				recruits += 1
				cage = ""
			var light_cost := maxi(1, RoomZone.LIGHT_COST + cfg.light_cost_step * lit - roundi(_b(ResearchEntry.Effect.LIGHT_COST)))
			if res["embers"] >= light_cost + maxi(1, int(_play["ember_reserve"])):  # ResourceManager.can_spend leaves one
				res["embers"] -= light_cost
				lit += 1
				obras[opened]["lit"] = true
				var next := _next_research(order, done)  # juego-30: Saber waiting for research -> Scriptorium before the Ballesta
				var want_lab: bool = _play["lab_first"] and workshops["lore"] == 0 and next != null and done.has("ballesta") and res["lore"] >= _research_cost(next, party, hp)
				if cage == "" and not want_lab:
					_defend(obras[opened], done, res, counts)
				var cost := curve.cost(Building.CATALOG[Building.BuildingType.FORJA]["cost"], built)
				if cage == "" and res["iron"] >= cost:  # juego-29: a waiting cage keeps the Hierro
					res["iron"] -= cost
					workshops["lore" if done.size() < order.size() and workshops["lore"] == 0 else ["iron", "food", "lore"][built % 3]] += 1
					built += 1
			if workshops["lore"] > 0:
				_buy_research(order, done, res, party, hp)
			if rng.randf() < clampf(cfg.door_roll.threat_chance(turns, f) * threat_mult, 0.0, cfg.door_roll.max_chance) and int(_play["no_doors"]) != f:
				var count := mini(scaling.wave(cfg.door_roll.enemy_count(turns, f), players), cap)
				a["fights"] += 1
				var wave := _roll_wave(f, count, rng, mini(count, _dark_rooms(obras, revealed)), cap)
				var fight_room: Dictionary = obras[revealed.keys()[rng.randi_range(0, revealed.size() - 1)]]
				var fight_relic := []
				if relic_left:
					var left := _raid_relic(wave, f, obras[start_id], relic, tw, res, float(_play["relic_back_sec"]))
					wave = wave.filter(func(t: EnemyType) -> bool: return not _goes_for_relic(t))
					if not left.is_empty():  # the party is back in the start room: the whole wave is fought there
						wave.append_array(left)
						fight_room = obras[start_id]
						fight_relic = relic
				_fight(party, levels, hp, wave, f, rng, damage, fight_room, tw, fight_relic, res)
				_revive_downed(party, levels, hp, res, f)
		if cage != "" and _alive(party, hp) and _recruit(party, levels, hp, res, f, layout.map_seed, cage):  # last chance before the exit
			recruits += 1
		a["turns"] += turns
		a["lit"] += lit
		a["dmg_door"] += damage[0] / maxf(max_total, 1.0)
		var phase_start: float = damage[0]
		var died := "die_relic" if relic[0] <= 0.0 else ("" if _alive(party, hp) else "die_door")
		if died == "":
			a["hp_exit"] += _party_hp(party, levels, hp)
			a["exits"] += 1
		var theme := cfg.theme(f)
		if int(_play["no_boss"]) == f:
			theme = null
		var boss_first: bool = _play["boss_first"]
		var path := _room_path(layout, start_id, exit_id)
		var near_dps := 0.0  # juego-41: the boss is pulled back to the best-defended room on the way out
		for id: String in path:
			near_dps = maxf(near_dps, _room_dps(obras[id], 1))
		if boss_first and theme and theme.boss and _alive(party, hp) and relic[0] > 0.0:
			_play_boss(party, levels, hp, theme.boss, f, damage, res, near_dps, layout, revealed, rng, a, tw)
			a["dmg_boss"] += (damage[0] - phase_start) / maxf(max_total, 1.0)
			phase_start = damage[0]
			if not _alive(party, hp):
				died = "die_boss"
		if _alive(party, hp):  # juego-41: the way out gets a Defensa (lit room) or Pinchos (dark room, no light needed)
			for id: String in path:
				if _towers and revealed.has(id) and _room_dps(obras[id], 1) == 0.0 and _room_spikes(obras[id]) == 0.0 and not _defend(obras[id], done, res, counts):
					_build(obras[id], Building.BuildingType.PINCHOS, res, counts)
			_heal_before(party, levels, hp, res, layout, revealed)
		var walk_sec := ROOM_WALK_PX * maxi(path.size() - 1, 1) / (MoveAction.DEFAULT_SPEED_PX * cfg.carrier_speed_mult)
		var waves := 0 if int(_play["no_extr"]) == f else 1 + int(walk_sec / cfg.extraction_stage_interval(f, 0))
		for _w in waves:  # fought on the carrier's way out; raiders hit the carried Relic
			if _alive(party, hp) and relic[0] > 0.0:
				_fight(party, levels, hp, _roll_wave(f, mini(scaling.wave(cfg.extraction_wave_size(0), players), cap), rng, _dark_rooms(obras, revealed), cap), f, rng, damage, obras[path[rng.randi_range(0, path.size() - 1)]], tw, relic if _play["extraction_burns"] else [], res)
				_revive_downed(party, levels, hp, res, f)
		a["dmg_extr"] += (damage[0] - phase_start) / maxf(max_total, 1.0)
		if died == "" and relic[0] <= 0.0:
			died = "die_relic"
		elif died == "" and not _alive(party, hp):
			died = "die_extr"
		if not boss_first and theme and theme.boss and _alive(party, hp) and relic[0] > 0.0:
			_play_boss(party, levels, hp, theme.boss, f, damage, res, near_dps, layout, revealed, rng, a, tw)
			if not _alive(party, hp):
				died = "die_boss"
		a["lost"] += damage[0] / maxf(max_total, 1.0)
		for type: int in counts:
			a["towers"] += counts[type]
		a["tw"] += tw[0]
		a["tw_all"] += tw[1]
		a["relic_end"] += clampf(float(res["embers"]) / maxi(cfg.relic_full_embers(f), 1), 0.0, 1.0)
		for key in ["iron", "food", "lore", "embers"]:
			a[key] += res[key]
		a["items"] += worn.size()
		a["research"] += done.size()
		if not _alive(party, hp) or relic[0] <= 0.0:
			a[died] += 1
			return
		a["won"] += 1
		if items_on and item_rng.randf() < cfg.floor_end_loot_chance:  # FloorManager._grant_floor_end_loot
			_take_item(LootTable.get_default().roll_item(item_rng, f), f, party, levels, hp, worn)
		for id: String in party:  # still down when the floor ends: lost for the run
			if hp[id] == 0.0:
				hp[id] = -INF


## juego-29: a Prisoner room just revealed (PrisonerSpawner.pick_candidate: a hero not in the party,
## lost ones included, picked from the floor seed + room; party < MAX_PARTY). Paid with the first
## offered price the party can afford in the order Saber, Hierro, Comida, Brasas (RoomTypeRule.recruit_costs_at); joins
## at level 1 (0 levels bought, PlayerStats.run_levels) with full HP, and is levelled at once to
## floor - 1 with the Comida there is, like a floor start. false = empty cell or short.
## run_rows: the cage stays payable for the rest of the floor; while it waits no Obra is
## built (the player saves the Hierro), and it is tried after every door and once more when the
## exit shows up.
static func _recruit(party: Array, levels: Dictionary, hp: Dictionary, res: Dictionary, f: int, map_seed: int, room_id: String) -> bool:
	var candidates := HERO_IDS.filter(func(id: String) -> bool: return id not in party)
	var rule := floor_config().get_room_type_rule(RoomData.RoomType.PRISONER)
	if party.size() >= MAX_PARTY or candidates.is_empty() or rule == null:
		return false
	var costs := rule.recruit_costs_at(f)
	for k: String in costs:
		costs[k] = roundi(costs[k] * float(_play["recruit_cost_mult"]))
	var key := ""
	for k: String in ["lore", "iron", "food", "embers"]:  # Comida (and Brasas, lighting) last: the scarce ones
		if key == "" and costs.has(k) and res[k] >= int(costs[k]):
			key = k
	if key == "":
		return false
	res[key] -= int(costs[key])
	var pick := RandomNumberGenerator.new()
	pick.seed = hash([map_seed, room_id, "prisoner"])
	var id: String = candidates[pick.randi_range(0, candidates.size() - 1)]
	party.append(id)
	var up := upgrade_config()
	levels[id] = mini(f - 1, up.max_level) if _play["recruit_levels"] else 0
	hp[id] = _max_hp(id, levels[id])
	while levels[id] < mini(f - 1, up.max_level) and _pay_level(res, up.get_cost(levels[id])):
		levels[id] += 1
		hp[id] = _max_hp(id, levels[id])
	return true


## A hero level: Comida, else Saber (PlayerStats._level_payment; "level_lore" overrides the rate); false = not paid.
static func _pay_level(res: Dictionary, cost: int) -> bool:
	if _play["free_levels"]:
		return true
	if res["food"] >= cost:
		res["food"] -= cost
		return true
	var up := upgrade_config()
	var mult: float = up.alt_cost_mult if float(_play["level_lore"]) < 0.0 else float(_play["level_lore"])
	var alt := 0 if up.alt_resource == "" else ceili(cost * mult)
	if alt > 0 and res[up.alt_resource] >= alt:
		res[up.alt_resource] -= alt
		return true
	return false


## Party HP / party max HP; a hero lost for the run counts as 0 of its max.
static func _party_hp(party: Array, levels: Dictionary, hp: Dictionary) -> float:
	var now := 0.0
	var top := 0.0
	for id: String in party:
		now += maxf(hp[id], 0.0)
		top += _max_hp(id, levels[id])
	return now / maxf(top, 1.0)


## Comida the floor start asks for: revive the downed, level everyone to floor - 1, heal to full.
static func _food_wanted(party: Array, levels: Dictionary, hp: Dictionary, f: int) -> float:
	var up := upgrade_config()
	var want := 0.0
	for id: String in party:
		if hp[id] == -INF:
			continue
		var now: float = hp[id]
		if now == 0.0:
			want += up.revive_cost(f)
			now = _max_hp(id, levels[id]) * up.revive_hp_pct
		var target := maxi(mini(f - 1, up.max_level), levels[id])
		for lvl in range(levels[id], target):
			want += up.get_cost(lvl)
		now += _max_hp(id, target) - _max_hp(id, levels[id])
		want += ceili(floori(_max_hp(id, target) - now) * up.heal_cost_per_hp)
	return want


## juego-25 items, the room just revealed: its chest (FloorConfig.loot_chance of the type,
## LootSpawner; a Prisoner room with nobody to free = a chest, PrisonerSpawner.spawn_for) or its Altar (the healthiest hero pays RoomTypeRule.altar_hp_pct of its max HP
## for an item of altar_min_rarity or better, if it keeps ALTAR_KEEP_HP of its HP).
static func _room_loot(type: RoomData.RoomType, f: int, party: Array, levels: Dictionary, hp: Dictionary, worn: Dictionary, rng: RandomNumberGenerator) -> bool:
	var cfg := floor_config()
	var table := LootTable.get_default()
	if type == RoomData.RoomType.ALTAR:
		var rule := cfg.get_room_type_rule(type)
		var payer := ""
		for id: String in party:
			if hp[id] > 0.0 and (payer == "" or hp[id] > hp[payer]):
				payer = id
		if rule == null or rule.altar_hp_pct <= 0.0 or payer == "":
			return false
		var top := _max_hp(payer, levels[payer])
		var cost := maxf(1.0, roundf(top * rule.altar_hp_pct))
		if hp[payer] - cost >= top * ALTAR_KEEP_HP:
			hp[payer] -= cost
			_take_item(table.roll_item(rng, f, rule.altar_min_rarity), f, party, levels, hp, worn)
	elif type == RoomData.RoomType.PRISONER:  # mazmorra-32: nobody to free -> the empty cell's chest
		if party.size() >= MAX_PARTY or HERO_IDS.all(func(id: String) -> bool: return id in party):
			_take_item(table.roll_item(rng, f), f, party, levels, hp, worn)
			return true
	elif type not in LootSpawner.NO_CHEST_TYPES and rng.randf() < cfg.loot_chance(type):
		_take_item(table.roll_item(rng, f), f, party, levels, hp, worn)
		return true
	return false


## The item goes to the living hero it helps most (relative DPS gain + relative effective-HP
## gain, armor through armor_ehp_mult), replacing what that hero wore in the slot if it is better.
## ponytail: consumables are dropped and a replaced item is not handed to another hero;
## both undercount what a player gets out of the stash.
static func _take_item(item: ItemData, f: int, party: Array, levels: Dictionary, hp: Dictionary, worn: Dictionary) -> void:
	if item == null or item.is_consumable():
		return
	var best := ""
	var best_gain := 0.0
	for id: String in party:
		if hp[id] <= 0.0 or (not item.allowed_heroes.is_empty() and id not in item.allowed_heroes):
			continue
		var gain := _gear_power(id, levels[id], f, _gear_mods(worn, id, item)) - _gear_power(id, levels[id], f, _gear.get(id, {}))
		if gain > best_gain:
			best = id
			best_gain = gain
	if best == "":
		return
	var before := _max_hp(best, levels[best])
	_gear[best] = _gear_mods(worn, best, item)
	worn["%s|%d" % [best, item.slot]] = item
	hp[best] = minf(hp[best] + maxf(_max_hp(best, levels[best]) - before, 0.0), _max_hp(best, levels[best]))


## Summed modifiers of what `id` wears, with `item` in its slot.
static func _gear_mods(worn: Dictionary, id: String, item: ItemData) -> Dictionary:
	var mods := {}
	for slot in [ItemData.Slot.WEAPON, ItemData.Slot.ARMOR, ItemData.Slot.TALISMAN]:
		var it: ItemData = item if slot == item.slot else worn.get("%s|%d" % [id, slot])
		if it:
			for key: String in it.modifiers:
				mods[key] = mods.get(key, 0) + it.modifiers[key]
	return mods


static func _gear_power(id: String, lvl: int, f: int, mods: Dictionary) -> float:
	var base := _cached_stats(id, lvl, {})
	var with := _cached_stats(id, lvl, mods)
	var armor := int(with["armor"])
	var key := "armor|%d|%d" % [armor, f]  # juego-27: enemy_stats per pool type was ~4 ms a call
	if not _duel_cache.has(key):
		_duel_cache[key] = armor_ehp_mult(armor, f)
	return float(with["dps"]) / float(base["dps"]) + float(with["ehp"]) * float(_duel_cache[key]) / float(base["ehp"])


## juego-24: heal (BOSS_PLAY "heal") before the boss and (juego-41) before the extraction.
## "comida" = the portrait (UpgradeConfig.heal_cost_per_hp); "rest" = only in a revealed Rest room, at its
## RoomTypeRule price (heal_food_per_tick per heal_per_tick HP); "none" = no heal.
## juego-42: with "rest_first" (default) "comida" first rests in a revealed Rest room (free since juego-42;
## the walk there and the time it takes are not modelled), then pays the portrait for what is left.
static func _heal_before(party: Array, levels: Dictionary, hp: Dictionary, res: Dictionary, layout: MapLayout, revealed: Dictionary) -> void:
	if _play["heal"] == "none":
		return
	var rule := floor_config().get_room_type_rule(RoomData.RoomType.REST)
	var rest_seen: bool = rule != null and rule.heal_per_tick > 0 and layout.rooms.any(func(r: RoomData) -> bool: return revealed.has(r.id) and r.get_room_type() == RoomData.RoomType.REST)
	if rest_seen and (_play["heal"] == "rest" or _play["rest_first"]):
		_heal_with_food(party, levels, hp, res, float(rule.heal_food_per_tick) / rule.heal_per_tick)
	if _play["heal"] == "comida":
		_heal_with_food(party, levels, hp, res, upgrade_config().heal_cost_per_hp)


## juego-24: pre-boss heal, the fight, and the boss columns. near_dps = Defensas of the best-defended
## room on the way out, where the party pulls the boss with chance _boss_near (juego-41).
static func _play_boss(party: Array, levels: Dictionary, hp: Dictionary, boss: EnemyType, f: int, damage: Array, res: Dictionary,
		near_dps: float, layout: MapLayout, revealed: Dictionary, rng: RandomNumberGenerator, a: Dictionary, tw: Array) -> void:
	_heal_before(party, levels, hp, res, layout, revealed)
	var now := 0.0
	var top := 0.0
	for id: String in party:
		if hp[id] != -INF:
			now += maxf(hp[id], 0.0)
			top += _max_hp(id, levels[id])
	a["boss_in"] += now / maxf(top, 1.0)
	a["bosses"] += 1
	var dps := near_dps if near_dps > 0.0 and rng.randf() < _boss_near else 0.0
	_boss_fight(party, levels, hp, boss, f, damage, res, dps, tw)
	if _alive(party, hp):
		a["boss_won"] += 1
		res["food"] += floor_config().boss_food_reward  # EnemyManager._on_boss_defeated (juego-26)


## Heals every living hero's missing HP with the Comida there is, at `per_hp` Comida per HP
## (rounded up per hero, like UpgradeConfig.heal_cost), in party order.
static func _heal_with_food(party: Array, levels: Dictionary, hp: Dictionary, res: Dictionary, per_hp: float) -> void:
	for id: String in party:
		var missing := floori(_max_hp(id, levels[id]) - hp[id])
		if hp[id] > 0.0 and missing > 0:
			var heal := missing if per_hp <= 0.0 else mini(missing, floori(res["food"] / per_hp))
			while heal > 0 and ceili(heal * per_hp) > res["food"]:
				heal -= 1
			if heal > 0:
				res["food"] -= ceili(heal * per_hp)
				hp[id] += heal


## Party-wide active uptime: [DPS multiplier (Grito de Guerra), damage-taken multiplier (Interposición)]
## from the living heroes' TEAM_ATTACK_BUFF / TEAM_SHIELD actives.
static func _team_mults(party: Array, hp: Dictionary) -> Array[float]:
	var dps := 1.0
	var taken := 1.0
	for id: String in party:
		var active := hero_data(id).active
		if hp[id] <= 0.0 or active == null:
			continue
		var uptime := minf(active.duration / maxf(active.cooldown, 0.001), 1.0)
		if active.effect == AbilityData.Effect.TEAM_ATTACK_BUFF:
			dps *= 1.0 + active.value * uptime
		elif active.effect == AbilityData.Effect.TEAM_SHIELD:
			taken *= 1.0 - active.value * uptime
	return [dps, taken]


## personajes-46: HP/s each living hero gets back during a fight from the living heroes' Plegaria
## (ALLY_REGEN, value per cooldown) and Luz Sanadora (TEAM_HEAL, value per cooldown); the party
## fights together, so it reaches everyone. Taken off the damage while they are exposed.
static func _heal_rate(party: Array, hp: Dictionary) -> float:
	var rate := 0.0
	for id: String in party:
		if hp[id] <= 0.0:
			continue
		var data := hero_data(id)
		for ability: AbilityData in [data.passive, data.active]:
			if ability and ability.effect in [AbilityData.Effect.ALLY_REGEN, AbilityData.Effect.TEAM_HEAL]:
				rate += ability.value / maxf(ability.cooldown, 0.5)
	return rate


## Hierro the hero gets for finishing an enemy (Botín de Caza, IRON_ON_KILL).
static func _kill_iron(id: String) -> int:
	var passive := hero_data(id).passive
	return roundi(passive.value) if passive and passive.effect == AbilityData.Effect.IRON_ON_KILL else 0


## A downed hero gets up (Comida) while somebody stands (PlayerStats.revive_hero needs an ally).
static func _revive_downed(party: Array, levels: Dictionary, hp: Dictionary, res: Dictionary, f: int) -> void:
	var up := upgrade_config()
	for id: String in party:
		if hp[id] == 0.0 and _alive(party, hp) and res["food"] >= up.revive_cost(f):
			res["food"] -= up.revive_cost(f)
			hp[id] = _max_hp(id, levels[id]) * up.revive_hp_pct


## juego-41: the reference player's Defensa for a lit room once the Ballesta is researched: a Catapulta
## when researched and affordable, else a Ballesta. false = locked, dark or short of Hierro.
static func _defend(room: Dictionary, done: Dictionary, res: Dictionary, counts: Dictionary) -> bool:
	if not _towers or not done.has("ballesta") or not room["lit"]:
		return false
	return (done.has("catapulta") and _build(room, Building.BuildingType.CATAPULTA, res, counts)) or _build(room, Building.BuildingType.BALLESTA, res, counts)


## Pays Building.get_cost (BuildingCostCurve over the ones of that type built this floor) in Hierro.
static func _build(room: Dictionary, type: Building.BuildingType, res: Dictionary, counts: Dictionary) -> bool:
	var cost := BuildingCostCurve.get_default().cost(int(Building.CATALOG[type]["cost"]), int(counts.get(type, 0)))
	if res["iron"] < cost:
		return false
	res["iron"] -= cost
	room[type] = int(room.get(type, 0)) + 1
	counts[type] = int(counts.get(type, 0)) + 1
	return true


## juego-41: damage per second of a room's working Defensas (Building.is_working: requires_light) against
## a fight of `enemies` (DefenseBuilding.get_damage every fire_rate, research bonus included).
## ponytail: the Catapulta's splash hits min(enemies, SPLASH_HITS); real hits depend on the 8-slot ring.
static func _room_dps(room: Dictionary, enemies: int) -> float:
	var dps := 0.0
	for type in [Building.BuildingType.BALLESTA, Building.BuildingType.CATAPULTA]:
		var cfg: Dictionary = Building.CATALOG[type]
		if int(room.get(type, 0)) > 0 and (room.get("lit", false) or not cfg["requires_light"]):
			var hits := mini(maxi(enemies, 1), SPLASH_HITS) if float(cfg["splash_radius"]) > 0.0 else 1
			dps += room[type] * (float(cfg["damage"]) + roundi(_b(ResearchEntry.Effect.DEFENSE_DAMAGE))) / maxf(float(cfg["fire_rate"]), 0.01) * hits
	return dps


## Pinchos: spike_damage once to each enemy arriving in the room (Enemy: several traps don't stack).
static func _room_spikes(room: Dictionary) -> float:
	var cfg: Dictionary = Building.CATALOG[Building.BuildingType.PINCHOS]
	return float(cfg["spike_damage"]) if int(room.get(Building.BuildingType.PINCHOS, 0)) > 0 and (room.get("lit", false) or not cfg["requires_light"]) else 0.0


## juego-30: buys the first entries of `order` the Saber allows (a working Scriptorium is checked by the
## caller); stops at the first one it can't pay (the player saves for it).
static func _buy_research(order: Array[String], done: Dictionary, res: Dictionary, party: Array, hp: Dictionary) -> void:
	var entry := _next_research(order, done)
	while entry and res["lore"] >= _research_cost(entry, party, hp):
		res["lore"] -= _research_cost(entry, party, hp)
		done[entry.id] = true
		if entry.effect != ResearchEntry.Effect.UNLOCK_BUILDING:
			_bonus[entry.effect] = float(_bonus.get(entry.effect, 0.0)) + entry.value
		entry = _next_research(order, done)


## ResourceManager.research_cost for the simulated party: the living heroes' research_discount
## (juego-36, Mente Analítica).
static func _research_cost(entry: ResearchEntry, party: Array, hp: Dictionary) -> int:
	var discount := 0.0
	for id: String in party:
		var passive := hero_data(id).passive
		if hp[id] > 0.0 and passive:
			discount += passive.research_discount
	return maxi(1, roundi(entry.cost * (1.0 - minf(discount, 0.9))))


## First entry of `order` not done whose prerequisite is (null = nothing left to buy).
static func _next_research(order: Array[String], done: Dictionary) -> ResearchEntry:
	for id: String in order:
		var entry := _research.get_entry(id) if _research else null
		if entry and not done.has(id) and (entry.prerequisite == "" or done.has(entry.prerequisite)):
			return entry
	return null


## Like ResourceManager.get_bonus for the run being simulated (0 outside the "research" what-if).
static func _b(effect: ResearchEntry.Effect) -> float:
	return float(_bonus.get(effect, 0.0))


static func ballesta_research_cost() -> int:
	for entry in (load("res://resources/research/research_config.tres") as ResearchConfig).entries:
		if entry.id == "ballesta":
			return entry.cost
	return 0


static func _alive(party: Array, hp: Dictionary) -> bool:
	return party.any(func(id: String) -> bool: return hp[id] > 0.0)


## Revealed rooms without light: where the game spawns (blocked room types not counted). At least 1.
static func _dark_rooms(obras: Dictionary, revealed: Dictionary) -> int:
	return maxi(1, revealed.keys().filter(func(id: String) -> bool: return not obras[id]["lit"]).size())


## `count` rolled types, plus the extras of EnemyManager._spawn_group (reliquia-50): while the wave is weaker than its
## budget, up to max_extra_per_room in each of `rooms` and `cap` in all.
static func _roll_wave(f: int, count: int, rng: RandomNumberGenerator, rooms: int = 0, cap: int = 0) -> Array[EnemyType]:
	var cfg := floor_config()
	var pool := cfg.enemy_pool(f)
	var out: Array[EnemyType] = []
	var strength := 0.0
	for i in count:
		var t := _roll_type(pool, f, rng)
		if t:
			out.append(t)
			strength += t.strength()
	var budget := cfg.door_roll.strength_budget(f) * count * cfg.mean_strength(f, _play["role_ratio"])
	for i in mini(rooms * cfg.door_roll.max_extra_per_room(f), cap - out.size()):
		var t := _roll_type(pool, f, rng)
		if t == null or strength + t.strength() > budget + 0.001:
			break
		out.append(t)
		strength += t.strength()
	return out


static func _roll_type(pool: EnemyPool, f: int, rng: RandomNumberGenerator) -> EnemyType:
	if pool and _play["role_ratio"]:
		var share: Array = _play["raider_share"]  # balance-51: measured share that is really born a raider (soak_runs raid)
		var ratio := float(share[f - 1]) if share.size() >= f else floor_config().raider_ratio(f)
		return pool.roll(rng, EnemyType.Role.RAIDER if rng.randf() < ratio else EnemyType.Role.HUNTER)
	return pool.roll(rng) if pool else null


## Round-robin over the living heroes; one that falls hands its unkilled enemies on. `room` = where it
## is fought (its Defensas and Pinchos, juego-41); tw += [HP the Obras took, HP taken]; a non-empty
## `relic` (the carried Relic's HP) loses damage_vs_relic per RELIC_TICK_SEC a raider stays in contact.
static func _fight(party: Array, levels: Dictionary, hp: Dictionary, wave: Array[EnemyType], f: int, rng: RandomNumberGenerator, damage: Array,
		room: Dictionary = {}, tw: Array = [0.0, 0.0], relic: Array = [], res: Dictionary = {}) -> void:
	var spikes := _room_spikes(room)
	var queue: Array[EnemyType] = []
	for healers in [false, true]:  # the Curanderos stay behind: fought last
		for t: EnemyType in wave:
			if (t.special == EnemyType.Special.HEALER) == healers:
				queue.append(t)
	var healing := 0.0  # personajes-46: HP/s the Curanderos give the rest of the wave while they stand
	for t: EnemyType in wave:
		if t.special == EnemyType.Special.HEALER:
			healing += t.heal_amount / maxf(t.heal_interval, 0.1)
	while not queue.is_empty():
		var alive := party.filter(func(id: String) -> bool: return hp[id] > 0.0)
		if alive.is_empty():
			return
		var shares := {}
		for i in queue.size():
			var id: String = alive[i % alive.size()]
			if not shares.has(id):
				shares[id] = []
			shares[id].append(queue[i])
		var tower_share := _room_dps(room, queue.size()) / alive.size()
		queue.clear()
		var mults := _team_mults(party, hp)
		var regen := _heal_rate(party, hp)
		for id: String in shares:
			var left: Array = shares[id]
			var hero := _cached_hero(id, levels[id])
			var speedup := mults[0] * float(hero["active_dps"]) / maxf(float(hero["dps"]), 0.001)
			var t := rng.randf() * float(_cached_duel(id, levels[id], left[0], f)["interval"])
			for i in left.size():
				var d := _cached_duel(id, levels[id], left[i], f)
				var enemy_hp := float(d["enemy_hp"])
				var left_hp := maxf(enemy_hp - spikes, 0.0)  # Pinchos on arrival
				var kill := int(d["hits_to_kill"]) * float(d["interval"]) / speedup * left_hp / enemy_hp
				if tower_share > 0.0 and kill > 0.0:  # the hero's kill rate + the towers' share of this enemy's HP
					kill = left_hp / (left_hp / kill + tower_share)
				if healing > 0.0 and kill > 0.0 and left[i].special != EnemyType.Special.HEALER:
					kill = left_hp / maxf(left_hp / kill - healing, 0.3 * left_hp / kill)
				tw[0] += enemy_hp - left_hp + tower_share * kill
				tw[1] += enemy_hp
				t += kill
				var exposure := maxf(t - float(d["interval"]) - float(d["approach"]), 0.0) if left_hp > 0.0 else 0.0
				if not relic.is_empty() and float(d["relic"]) > 0.0:
					_burn(relic, res, int(d["relic"]), exposure / RELIC_TICK_SEC)
				var hit := maxf(float(d["hit_taken"]) * mults[1] * exposure / Enemy.CONTACT_HIT_INTERVAL - regen * exposure, 0.0)
				damage[0] += minf(hit, hp[id])
				hp[id] -= hit
				if hp[id] <= 0.0:
					hp[id] = 0.0
					for j in range(i + 1, left.size()):
						queue.append(left[j])
					break
				if left[i].special == EnemyType.Special.HEALER:
					healing = maxf(healing - left[i].heal_amount / maxf(left[i].heal_interval, 0.1), 0.0)
				if not res.is_empty():
					res["iron"] += _kill_iron(id)


## reliquia-49: `hits` hits of `damage` on the Relic burn Brasas (FloorManager.relic_hit_cost, expectation:
## no rounding to whole hits); the last one breaks it. relic[0] = 0 then.
static func _burn(relic: Array, res: Dictionary, damage: int, hits: float) -> void:
	if hits <= 0.0:
		return
	res["embers"] = maxf(res["embers"] - floor_config().relic_hit_cost(damage) * hits, 0.0)
	if res["embers"] < 0.5:
		relic[0] = 0.0


static func _goes_for_relic(type: EnemyType) -> bool:
	return type.role == EnemyType.Role.RAIDER and type.damage_vs_relic > 0


## juego-44 ("relic_left"): a door wave's raiders go to the Relic left in the start room; only that room's
## Obras stop them (Pinchos on arrival, working Defensas from the door on). A raider takes
## RAID_ARRIVAL_SEC (measured) to its first hit and then hits the Relic at damage_vs_relic per RELIC_TICK_SEC until it dies
## or the Relic breaks. ponytail: the Defensas kill one raider at a time with all their dps (splash
## included). juego-45: the party is back after `back` s (relic_back_sec); a raider hits only until then and
## the ones still up are returned for the party to fight (Defensa damage before that is not carried over).
static func _raid_relic(wave: Array[EnemyType], f: int, room: Dictionary, relic: Array, tw: Array, res: Dictionary, back: float = INF) -> Array[EnemyType]:
	var raiders := wave.filter(_goes_for_relic)
	var left: Array[EnemyType] = []
	var spikes := _room_spikes(room)
	var dps := _room_dps(room, raiders.size())
	var t := 0.0
	for type: EnemyType in raiders:
		var e := enemy_stats(type, f)
		var enemy_hp := float(e["hp"])
		var left_hp := maxf(enemy_hp - spikes, 0.0)
		t += left_hp / dps if dps > 0.0 else (INF if left_hp > 0.0 else 0.0)
		var exposure := maxf(minf(t, back) - RAID_ARRIVAL_SEC[clampi(f, 1, FLOORS) - 1], 0.0)
		if exposure > 0.0 and relic[0] > 0.0:
			_burn(relic, res, int(e["relic"]), exposure / RELIC_TICK_SEC)
		if t > back and back < INF:
			left.append(type)
			continue
		tw[0] += enemy_hp - (0.0 if dps > 0.0 else left_hp)
		tw[1] += enemy_hp
	return left


static func _boss_fight(party: Array, levels: Dictionary, hp: Dictionary, boss: EnemyType, f: int, damage: Array, res: Dictionary, towers_dps: float = 0.0, tw: Array = [0.0, 0.0]) -> void:
	var stats := enemy_stats(boss, f)
	var boss_hp := float(stats["hp"])
	var charge := maxf(1.0, roundf(boss.charge_damage * floor_config().enemy_damage_multiplier(f) * boss.damage_mult * (difficulty.damage_mult if difficulty.scales_bosses else 1.0)))
	var in_contact := 1.0 - clampf(float(_play["dodge"]) * float(_play["dodge_sec"]) / maxf(boss.charge_cooldown, 0.1), 0.0, 1.0)
	while boss_hp > 0.001 and _alive(party, hp):  # float leftovers would loop on ever-smaller steps
		var dps := towers_dps
		var mults := _team_mults(party, hp)
		var per_sec := {}
		var t := INF
		for id: String in party:
			if hp[id] > 0.0:
				var hero := _cached_hero(id, levels[id])
				dps += float(hero["active_dps"]) * mults[0] * in_contact
				var touch := float(stats["contact"]) * (1.0 - float(hero["reduction_pct"]))
				var dash := charge
				if int(hero["armor"]) > 0:  # flat armor: off every hit, at least 1 (the Embestida goes through take_hit too)
					touch = maxf(1.0, roundf(touch) - int(hero["armor"]))
					dash = maxf(1.0, dash - int(hero["armor"]))
				per_sec[id] = maxf((touch / Enemy.CONTACT_HIT_INTERVAL * in_contact + dash * (1.0 - float(_play["dodge"])) / maxf(boss.charge_cooldown, 0.1)) * mults[1] - _heal_rate(party, hp), 0.05)
				t = minf(t, hp[id] / maxf(per_sec[id], 0.01))
		t = minf(t, boss_hp / maxf(dps, 0.01))
		boss_hp -= dps * t
		tw[0] += towers_dps * t
		tw[1] += dps * t
		for id: String in per_sec:
			var taken := minf(per_sec[id] * t, hp[id])
			hp[id] -= taken
			damage[0] += taken
			if hp[id] <= 0.001:
				hp[id] = 0.0
		_revive_downed(party, levels, hp, res, f)


## Rooms on the shortest corridor path (both ends included).
static func _room_path(layout: MapLayout, from: String, to: String) -> Array[String]:
	var prev := {from: ""}
	var frontier: Array[String] = [from]
	while not frontier.is_empty():
		var at: String = frontier.pop_front()
		if at == to:
			break
		for c in layout.corridors:
			var other := c.room_b if c.room_a == at else (c.room_a if c.room_b == at else "")
			if other != "" and not prev.has(other):
				prev[other] = at
				frontier.append(other)
	var path: Array[String] = []
	var cur := to
	while cur != "" and prev.has(cur):
		path.push_front(cur)
		cur = prev[cur]
	return path


static func to_csv(rows: Array[Dictionary]) -> String:
	if rows.is_empty():
		return ""
	var keys: Array = rows[0].keys()
	var lines: Array[String] = [",".join(keys)]
	for row in rows:
		var cells: Array[String] = []
		for key in keys:
			cells.append(str(row[key]))
		lines.append(",".join(cells))
	return "\n".join(lines) + "\n"


static func to_markdown(rows: Array[Dictionary]) -> String:
	if rows.is_empty():
		return ""
	var keys: Array = rows[0].keys()
	var lines: Array[String] = ["| " + " | ".join(keys) + " |", "|" + "---|".repeat(keys.size())]
	for row in rows:
		var cells: Array[String] = []
		for key in keys:
			cells.append(str(row[key]))
		lines.append("| " + " | ".join(cells) + " |")
	return "\n".join(lines) + "\n"
