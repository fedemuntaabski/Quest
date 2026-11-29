extends CharacterBody2D
class_name Enemy

## Enemy: minimal DotE-style enemy. No real pathfinding — an AiTimer re-
## evaluates a target zone periodically and glides the whole revealed-only
## path there via EnemyMoveAction (same graph RoomManager/PlayerActionController
## already use). Owns a tiny self-contained HP block mirroring
## CharacterStats.take_damage's clamp/signal shape.

enum Variant { SWARM, SAPPER, HUNTER }
enum State { MOVING, ATTACKING }

const VARIANT_CONFIG := {
	Variant.SWARM: {"hp": 6, "speed": 500.0, "ai_interval": 1.2, "contact_damage": 2},
	Variant.SAPPER: {"hp": 10, "speed": 380.0, "damage_per_tick": 3, "ai_interval": 2.0, "contact_damage": 1},
	Variant.HUNTER: {"hp": 8, "speed": 400.0, "ai_interval": 1.2, "contact_damage": 3},
}

const DEFAULT_ATTACK_DAMAGE := 2
## Seconds between contact-damage ticks against the hero (HitboxComponent).
const CONTACT_HIT_INTERVAL := 1.0

## Contact Hitbox reaches this much past the body (px), like the old 14 -> 24.
const CONTACT_REACH := 10.0
## Slot ring (px) around the point an enemy closes in on.
## personajes-46: enemies closing on a hero stand on RING_ANGLES at RING_RADIUS around it, above and below
## the heroes' row (PartyConfig.sprite_offset spreads them sideways), so everyone stays visible. 42 px
## keeps the contact hitbox reaching the hero (body radii ~13 + reach 10 + hero ~22 = 45 px).
const RING_RADIUS := 42.0
const RING_ANGLES := [90.0, -90.0, 55.0, 125.0, -60.0, -120.0, 30.0, 150.0]
const RAIDER_TINT := Color(1.0, 0.72, 0.66)

signal died(enemy: Enemy)


## Base stats of `p_type`: its own override when >= 0, else its behavior's
## VARIANT_CONFIG entry. Single source for Enemy, EnemyManager and BalanceSim.
static func resolved_hp(p_type: EnemyType) -> int:
	return p_type.base_hp if p_type.base_hp >= 0 else int(VARIANT_CONFIG[p_type.behavior]["hp"])


static func resolved_speed(p_type: EnemyType) -> float:
	return p_type.base_speed if p_type.base_speed >= 0.0 else float(VARIANT_CONFIG[p_type.behavior]["speed"])


## Hero contact damage per hit (damage_vs_heroes wins over contact_damage).
static func resolved_contact_damage(p_type: EnemyType) -> int:
	if p_type.damage_vs_heroes > 0:
		return p_type.damage_vs_heroes
	return p_type.contact_damage if p_type.contact_damage >= 0 else int(VARIANT_CONFIG[p_type.behavior]["contact_damage"])


static func resolved_building_damage(p_type: EnemyType) -> int:
	if p_type.building_damage >= 0:
		return p_type.building_damage
	return int(VARIANT_CONFIG[p_type.behavior].get("damage_per_tick", DEFAULT_ATTACK_DAMAGE))

@onready var visual: CharacterVisual = $Visual
@onready var ai_timer: Timer = $AiTimer
@onready var attack_timer: Timer = $AttackTimer
@onready var hurtbox: HurtboxComponent = $Hurtbox
@onready var hitbox: HitboxComponent = $Hitbox
@onready var selector: TargetSelector = $TargetSelector

@export var attack_speed: float = 1.0
var attack_damage: int = DEFAULT_ATTACK_DAMAGE

