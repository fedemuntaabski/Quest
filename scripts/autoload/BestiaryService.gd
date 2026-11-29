extends Node

## BestiaryService — Autoload. What the player has seen/killed and the items found, one
## save for every slot (reliquia-49: user://bestiario.cfg, SafeConfig). Not run state:
## Main._begin_new_run() never touches it. Saved (deferred, debounced) after every change.
## load_global() merges the [bestiary] section older versions kept in each slot, once per
## slot (the slot's own section is left there).
## Autoload code in --script runs without autoload identifiers: ManagerLocator only.

signal entry_updated(enemy_id: String)
## An entry reached a higher tier (first sight, first kill, mastery).
signal entry_unlocked(enemy_id: String, tier: BestiaryEntry.Tier)
signal item_discovered(item_id: String)

const SECTION := "bestiary"
const VERSION := 1
const PATH := "user://bestiario.cfg"
const ITEMS_SECTION := "items"
const META_SECTION := "meta"
const ENEMIES_DIR := "res://resources/enemies"

var entries: Dictionary = {}
## Item id -> true, once it was in the party's stash.
var items: Dictionary = {}
var path: String = PATH
## Off under --script: tests never touch the player's file (test_bestiario_global turns it on).
var persist: bool = true
## Slots whose old [bestiary] section is merged by load_global().
var migrate_slots: Array = [1, 2, 3, 4]

var _types: Array[EnemyType] = []
var _flush_queued: bool = false
var _merged_slots: Array = []


func _ready() -> void:
	persist = not ("--script" in OS.get_cmdline_args() or "-s" in OS.get_cmdline_args())
	_start.call_deferred()  # SaveManager and PartyInventory are up


func _start() -> void:
	var inventory := ManagerLocator.get_party_inventory()
	if inventory:
		inventory.item_acquired.connect(func(item: ItemData) -> void: register_item(item.id))
		inventory.stash_changed.connect(_register_stash)
	if persist:
		load_global()


## Every item in the stash counts as found (a client's mirror and a continued run come this way).
func _register_stash() -> void:
	for stack: ItemStack in ManagerLocator.get_party_inventory().stash:
		register_item(stack.item.id)


func register_item(item_id: String) -> void:
	if items.has(item_id) or _in_tutorial():
		return
	items[item_id] = true
	item_discovered.emit(item_id)
	_queue_flush()


func is_item_known(item_id: String) -> bool:
	return items.has(item_id)


func load_global() -> void:
	reset()
	var cfg := ConfigFile.new()
	var status := SafeConfig.load_into(cfg, path)
	if status == SafeConfig.Status.RESTORED or status == SafeConfig.Status.CORRUPT:
		QuestLogger.warn(QuestLogger.Category.SAVE, "%s was damaged (kept as .corrupt): %s." % [path, "backup restored" if status == SafeConfig.Status.RESTORED else "rebuilt from the slots"])
	read_from(cfg)
	var merged: Array = cfg.get_value(META_SECTION, "merged_slots", [])
	var save_manager := ManagerLocator.get_save_manager()
	var added := false
	for slot: int in migrate_slots:
		if slot in merged or not save_manager.has_save(slot):
			continue
		var old: ConfigFile = save_manager.read_slot(slot)
		if save_manager.last_load_status == SafeConfig.Status.CORRUPT:
			continue
		_merge_slot(old)
		merged.append(slot)
		added = true
	_merged_slots = merged
	if added:
		save_global()


func save_global() -> void:
	var cfg := ConfigFile.new()
	write_to(cfg)
	cfg.set_value(META_SECTION, "merged_slots", _merged_slots)
	if SafeConfig.save(cfg, path) != OK:
		QuestLogger.error(QuestLogger.Category.SAVE, "Failed to save %s." % path)


func _merge_slot(old: ConfigFile) -> void:
	if not old.has_section(SECTION):
		return
	for id in old.get_section_keys(SECTION):
		var raw: Variant = old.get_value(SECTION, id)
		if raw is Dictionary and get_type(id) != null:
			_entry_for_write(id).merge(BestiaryEntry.from_dict(id, raw))


