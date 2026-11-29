extends SceneTree

## reliquia-49: an empty equipment slot shows the faded icon of its type and a frame color per type; stash
## cells wear their type's frame, and the ones the hero can't wear are dimmed with the reason in sight.
##   godot --headless --path . --script res://tests/test_inventario_claro.gd

var failures: Array[String] = []


func _initialize() -> void:
	await process_frame
	await _test()
	for failure in failures:
		printerr("FAIL: ", failure)
	print("test_inventario_claro: %s (%d failures)" % ["OK" if failures.is_empty() else "FAILED", failures.size()])
	quit(0 if failures.is_empty() else 1)


func _expect(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)


func _test() -> void:
	var inv := root.get_node("PartyInventory")
	inv.reset()
	root.get_node("PlayerStats").clear_party()
	root.get_node("GameSession").set_selection(["warrior", "mage"] as Array[String])
	var main2d := (load("res://scenes/Main2d.tscn") as PackedScene).instantiate()
	main2d.force_fallback_layout = true
	root.add_child(main2d)
	await process_frame
	var hud := (load("res://scenes/hud/HUD.tscn") as PackedScene).instantiate()
	root.add_child(hud)
	await process_frame
	await process_frame
	hud.open_hero_sheet(hud.portraits.get_child(0))
	var section: EquipmentSection = hud.character_popup._equipment

	var icons := {}
	var borders := {}
	for i in 4:  # weapon, armor, talisman, first consumable
		var cell := section._slots_row.get_child(i).get_child(0) as Button
		var label: String = ItemData.SLOT_LABELS[section.SLOT_ORDER[i]]
		var ghost := cell.get_node_or_null("Ghost") as TextureRect
		_expect(ghost != null and ghost.texture != null and ghost.modulate.a < 0.8, "empty %s: no faded icon" % label)
		if ghost and ghost.texture:
			icons[ghost.texture.resource_path] = true
		borders[_border(cell)] = true
	_expect(icons.size() == 4, "4 different icons for the 4 empty slot types (%d)" % icons.size())
	_expect(borders.size() == 4, "4 different frame colors for the 4 slot types (%d)" % borders.size())

	# Stash: the type's frame; the robe (mage/rogue) is dimmed for the warrior, with the reason shown.
	inv.add_item(load("res://resources/items/sword_iron.tres"))
	inv.add_item(load("res://resources/items/armor_robe.tres"))
	var sword_cell := section._stash_grid.get_child(0) as Button
	var robe_cell := section._stash_grid.get_child(1) as Button
	_expect(_border(sword_cell) == _border(section._slots_row.get_child(0).get_child(0)), "a stashed weapon wears the weapon slot's frame")
	_expect(_border(robe_cell) == _border(section._slots_row.get_child(1).get_child(0)), "a stashed armor wears the armor slot's frame")
	_expect(sword_cell.modulate.a == 1.0 and robe_cell.modulate.a < 0.7, "the robe is dimmed for the warrior (%.2f / %.2f)" % [sword_cell.modulate.a, robe_cell.modulate.a])
	_expect(robe_cell.tooltip_text.contains("No lo puede llevar"), "the robe's tooltip says why: '%s'" % robe_cell.tooltip_text)
	_expect(robe_cell.tooltip_text.contains("Mago") and not robe_cell.tooltip_text.contains("mage"), "the restriction names the heroes, not their ids: '%s'" % robe_cell.tooltip_text)
	robe_cell.mouse_entered.emit()
	_expect(section._message.text.contains("No lo puede llevar"), "hovering a dimmed item shows the reason: '%s'" % section._message.text)

	# A filled slot drops the ghost.
	sword_cell.pressed.emit()
	await process_frame
	_expect(section._slots_row.get_child(0).get_child(0).get_node_or_null("Ghost") == null, "an equipped weapon hides the faded icon")
	inv.reset()
	hud.queue_free()
	main2d.queue_free()
	await process_frame
	await process_frame


func _border(cell: Button) -> Color:
	return (cell.get_theme_stylebox("normal") as StyleBoxFlat).border_color