var current_state: State = State.MOVING
var target_building: Node2D = null
var variant: Variant
## Art + stat multipliers (null = plain variant, no art). Set by configure().
var type: EnemyType
var role: EnemyType.Role = EnemyType.Role.HUNTER
var aggro_range: float = 320.0
var attack_range: float = 40.0
var relic_damage: int = 0
var current_zone_id: String = ""
var max_hp: int = 0
var current_hp: int = 0
var _slowed_until_msec: int = 0
var _moving: bool = false
## Zone the current trip was planned for (see goal_changed()).
var _active_goal: String = ""
## True only when HP reached 0 through take_damage (hero or defense). Freeing the
## node (floor change) never sets it nor emits `died`: the bestiary counts kills by this.
var killed_by_damage: bool = false
var target_relic: Relic = null
## Ring slot (set by EnemyManager, consecutive) so enemies converging on a point spread out.
var slot: int = 0
## Floor x room x type damage multiplier (bosses scale their charge with it).
var dmg_multiplier: float = 1.0
## progresion-10: a BossBrain dash is running (the AI stays put meanwhile).
var charging: bool = false
var boss_brain: BossBrain


func _ready() -> void:
	hurtbox.hurt.connect(_on_hurt)
	hitbox.hit_landed.connect(_on_contact_landed)


## Call after add_child(): global_position needs the node in the tree.
func setup(start_position: Vector2) -> void:
	global_position = start_position


## Multipliers come from FloorManager (per-floor difficulty scaling); `p_type`
## (EnemyType) overrides the behaviour variant and stacks its own multipliers.
func configure(p_variant: Variant, p_zone_id: String, hp_multiplier: float = 1.0, damage_multiplier: float = 1.0, p_type: EnemyType = null) -> void:
	type = p_type
	variant = p_type.behavior as Variant if p_type else p_variant
	current_zone_id = p_zone_id
	if p_type:
		hp_multiplier *= p_type.hp_mult
		damage_multiplier *= p_type.damage_mult
	dmg_multiplier = damage_multiplier

	var cfg: Dictionary = VARIANT_CONFIG[variant]
	var base_hp := resolved_hp(p_type) if p_type else int(cfg["hp"])
	max_hp = maxi(1, roundi(base_hp * hp_multiplier))
	current_hp = max_hp

	_apply_visual()
	if not Net.is_authority():  # coop-12: a client puppet: drawn from snapshots, no AI or hits
		hitbox.set_active(false)
		if p_type and p_type.role == EnemyType.Role.RAIDER:
			role = p_type.role
		return

	ai_timer.wait_time = float(cfg.get("ai_interval", 1.5))
	ai_timer.one_shot = false
	if not ai_timer.timeout.is_connected(_on_ai_tick):  # configure() can run twice (re-roll)
		ai_timer.timeout.connect(_on_ai_tick)
	ai_timer.start()

	var contact_damage := int(cfg.get("contact_damage", 1))
	var building_damage := int(cfg.get("damage_per_tick", DEFAULT_ATTACK_DAMAGE))
	if p_type:
		role = p_type.role
		aggro_range = p_type.aggro_range
		attack_range = p_type.attack_range
		relic_damage = maxi(1, roundi(p_type.damage_vs_relic * damage_multiplier)) if p_type.damage_vs_relic > 0 else 0
		contact_damage = resolved_contact_damage(p_type)
		building_damage = resolved_building_damage(p_type)
	hitbox.configure(maxi(1, roundi(contact_damage * damage_multiplier)), CONTACT_HIT_INTERVAL)
	selector.setup(self, p_type.get_target_profile() if p_type else TargetProfile.derive(role, variant))
	if not selector.target_lost.is_connected(_on_target_lost):
		selector.target_lost.connect(_on_target_lost)
	if selector.profile.reeval_sec > 0.0:
		ai_timer.wait_time = selector.profile.reeval_sec

	attack_damage = maxi(1, roundi(building_damage * damage_multiplier))
	attack_timer.wait_time = attack_speed
	attack_timer.one_shot = false
	if not attack_timer.timeout.is_connected(_perform_attack):
		attack_timer.timeout.connect(_perform_attack)
	if p_type and p_type.is_boss and boss_brain == null:
		boss_brain = BossBrain.new()
		boss_brain.name = "BossBrain"
		boss_brain.setup(self)
		add_child(boss_brain)