## Every EnemyType in resources/enemies, by bestiary_order then name.
func get_all_ordered() -> Array[EnemyType]:
	if _types.is_empty():
		for file in DirAccess.get_files_at(ENEMIES_DIR):
			var path := "%s/%s" % [ENEMIES_DIR, file.trim_suffix(".remap")]
			if path.ends_with(".tres"):
				var type := load(path) as EnemyType
				if type:
					_types.append(type)
		_types.sort_custom(func(a: EnemyType, b: EnemyType) -> bool:
			return a.bestiary_order < b.bestiary_order or (a.bestiary_order == b.bestiary_order and a.display_name < b.display_name))
	return _types


func get_type(enemy_id: String) -> EnemyType:
	for type in get_all_ordered():
		if type.id == enemy_id:
			return type
	return null


## Never null: an unknown id is an UNKNOWN entry.
func get_entry(enemy_id: String) -> BestiaryEntry:
	if entries.has(enemy_id):
		return entries[enemy_id]
	return BestiaryEntry.new(enemy_id)


func get_tier(enemy_id: String) -> BestiaryEntry.Tier:
	return get_entry(enemy_id).tier()


func unlocked_count() -> int:
	var count := 0
	for type in get_all_ordered():
		if get_tier(type.id) != BestiaryEntry.Tier.UNKNOWN:
			count += 1
	return count


## First spawn of a type counts as "seen" (spawns are always in revealed rooms).
func register_seen(type: EnemyType, floor_index: int) -> void:
	if type == null or type.id == "" or _in_tutorial():
		return
	var entry := _entry_for_write(type.id)
	var before := entry.tier()
	entry.seen_count += 1
	if entry.first_seen_floor == 0:
		entry.first_seen_floor = floor_index
	entry.max_floor_seen = maxi(entry.max_floor_seen, floor_index)
	_after_change(entry, before)


## Only for deaths caused by damage (Enemy.killed_by_damage), never for a node freed by a floor change.
func register_kill(type: EnemyType, floor_index: int) -> void:
	if type == null or type.id == "" or _in_tutorial():
		return
	var entry := _entry_for_write(type.id)
	var before := entry.tier()
	entry.kill_count += 1
	if entry.first_kill_floor == 0:
		entry.first_kill_floor = floor_index
	entry.seen_count = maxi(entry.seen_count, 1)
	entry.first_seen_floor = entry.first_seen_floor if entry.first_seen_floor > 0 else floor_index
	entry.max_floor_seen = maxi(entry.max_floor_seen, floor_index)
	_after_change(entry, before)


## intro-tutorial-17: the Tutorial never writes the bestiary.
func _in_tutorial() -> bool:
	var session := get_node_or_null("/root/GameSession")
	return session != null and session.tutorial


func reset() -> void:
	entries.clear()
	items.clear()


func write_to(cfg: ConfigFile) -> void:
	cfg.set_value(SECTION, "version", VERSION)
	for id: String in entries:
		cfg.set_value(SECTION, id, (entries[id] as BestiaryEntry).to_dict())
	for id: String in items:
		cfg.set_value(ITEMS_SECTION, id, true)


## Replaces the entries with the file's. Ids that no longer exist are ignored.
func read_from(cfg: ConfigFile) -> void:
	entries.clear()
	items.clear()
	if cfg.has_section(ITEMS_SECTION):
		for id in cfg.get_section_keys(ITEMS_SECTION):
			items[id] = true
	if not cfg.has_section(SECTION):
		return
	for id in cfg.get_section_keys(SECTION):
		var raw: Variant = cfg.get_value(SECTION, id)
		if id == "version" or not raw is Dictionary or get_type(id) == null:
			continue
		entries[id] = BestiaryEntry.from_dict(id, raw)


func _entry_for_write(enemy_id: String) -> BestiaryEntry:
	if not entries.has(enemy_id):
		entries[enemy_id] = BestiaryEntry.new(enemy_id)
	return entries[enemy_id]


func _after_change(entry: BestiaryEntry, before: BestiaryEntry.Tier) -> void:
	entry_updated.emit(entry.enemy_id)
	if entry.tier() != before:
		entry_unlocked.emit(entry.enemy_id, entry.tier())
	_queue_flush()


func _queue_flush() -> void:
	if persist and not _flush_queued:
		_flush_queued = true
		_flush.call_deferred()


## Debounced: one save per frame however many entries changed.
func _flush() -> void:
	_flush_queued = false
	if persist:
		save_global()
