extends SceneTree

## Genera resources/items/*.tres + item_catalog.tres desde las hojas de arte.
## Los .tres se pueden editar a mano; volver a correr esto los sobrescribe, así
## que cualquier cambio de datos va PRIMERO en la tabla ITEMS.
##   godot --headless --path . --script res://tools/build_items.gd

## Hojas con licencia conocida (docs/CREDITOS.md): Kenney Tiny Dungeon (CC0, celdas
## 16x16) y arte propio de tools/build_own_art.gd (celda = índice en OWN_CELLS).
const K := "res://assets/art/tiles/kenney_tiny_dungeon_packed.png"
const O := "res://assets/art/own/items.png"
const OUT := "res://resources/items/"
const S := ItemData.Slot
const R := ItemData.Rarity
const E := ItemData.ConsumableEffect
const HEAVY: Array[String] = ["warrior", "tank"]
const LIGHT: Array[String] = ["mage", "rogue"]
const MAGE: Array[String] = ["mage"]
const RANGER: Array[String] = ["ranger"]
const CLERIC: Array[String] = ["cleric"]
const SCOUTS: Array[String] = ["ranger", "rogue"]
## reliquia-49: un PNG de 16x16 por objeto (tools/libresprite_icons.js), hoja de una celda.
const P := "res://assets/art/own/items/%s.png"

