extends Resource
class_name ItemData

## ItemData: un objeto (arma, armadura, consumible, talismán). Equipo (arma,
## armadura, talismán) suma `modifiers` a su portador mientras está equipado
## (PartyInventory -> PlayerStats, tercera capa base -> nivel -> equipo).
## Los consumibles no tienen modifiers: se gastan y aplican `consumable_effect`
## (InventoryComponent). `modifiers` usa solo stats que ya existen: hp (vida
## máx.), attack_damage, attack_interval (delta en segundos, negativo = más
## rápido), attack_range (px) y armor (juego-24: armadura plana, se resta de cada
## golpe recibido, mínimo 1; HeroAbilities.incoming_damage). Los .tres de resources/items/ los genera
## tools/build_items.gd y se pueden editar a mano.

enum Slot { WEAPON, ARMOR, CONSUMABLE, TALISMAN }
enum Rarity { COMMON, UNCOMMON, RARE, EPIC, LEGENDARY }
enum ConsumableEffect {
	NONE,
	HEAL_HP,            ## cura `effect_value` de vida
	ATTACK_BUFF_TIMED,  ## daño x(1 + value) durante `effect_duration` s
	SPEED_BUFF_TIMED,   ## intervalo de ataque x(1 - value) durante `effect_duration` s
}

const MODIFIER_KEYS := ["hp", "attack_damage", "attack_interval", "attack_range", "armor"]
const SLOT_LABELS := {Slot.WEAPON: "Arma", Slot.ARMOR: "Armadura", Slot.CONSUMABLE: "Consumible", Slot.TALISMAN: "Talismán"}
## reliquia-49: frame color and icon of each slot type (EquipmentSection, Bestiary's Objetos tab).
const SLOT_COLORS := {Slot.WEAPON: Color(0.88, 0.4, 0.32), Slot.ARMOR: Color(0.45, 0.65, 0.92), Slot.CONSUMABLE: Color(0.45, 0.8, 0.45), Slot.TALISMAN: Color(0.72, 0.5, 0.9)}
const SLOT_ICONS := {
	Slot.WEAPON: preload("res://assets/art/own/slots/weapon.png"), Slot.ARMOR: preload("res://assets/art/own/slots/armor.png"),
	Slot.CONSUMABLE: preload("res://assets/art/own/slots/consumable.png"), Slot.TALISMAN: preload("res://assets/art/own/slots/talisman.png")}
const RARITY_LABELS := {Rarity.COMMON: "Común", Rarity.UNCOMMON: "Poco común", Rarity.RARE: "Raro", Rarity.EPIC: "Épico", Rarity.LEGENDARY: "Legendario"}
const RARITY_COLORS := {
	Rarity.COMMON: Color(0.8, 0.78, 0.72),
	Rarity.UNCOMMON: Color(0.45, 0.8, 0.45),
	Rarity.RARE: Color(0.4, 0.6, 0.95),
	Rarity.EPIC: Color(0.7, 0.45, 0.9),
	Rarity.LEGENDARY: Color(0.95, 0.7, 0.25),
}

@export var id: String = ""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var icon: Texture2D
@export var slot: Slot = Slot.WEAPON
@export var rarity: Rarity = Rarity.COMMON
@export var modifiers: Dictionary = {}
## Vacío = cualquier héroe; si no, ids de CharacterData que pueden llevarlo.
@export var allowed_heroes: Array[String] = []
@export var stackable: bool = false
@export var max_stack: int = 1

@export_group("Consumible")
@export var consumable_effect: ConsumableEffect = ConsumableEffect.NONE
@export var effect_value: float = 0.0
@export var effect_duration: float = 0.0
## Segundos de espera (tiempo de juego) antes de que ese héroe use otro consumible igual.
@export var use_cooldown: float = 0.0


func is_consumable() -> bool:
	return slot == Slot.CONSUMABLE


## calidad-13, colorblind mode: a lightness ramp (dark grey -> white-gold) instead
## of hues, and a shape per rarity so color is never the only cue.
const RARITY_COLORS_CB := {
	Rarity.COMMON: Color(0.55, 0.55, 0.55),
	Rarity.UNCOMMON: Color(0.34, 0.71, 0.91),
	Rarity.RARE: Color(0.0, 0.45, 0.70),
	Rarity.EPIC: Color(0.80, 0.47, 0.65),
	Rarity.LEGENDARY: Color(0.94, 0.89, 0.26),
}
const RARITY_SHAPES := {Rarity.COMMON: "●", Rarity.UNCOMMON: "■", Rarity.RARE: "▲", Rarity.EPIC: "◆", Rarity.LEGENDARY: "★"}


func color() -> Color:
	return RARITY_COLORS_CB[rarity] if Accessibility.colorblind else RARITY_COLORS[rarity]


## Rarity shape glyph, shown on item frames in colorblind mode ("" otherwise).
func shape() -> String:
	return RARITY_SHAPES[rarity] if Accessibility.colorblind else ""


## "Espada (Raro)", with the rarity shape in front in colorblind mode.
func rarity_label() -> String:
	var text := "%s (%s)" % [display_name, RARITY_LABELS[rarity]]
	return "%s %s" % [shape(), text] if Accessibility.colorblind else text


## "+10 Vida · +2 Daño · -0.10 s Intervalo · +20 px Alcance"
func describe_modifiers() -> String:
	return format_modifiers(modifiers)


## What equipping this one instead of `old` (may be null) changes, same format.
func describe_change_from(old: ItemData) -> String:
	var delta := {}
	for key: String in MODIFIER_KEYS:
		var change := float(modifiers.get(key, 0)) - (float(old.modifiers.get(key, 0)) if old else 0.0)
		if not is_zero_approx(change):
			delta[key] = change
	return format_modifiers(delta)


## Modifier dictionary (keys of MODIFIER_KEYS) as text; also used for a hero's equipment total.
static func format_modifiers(mods: Dictionary) -> String:
	var parts: Array[String] = []
	if mods.has("hp"):
		parts.append("%+d Vida" % int(mods["hp"]))
	if mods.has("attack_damage"):
		parts.append("%+d Daño" % int(mods["attack_damage"]))
	if mods.has("attack_interval"):
		parts.append("%+.2f s Intervalo" % float(mods["attack_interval"]))
	if mods.has("attack_range"):
		parts.append("%+d px Alcance" % int(mods["attack_range"]))
	if mods.has("armor"):
		parts.append("%+d Armadura" % int(mods["armor"]))
	return " · ".join(parts)


## "Cura 10 de vida" / "+50 % de daño durante 20 s"
func describe_effect() -> String:
	match consumable_effect:
		ConsumableEffect.HEAL_HP:
			return "Cura %d de vida" % roundi(effect_value)
		ConsumableEffect.ATTACK_BUFF_TIMED:
			return "+%d %% de daño durante %d s" % [roundi(effect_value * 100.0), roundi(effect_duration)]
		ConsumableEffect.SPEED_BUFF_TIMED:
			return "+%d %% de velocidad de ataque durante %d s" % [roundi(effect_value * 100.0), roundi(effect_duration)]
	return ""


## What it does, whichever kind of item it is.
func describe_stats() -> String:
	return describe_effect() if is_consumable() else describe_modifiers()


## Names of the heroes that may carry it, "" when anyone can.
func describe_restriction() -> String:
	var names := allowed_heroes.map(func(id: String) -> String: return CharacterDatabase.get_by_id(id).display_name)
	return "" if names.is_empty() else "Solo: %s" % ", ".join(names)