## Contact hit on a hero: sparks in the enemy palette (the hero's own flash is Player's).
func _on_contact_landed(target: HurtboxComponent, _amount: int) -> void:
	if is_instance_valid(target):
		visual.lunge(global_position.direction_to(target.global_position))
	var vfx := ManagerLocator.get_vfx_manager()
	if vfx and is_instance_valid(target):
		vfx.play(&"hit_sparks", target.global_position, vfx.config.enemy_hit_color)


## Hurtbox hits only come from heroes (defenses call take_damage directly).
func _on_hurt(amount: int) -> void:
	selector.note_hit_by_hero()
	take_damage(amount)


func take_damage(amount: int) -> void:
	if not is_alive():
		return
	current_hp = maxi(current_hp - maxi(amount, 0), 0)
	if current_hp > 0:
		visual.play_hit()
		visual.knockback(_away_from_nearest_hero())
		queue_redraw()
	if current_hp <= 0:
		_die_from_damage()


## Unit vector from the closest living hero to this enemy (knockback direction).
func _away_from_nearest_hero() -> Vector2:
	var best := INF
	var dir := Vector2.ZERO
	for hero in ManagerLocator.get_heroes():
		if not hero.stats.is_alive():
			continue
		var d := global_position.distance_squared_to(hero.global_position)
		if d < best:
			best = d
			dir = hero.global_position.direction_to(global_position)
	return dir


## HP bar over the head (heroes-9), only once damaged; HUD HealthBarStyle colors.
const HP_BAR_SIZE := Vector2(28, 4)
const HP_BAR_STYLE: HealthBarStyle = preload("res://resources/ui/health_bar_style.tres")


func is_hp_bar_visible() -> bool:
	return is_alive() and current_hp < max_hp


func _draw() -> void:
	if not is_hp_bar_visible():
		return
	var ratio := HealthBarStyle.ratio_of(current_hp, max_hp)
	var top := visual.position.y - visual.body_size().y - 16.0 if visual.visible else -40.0  # above the raider diamond
	var rect := Rect2(Vector2(-HP_BAR_SIZE.x * 0.5, top - HP_BAR_SIZE.y), HP_BAR_SIZE)
	draw_rect(rect.grow(1.0), HP_BAR_STYLE.background_color)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x * ratio, rect.size.y)), HP_BAR_STYLE.color_for(ratio))


## The only path that emits `died` (hero hit, defense shot). Kill counters rely on it.
func _die_from_damage() -> void:
	killed_by_damage = true
	QuestLogger.debug(QuestLogger.Category.ENEMY, "Enemy '%s' died in zone '%s'." % [Variant.keys()[variant], current_zone_id])
	var vfx := ManagerLocator.get_vfx_manager()
	if vfx:
		vfx.play(&"death_dust", global_position, vfx.config.dust_color)
		vfx.play(&"enemy_death", global_position + Vector2(0.0, -visual.body_size().y * 0.5))  # personajes-46: the wisp
	visual.spawn_corpse(get_parent())
	died.emit(self)
	queue_free()


func is_alive() -> bool:
	return current_hp > 0


func apply_slow(duration: float) -> void:
	_slowed_until_msec = game_msec() + int(duration * 1000)


## Game-time clock (ms): EnemyManager adds its (time_scale-scaled) frame delta, so it is
## frozen in the tactical pause and doubled at 2x, unlike Time.get_ticks_msec().
## Slow and retaliation windows use it.
static var game_time_msec: float = 0.0


static func game_msec() -> int:
	return int(game_time_msec)


## Speed factor while slowed: the Trap's catalog slow_factor.
static func slow_factor() -> float:
	return float(Building.CATALOG[Building.BuildingType.BRASERO]["slow_factor"])


func current_speed() -> float:
	var base_speed := float(VARIANT_CONFIG[variant]["speed"])
	if type:
		base_speed = resolved_speed(type) * type.speed_mult
	return base_speed * slow_factor() if game_msec() < _slowed_until_msec else base_speed


