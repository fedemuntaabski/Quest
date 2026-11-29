extends SceneTree

## reliquia-49: the Bestiary and the discovered items are one save for every slot (user://, SafeConfig).
## What was seen in slot 1 is there in slot 2; what each slot had is merged, nothing lost; the Objetos tab.
##   godot --headless --path . --script res://tests/test_bestiario_global.gd

var failures: Array[String] = []


func _initialize() -> void:
	await process_frame
	await _test()
	for failure in failures:
		printerr("FAIL: ", failure)
	print("test_bestiario_global: %s (%d failures)" % ["OK" if failures.is_empty() else "FAILED", failures.size()])
	quit(0 if failures.is_empty() else 1)


func _expect(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)


const SLOTS := [81, 82, 83, 84]
const PATH := "user://test_bestiario_global.cfg"


func _test() -> void:
	var svc = root.get_node("BestiaryService")  # untyped: the API is new
	var save := root.get_node("SaveManager")
	SafeConfig.remove(PATH)
	for slot in SLOTS:
		save.delete_save(slot)
	_expect("path" in svc and "persist" in svc, "BestiaryService has no save of its own (path, persist)")
	if not ("path" in svc and "persist" in svc):
		_slots_share(svc, save)
		_clean(svc, save)
		return

	# Migration: every slot's [bestiary] is merged (kills add up, floors keep the extremes).
	_old_slot(save, SLOTS[0], {"goblin": {"seen": 3, "kills": 2, "first_seen_floor": 2, "first_kill_floor": 2, "max_floor_seen": 3}})
	_old_slot(save, SLOTS[1], {"goblin": {"seen": 1, "kills": 1, "first_seen_floor": 1, "first_kill_floor": 1, "max_floor_seen": 1}, "imp": {"seen": 4, "kills": 0, "first_seen_floor": 2, "max_floor_seen": 2}})
	_old_slot(save, SLOTS[3], {"skelet": {"seen": 1, "kills": 5, "first_seen_floor": 1, "first_kill_floor": 1, "max_floor_seen": 4}})
	svc.path = PATH
	svc.migrate_slots = SLOTS
	svc.persist = true
	svc.load_global()
	var goblin: BestiaryEntry = svc.get_entry("goblin")
	_expect(goblin.seen_count == 4 and goblin.kill_count == 3 and goblin.first_seen_floor == 1 and goblin.max_floor_seen == 3, "goblin merged: %s" % goblin.to_dict())
	_expect(svc.get_entry("imp").seen_count == 4 and svc.get_entry("skelet").kill_count == 5, "every slot's entries came in")
	var raw := ConfigFile.new()
	raw.load(save.get_save_path(SLOTS[0]))
	_expect(raw.has_section_key("bestiary", "goblin"), "the slot's own section is left in its file")

	# The second load reads the global file: nothing is merged twice.
	svc.load_global()
	_expect(svc.get_entry("goblin").kill_count == 3, "merged only once (%d kills)" % svc.get_entry("goblin").kill_count)

	await _slots_share(svc, save)

	# Crash-safe like the slots: a damaged file comes back from its backup.
	svc.register_seen(load("res://resources/enemies/imp.tres"), 3)
	await process_frame
	await process_frame
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string("[bestiary\n\"rota")
	f.close()
	svc.load_global()
	_expect(svc.get_entry("goblin").kill_count == 3, "the backup restores it (%d kills)" % svc.get_entry("goblin").kill_count)

	# The pause menu's button opens it in a game, with the Objetos tab.
	var main2d := (load("res://scenes/Main2d.tscn") as PackedScene).instantiate()
	main2d.force_fallback_layout = true
	root.add_child(main2d)
	await process_frame
	var menu: PauseMenu = main2d.pause_menu
	menu.animate_transitions = false
	menu.open()
	_expect(menu.bestiary_button.is_visible_in_tree() and not menu.bestiary_button.disabled, "the Bestiary button shows in the pause menu")
	menu.bestiary_button.pressed.emit()
	var panel = menu.bestiary_panel
	_expect(panel.is_visible_in_tree(), "it opens in a game")
	panel.show_tab(1)
	var total: int = ItemCatalog.get_default().items.size()
	_expect(panel._item_cells.size() == total, "the Objetos tab lists the %d items (%d)" % [total, panel._item_cells.size()])
	var known = panel._item_cells["sword_iron"]
	var hidden = panel._item_cells["armor_jade"]
	_expect(known.tooltip_text.contains("Espada de hierro") and known.get_theme_color("icon_normal_color") == Color.WHITE, "a discovered item shows itself")
	_expect(hidden.tooltip_text == "???" and hidden.get_theme_color("icon_normal_color") == Color.BLACK, "an undiscovered one is a silhouette ('%s')" % hidden.tooltip_text)
	menu.close()
	main2d.queue_free()
	await process_frame
	_clean(svc, save)


func _slots_share(svc, save) -> void:
	save.load_game(SLOTS[0])
	svc.register_kill(load("res://resources/enemies/ogre.tres"), 5)
	var inv := root.get_node("PartyInventory")
	inv.reset()
	inv.add_item(load("res://resources/items/sword_iron.tres"))
	inv.reset()
	await process_frame
	await process_frame
	save.load_game(SLOTS[1])
	_expect(svc.get_tier("ogre") == BestiaryEntry.Tier.KILLED, "what slot 1 saw must be there in slot 2")
	_expect(svc.has_method("is_item_known") and svc.is_item_known("sword_iron"), "an item found in slot 1 is known in slot 2")
	save.delete_save(SLOTS[1])
	_expect(svc.get_tier("ogre") == BestiaryEntry.Tier.KILLED, "deleting a slot keeps the Bestiary")


func _old_slot(save, slot: int, entries: Dictionary) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("save_data", "version", 3)
	for id: String in entries:
		cfg.set_value("bestiary", id, entries[id])
	cfg.save(save.get_save_path(slot))


func _clean(svc, save) -> void:
	if "persist" in svc:
		svc.persist = false
	svc.reset()
	save.slot_loaded = false
	save.current_slot = 1
	for slot in SLOTS:
		save.delete_save(slot)
	SafeConfig.remove(PATH)
