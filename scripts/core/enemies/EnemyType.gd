extends Resource
class_name EnemyType

## EnemyType: one spawnable enemy — art + stat multipliers over an Enemy.Variant
## behaviour. Listed in EnemyPools (FloorConfig.enemy_pools) so each floor's
## roster is data. Multipliers stack with the floor's and Elite rooms'.

@export var id: String = ""
@export var display_name: String = ""
## Enemy.Variant value: 0 Swarm, 1 Sapper, 2 Hunter (AI + base stats in Enemy.VARIANT_CONFIG).
## An int (not the enum) so this Resource doesn't depend on Enemy.
@export_enum("Swarm", "Sapper", "Hunter") var behavior: int = 0
@export var sprite_frames: SpriteFrames
@export var hp_mult: float = 1.0
@export var damage_mult: float = 1.0
@export var speed_mult: float = 1.0
## On top of ArtConfig.ART_SCALE (e.g. 1.5 for a boss-sized Tiny Creature).
@export var visual_scale: float = 1.0

@export_group("Bestiary")
## Short flavor text (<= 2 lines), shown once the enemy was killed.
@export_multiline var description: String = ""
## Shown at mastery (3 kills).
@export_multiline var lore: String = ""
@export var bestiary_order: int = 0

@export_group("Base stats")
## -1 = the behavior's default in Enemy.VARIANT_CONFIG (resolved by Enemy.resolved_*()).
## Floor / room-type / *_mult multipliers still stack on top.
@export var base_hp: int = -1
@export var base_speed: float = -1.0
## Contact damage to heroes per hit (overridden by damage_vs_heroes when > 0).
@export var contact_damage: int = -1
## Damage per AttackTimer tick to buildings.
@export var building_damage: int = -1

@export_group("Role")
## HUNTER chases heroes; RAIDER ignores them and goes for the Relic. Decides the
## destination; `behavior` keeps deciding base stats (and the Sapper's building hunt).
enum Role { HUNTER, RAIDER }
@export var role: Role = Role.HUNTER
## HUNTER: heroes closer than this (px) are chased directly.
@export var aggro_range: float = 320.0
## Distance (px) at which the target (hero / Relic) counts as in range.
@export var attack_range: float = 40.0
## 0 = the variant's contact_damage (current stats untouched); >0 overrides it.
@export var damage_vs_heroes: int = 0
## Damage per AttackTimer tick to the Relic (RAIDER only).
@export var damage_vs_relic: int = 0

@export_group("Special")
## personajes-46: what it does besides walking and hitting on contact.
## RANGED shoots a Projectile at the nearest living hero within shot_range every shot_interval
## (and stops at shot_range * RANGED_STANDOFF from its target); HEALER heals heal_amount HP to every
## wounded enemy within heal_radius every heal_interval.
enum Special { NONE, RANGED, HEALER }
@export var special: Special = Special.NONE
@export var shot_range: float = 0.0
## Per shot, before the floor x type damage multipliers.
@export var shot_damage: int = 0
@export var shot_interval: float = 1.5
@export var heal_amount: int = 0
@export var heal_interval: float = 2.0
@export var heal_radius: float = 0.0

@export_group("Targeting")
## What it goes for. null = derived from `role`/`behavior` (TargetProfile.derive).
@export var target_profile: TargetProfile


@export_group("Boss")
## progresion-10: guards the exit room (FloorTheme.boss); BossBrain runs its pattern
## and the victory waits for its death. Ignores the enemy cap; special bestiary card.
@export var is_boss: bool = false
## 0 = minijefe, 1 = jefe final (labels only).
@export_enum("Minijefe", "Jefe") var boss_tier: int = 0
## 2 = a second phase below boss_phase2_pct HP (summons start there).
@export var boss_phases: int = 1
@export var boss_phase2_pct: float = 0.5
## Embestida: telegraphed lunge at the nearest hero within charge_range; hurts
## every hero within charge_radius of the aimed point (dodgeable by moving).
@export var charge_cooldown: float = 6.0
@export var charge_range: float = 300.0
@export var charge_radius: float = 72.0
@export var charge_damage: int = 6
## Invocación (phase 2): summon_count of summon_type every summon_cooldown.
@export var summon_type: EnemyType
@export var summon_count: int = 0
@export var summon_cooldown: float = 10.0
## Pattern text for the bestiary card.
@export_multiline var boss_pattern: String = ""


func get_target_profile() -> TargetProfile:
	return target_profile if target_profile else TargetProfile.derive(role, behavior)


## reliquia-50: how hard it is to face, HP x damage of one hit (its shot if it shoots), without floor multipliers.
## load(): this Resource doesn't depend on Enemy at parse time (see `behavior`).
func strength() -> float:
	var enemy: GDScript = load("res://scripts/entities/Enemy.gd")
	var hit: int = shot_damage if special == Special.RANGED else int(enemy.resolved_contact_damage(self))
	return maxf(enemy.resolved_hp(self) * hp_mult * hit * damage_mult, 0.1)