## Sprite from the EnemyType; body, hurtbox and contact hitbox follow its drawn
## size (their shape resources are shared by every Enemy instance: duplicate).
## Hitbox damage/interval are untouched.
func _apply_visual() -> void:
	if type == null or type.sprite_frames == null:
		visual.visible = false
		return
	visual.setup(type.sprite_frames, type.visual_scale)
	if type.role == EnemyType.Role.RAIDER:
		_mark_as_raider()
	var radius := visual.fit_radius()
	var center := visual.body_center()
	for path in ["CollisionShape2D", "Hurtbox/CollisionShape2D", "Hitbox/CollisionShape2D"]:
		var collision := get_node(path) as CollisionShape2D
		var circle := collision.shape.duplicate() as CircleShape2D
		circle.radius = radius + (CONTACT_REACH if path.begins_with("Hitbox") else 0.0)
		collision.shape = circle
		collision.position = center


## Raiders: reddish tint + a red diamond over the head (hunters stay plain).
func _mark_as_raider() -> void:
	visual.modulate = RAIDER_TINT
	var marker := Polygon2D.new()
	marker.name = "RaiderMarker"
	marker.polygon = PackedVector2Array([Vector2(0, -6), Vector2(5, 0), Vector2(0, 6), Vector2(-5, 0)])
	marker.color = QuestPalette.BLOOD_LIGHT
	marker.position = visual.position + Vector2(0.0, -visual.body_size().y - 8.0)
	add_child(marker)


## Called by EnemyMoveAction each time the enemy reaches a zone center.
func on_zone_entered(zone_id: String) -> void:
	if current_state == State.ATTACKING or not is_alive():
		return
	var room_manager := ManagerLocator.get_room_manager()
	if room_manager == null or room_manager.get_zone_kind(zone_id) != "room" or selector.is_raiding():
		return
	var building := selector.pick_building_in_room(room_manager.get_zone_node(zone_id))
	if building == null:
		return
	target_building = building
	current_state = State.ATTACKING
	attack_timer.start()
	if not _moving:  # mid-trip: _pursue_zone closes in once the trip ends
		_close_in_on_building()


## heroes-48: walks up to the Obra it attacks (a free ring place within attack_range); it hits only there.
func _close_in_on_building() -> void:
	if _moving or charging or not _target_is_valid() or _building_in_range():
		return
	_moving = true
	var spot := _ring_spot(target_building.global_position, minf(RING_RADIUS, attack_range * 0.8))
	await EnemyMoveAction.new(self, [spot] as Array[Vector2], [current_zone_id] as Array[String]).execute()
	if not is_instance_valid(self):
		return
	_moving = false
	if current_state == State.MOVING:  # it fell (or the target changed) on the way
		_on_ai_tick()


func _building_in_range() -> bool:
	return global_position.distance_to(target_building.global_position) <= attack_range


func _perform_attack() -> void:
	if target_relic != null:
		if not (selector.is_raiding() and _relic_in_range()):
			_resume_moving()
			return
		target_relic.take_damage(relic_damage)
		return
	if not _target_is_valid():
		_resume_moving()
		return
	if not _building_in_range():
		_close_in_on_building()
		return
	var building_pos := target_building.global_position
	target_building.take_damage(attack_damage)
	var vfx := ManagerLocator.get_vfx_manager()
	if vfx:
		vfx.play(&"hit_sparks", building_pos, vfx.config.enemy_hit_color)
	if not _target_is_valid():
		_resume_moving()


func _target_is_valid() -> bool:
	return is_instance_valid(target_building) and (target_building as Building).is_active


func _resume_moving() -> void:
	attack_timer.stop()
	target_building = null
	target_relic = null
	current_state = State.MOVING
	_on_ai_tick()


func is_moving() -> bool:
	return _moving