## [id, nombre, hoja, columna, fila, slot, rareza, modificadores, descripción, extra]
## extra (opcional): allowed_heroes, stackable/max_stack, effect/value/duration/cooldown.
const ITEMS := [
	["sword_bronze", "Espada de bronce", K, 7, 8, S.WEAPON, R.COMMON, {"attack_damage": 1}, "Un arma sencilla y fiable.", {}],
	["sword_iron", "Espada de hierro", K, 8, 8, S.WEAPON, R.UNCOMMON, {"attack_damage": 2}, "Forjada para las patrullas de la cripta.", {}],
	["sword_steel", "Espada de acero", K, 10, 8, S.WEAPON, R.RARE, {"attack_damage": 3}, "Acero templado: corta hueso y armadura.", {}],
	["sword_ember", "Hoja de brasa", K, 11, 8, S.WEAPON, R.RARE, {"attack_damage": 3, "attack_interval": -0.1}, "Aún guarda el calor de la fragua que la hizo.", {}],
	["sword_jade", "Hoja de jade", O, 10, 0, S.WEAPON, R.RARE, {"attack_damage": 4}, "Fría al tacto y afilada como una promesa.", {}],
	["sword_gold", "Espada dorada", O, 11, 0, S.WEAPON, R.EPIC, {"attack_damage": 5, "attack_interval": -0.1}, "Perteneció a un rey que no sobrevivió a la cripta.", {}],
	["armor_leather", "Coraza de cuero", O, 0, 0, S.ARMOR, R.COMMON, {"hp": 5}, "Cuero curtido: poco, pero algo.", {}],
	["armor_robe", "Túnica del erudito", O, 1, 0, S.ARMOR, R.UNCOMMON, {"hp": 6, "attack_damage": 1}, "Tela bordada con runas de estudio.", {"allowed_heroes": LIGHT}],
	["armor_iron", "Coraza de hierro", O, 2, 0, S.ARMOR, R.UNCOMMON, {"hp": 10}, "Pesada y honesta.", {}],
	["armor_copper", "Coraza de cobre", O, 3, 0, S.ARMOR, R.RARE, {"hp": 14}, "El cobre verde protege mejor de lo que parece.", {}],
	["armor_steel", "Coraza de acero", O, 4, 0, S.ARMOR, R.EPIC, {"hp": 5, "armor": 1}, "Placas ajustadas para quien aguanta en primera línea.", {"allowed_heroes": HEAVY}],
	["armor_gold", "Coraza dorada", O, 5, 0, S.ARMOR, R.EPIC, {"hp": 7, "armor": 1}, "Demasiado vistosa para pasar desapercibida.", {"allowed_heroes": HEAVY}],
	["armor_jade", "Coraza de jade", O, 6, 0, S.ARMOR, R.LEGENDARY, {"hp": 12, "attack_damage": 2, "armor": 1}, "Dicen que no se ha roto jamás.", {}],
	["potion_health", "Poción de vida", K, 7, 9, S.CONSUMABLE, R.COMMON, {}, "Un trago y las heridas se cierran.", {"stackable": true, "max_stack": 5, "effect": E.HEAL_HP, "value": 10.0, "cooldown": 8.0}],
	["potion_clarity", "Poción de claridad", K, 8, 9, S.CONSUMABLE, R.UNCOMMON, {}, "La mente se aclara y las manos obedecen.", {"stackable": true, "max_stack": 5, "effect": E.SPEED_BUFF_TIMED, "value": 0.3, "duration": 15.0, "cooldown": 20.0}],
	["potion_fury", "Poción de furia", K, 7, 10, S.CONSUMABLE, R.RARE, {}, "Sabe a sangre y a hierro.", {"stackable": true, "max_stack": 5, "effect": E.ATTACK_BUFF_TIMED, "value": 0.5, "duration": 20.0, "cooldown": 25.0}],
	["book_embers", "Grimorio de brasas", O, 7, 0, S.TALISMAN, R.UNCOMMON, {"attack_damage": 2}, "Las páginas arden sin consumirse.", {"allowed_heroes": MAGE}],
	["book_tides", "Grimorio de mareas", O, 8, 0, S.TALISMAN, R.RARE, {"attack_interval": -0.3}, "Cada hechizo llega como una ola.", {"allowed_heroes": MAGE}],
	["crossbow_hunt", "Ballesta de caza", P, 0, 0, S.WEAPON, R.UNCOMMON, {"attack_damage": 2, "attack_range": 20.0}, "Cuerda de tendón: llega donde el ojo alcanza.", {"allowed_heroes": RANGER}],
	["mace_dawn", "Maza del alba", P, 0, 0, S.WEAPON, R.UNCOMMON, {"attack_damage": 2, "hp": 4}, "Bendecida con la primera luz. Pega fuerte y consuela.", {"allowed_heroes": CLERIC}],
	["axe_orc", "Hacha orca", P, 0, 0, S.WEAPON, R.RARE, {"attack_damage": 5, "attack_interval": 0.1}, "Pesa como un pecado: golpea tarde y hondo.", {}],
	["cloak_hunter", "Capa de cazador", P, 0, 0, S.ARMOR, R.UNCOMMON, {"hp": 6, "attack_range": 15.0}, "Verde de musgo y de silencio.", {"allowed_heroes": SCOUTS}],
	["habit_blessed", "Hábito bendito", P, 0, 0, S.ARMOR, R.RARE, {"hp": 6, "armor": 1}, "Lino blanco con una cruz de hilo de oro.", {"allowed_heroes": CLERIC}],
	["brigandine", "Brigantina", P, 0, 0, S.ARMOR, R.UNCOMMON, {"hp": 8}, "Placas cosidas bajo el cuero: discreta y firme.", {}],
	["quiver_bone", "Carcaj de hueso", P, 0, 0, S.TALISMAN, R.UNCOMMON, {"attack_interval": -0.1}, "Las flechas saltan solas a la mano.", {"allowed_heroes": RANGER}],
	["symbol_sun", "Símbolo del sol", P, 0, 0, S.TALISMAN, R.RARE, {"hp": 6, "attack_damage": 1}, "Tibio aun en la cripta más honda.", {"allowed_heroes": CLERIC}],
	["amulet_fang", "Amuleto de colmillo", P, 0, 0, S.TALISMAN, R.UNCOMMON, {"attack_damage": 1}, "Un colmillo de lobo mayor en un cordel gastado.", {}],
	["ration", "Ración de viaje", P, 0, 0, S.CONSUMABLE, R.COMMON, {}, "Pan duro de dos hornadas. Alcanza para seguir.", {"stackable": true, "max_stack": 5, "effect": E.HEAL_HP, "value": 6.0, "cooldown": 5.0}],
	["elixir_dawn", "Elixir del alba", P, 0, 0, S.CONSUMABLE, R.RARE, {}, "Sabe a miel y a mañana.", {"stackable": true, "max_stack": 3, "effect": E.HEAL_HP, "value": 20.0, "cooldown": 12.0}],
	["tonic_war", "Tónico de guerra", P, 0, 0, S.CONSUMABLE, R.UNCOMMON, {}, "Lo beben los que van primero.", {"stackable": true, "max_stack": 5, "effect": E.ATTACK_BUFF_TIMED, "value": 0.25, "duration": 20.0, "cooldown": 20.0}],
]


func _init() -> void:
	var catalog := ItemCatalog.new()
	for row: Array in ITEMS:
		var item := ItemData.new()
		item.id = row[0]
		item.display_name = row[1]
		var icon := AtlasTexture.new()
		icon.atlas = load(row[2] % row[0] if row[2] == P else row[2])
		icon.region = Rect2(row[3] * 16, row[4] * 16, 16, 16)
		item.icon = icon
		item.slot = row[5]
		item.rarity = row[6]
		item.modifiers = row[7]
		item.description = row[8]
		var extra: Dictionary = row[9]
		if extra.has("allowed_heroes"):
			item.allowed_heroes.assign(extra["allowed_heroes"])
		item.stackable = extra.get("stackable", false)
		item.max_stack = extra.get("max_stack", 1)
		item.consumable_effect = extra.get("effect", E.NONE)
		item.effect_value = extra.get("value", 0.0)
		item.effect_duration = extra.get("duration", 0.0)
		item.use_cooldown = extra.get("cooldown", 0.0)
		var path: String = OUT + item.id + ".tres"
		ResourceSaver.save(item, path)
		catalog.items.append(load(path))
	ResourceSaver.save(catalog, ItemCatalog.DEFAULT_PATH)
	print("items: %d" % catalog.items.size())
	quit()