func _on_ai_tick() -> void:
	if _moving or charging or current_state == State.ATTACKING or not is_alive():
		return
	var room_manager := ManagerLocator.get_room_manager()
	if room_manager == null:
		return
	# Buildings in the current room (built later, or a second one after a kill)
	# are only scanned on arrival otherwise.
	on_zone_entered(current_zone_id)
	if current_state == State.ATTACKING:
		return
	selector.note_blocking_hero()
	if _try_attack_relic():
		return

	selector.reevaluate(&"tick")
	var goal := selector.current.zone_id if selector.current else ""
	_active_goal = goal
	await _pursue_zone(room_manager, goal, selector.goal_point(goal))
	if is_instance_valid(self):
		_try_attack_relic()


## The thing it was after died or was destroyed: stop hitting it and pick anew now.
func _on_target_lost(old: Target) -> void:
	if not is_alive():
		return
	if current_state == State.ATTACKING and old != null and old.node != null and old.node == target_building:
		_resume_moving()
	elif current_state == State.MOVING:
		_on_ai_tick()


## True when the zone this enemy wants changed since its current trip began;
## EnemyMoveAction checks it after each leg so a trip is re-planned mid-path.
func goal_changed() -> bool:
	var room_manager := ManagerLocator.get_room_manager()
	return room_manager != null and selector.goal_zone(room_manager) != _active_goal


func _relic_in_range() -> bool:
	var relic := ManagerLocator.get_relic()
	return relic != null and relic.is_alive() and global_position.distance_to(relic.get_target_position()) <= attack_range


func _try_attack_relic() -> bool:
	if not (selector.is_raiding() and relic_damage > 0 and _relic_in_range()):
		return false
	target_relic = ManagerLocator.get_relic()
	current_state = State.ATTACKING
	attack_timer.start()
	return true


## Glides to `target_zone_id`, then (if `point` is given and farther than
## attack_range) to a spot on a small ring around it so several enemies spread out.
func _pursue_zone(room_manager: RoomManager, target_zone_id: String, point: Vector2 = Vector2.INF) -> void:
	if target_zone_id == "":
		return
	var waypoints: Array[Vector2] = []
	var zone_ids: Array[String] = []
	if target_zone_id != current_zone_id:
		var path := room_manager.find_zone_path(current_zone_id, target_zone_id)
		if path.size() < 2:
			return
		for step_id in path.slice(1):
			waypoints.append(room_manager.get_center(step_id))
			zone_ids.append(step_id)
	var standoff := type.shot_range * RANGED_STANDOFF if type and type.special == EnemyType.Special.RANGED else 0.0
	if point != Vector2.INF and standoff > 0.0:
		var from: Vector2 = waypoints[-1] if not waypoints.is_empty() else global_position
		if from.distance_to(point) > standoff:
			waypoints.append(_ring_spot(point + point.direction_to(from) * standoff))
			zone_ids.append(target_zone_id)
	elif point != Vector2.INF and (not waypoints.is_empty() or global_position.distance_to(point) > attack_range):
		waypoints.append(_ring_spot(point))
		zone_ids.append(target_zone_id)
	if waypoints.is_empty():
		return

	_moving = true
	var action := EnemyMoveAction.new(self, waypoints, zone_ids)
	await action.execute()
	if not is_instance_valid(self):
		return
	_moving = false

	_check_trap_in_current_room(room_manager)
	if current_state == State.ATTACKING and target_relic == null and is_alive():
		_close_in_on_building()


## personajes-46: a RANGED enemy stops this share of its shot_range short of the point it chases.
const RANGED_STANDOFF := 0.6
const SHOT_SPEED := 420.0
const SHOT_COLOR := Color(1.0, 0.62, 0.2)
const HEAL_COLOR := Color(0.55, 0.9, 0.45)
var _special_left: float = 0.0


## RANGED / HEALER (EnemyType.special) on game time; host only (clients get the HP from snapshots).
func _process(delta: float) -> void:
	if type == null or type.special == EnemyType.Special.NONE or charging or not is_alive() or not Net.is_authority():
		return
	_special_left -= delta
	if _special_left > 0.0:
		return
	if type.special == EnemyType.Special.RANGED:
		_special_left = type.shot_interval if _shoot() else 0.25
	else:
		_special_left = type.heal_interval
		_heal_allies()


## Shoots the nearest living hero within shot_range. False = nobody in range.
func _shoot() -> bool:
	var target: Player = null
	var best := type.shot_range
	for hero in ManagerLocator.get_heroes():
		var d := global_position.distance_to(hero.global_position)
		if hero.stats.is_alive() and d <= best:
			best = d
			target = hero
	if target == null:
		return false
	var damage := maxi(1, roundi(type.shot_damage * dmg_multiplier))
	visual.lunge(global_position.direction_to(target.global_position))
	Projectile.fire(get_parent(), to_global(visual.body_center()), target.hurtbox, hitbox, damage, SHOT_SPEED, SHOT_COLOR)
	return true


## Heals every other wounded enemy within heal_radius (never above its max HP).
func _heal_allies() -> void:
	var vfx := ManagerLocator.get_vfx_manager()
	for node in get_tree().get_nodes_in_group("enemies"):
		var ally := node as Enemy
		if ally == null or ally == self or not ally.is_alive() or ally.current_hp >= ally.max_hp \
				or global_position.distance_to(ally.global_position) > type.heal_radius:
			continue
		ally.current_hp = mini(ally.current_hp + type.heal_amount, ally.max_hp)
		ally.queue_redraw()
		if vfx:
			vfx.play(&"heal_glow", ally.global_position, HEAL_COLOR)


## heroes-47: place this enemy heads for around `point` (its hero's body): the one it already holds if
## still free, else the first RING_ANGLES place (second lap turned 17°) at least RING_GAP px from every
## other enemy's place (or body) and every hero's body; none free = the roomiest one.
const RING_GAP := 30.0
var ring_spot := Vector2.INF


func _ring_spot(point: Vector2, radius: float = RING_RADIUS) -> Vector2:
	var taken: Array[Vector2] = []
	for node in get_tree().get_nodes_in_group("enemies"):
		var other := node as Enemy
		if other and other != self and other.is_alive():
			taken.append(other.ring_spot if other.ring_spot != Vector2.INF else other.global_position)
	for hero in ManagerLocator.get_heroes():
		taken.append(hero.body_position())
	var candidates: Array[Vector2] = []
	if ring_spot != Vector2.INF and absf(ring_spot.distance_to(point) - radius) < 2.0:
		candidates.append(ring_spot)
	for lap in 2:
		for angle in RING_ANGLES:
			candidates.append(point + Vector2.from_angle(deg_to_rad(float(angle) + lap * 17.0)) * radius)
	var best := candidates[0]
	var best_gap := -1.0
	for spot in candidates:
		var gap := INF
		for other_spot in taken:
			gap = minf(gap, other_spot.distance_to(spot))
		if gap >= RING_GAP:
			best = spot
			break
		if gap > best_gap:
			best = spot
			best_gap = gap
	ring_spot = best
	return best


func _check_trap_in_current_room(room_manager: RoomManager) -> void:
	var group_id := room_manager.get_group_id(current_zone_id)
	var slowed := false
	var spiked := false
	for building in room_manager.get_buildings_in_group(group_id):
		if not building.is_trap() or not building.is_working():
			continue
		var cfg: Dictionary = Building.CATALOG[building.building_type]
		if building.building_type == Building.BuildingType.BRASERO and not slowed:
			slowed = true
			apply_slow(float(cfg["slow_duration"]))
		elif building.building_type == Building.BuildingType.PINCHOS and not spiked:
			spiked = true  # one spiked trap hurts once per arrival, extra ones don't stack
			take_damage(int(cfg["spike_damage"]))
		else:
			continue
		building.pulse()
		var vfx := ManagerLocator.get_vfx_manager()
		if vfx and is_alive():
			vfx.play(&"hit_sparks", global_position, vfx.config.dust_color)
