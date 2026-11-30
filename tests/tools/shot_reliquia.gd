extends SceneTree

## reliquia-50: shots in a real window (NOT --headless) of what reliquia-49/50 changed: the hero sheet with empty slots
## and a dimmed item in the Mochila, the Relic hit (bar, cracks, "-1 Brasa"), a wave with extras, and the Bestiary
## opened from the pause menu (Enemigos and Objetos).
##   godot --path . --script res://tests/tools/shot_reliquia.gd -- <out_dir> [720|1080]

var _dir: String


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	_dir = args[0]
	DirAccess.make_dir_recursive_absolute(_dir)
	var size := Vector2i(1280, 720) if args.size() > 1 and args[1] == "720" else Vector2i(1920, 1080)
	root.mode = Window.MODE_WINDOWED
	await _frames(20)
	root.size = size
	await _frames(20)
	seed(50)
	root.get_node("GameSession").set_selection(["warrior", "mage"] as Array[String])
	root.get_node("ResourceManager").reset_resources(40, 60, 30, 40)
	var main2d := (load("res://scenes/Main2d.tscn") as PackedScene).instantiate()
	main2d.standalone_floor = 2
	root.add_child(main2d)
	await _frames(1)
	var hud := (load("res://scenes/hud/HUD.tscn") as PackedScene).instantiate() as HUDController
	root.add_child(hud)
	await _frames(10)
	var inv := root.get_node("PartyInventory")
	for id: String in ["armor_robe", "sword_iron", "quiver_bone", "potion_health"]:
		inv.add_item(ItemCatalog.find(id))
	hud.open_hero_sheet(hud.portraits.get_child(0))
	await _shot("ficha")
	hud.character_popup.close()

	var rm: RoomManager = main2d.room_manager
	var relic: Relic = main2d.relic
	var res := root.get_node("ResourceManager")
	_look(main2d, rm.get_start_zone_id(), 2.0)
	await _shot("reliquia_entera")
	res.add_resource("embers", 11 - res.get_resource("embers"))
	relic.take_damage(4)
	await _frames(2)
	await _shot("reliquia_golpeada", 0)
	await _hud_hit(main2d)

	for group in rm.get_group_ids():
		main2d.door_turn_system.reveal_room(group)
	for hero: Player in main2d.heroes:
		hero.stats.max_hp = 9999
		hero.stats.current_hp = 9999
	relic.immune = true
	var em: EnemyManager = main2d.enemy_manager
	var rooms: Array[RoomZone] = [em.get_spawn_rooms()[0]]
	for s in 60:  # the first roll weak enough to bring extras
		for enemy: Enemy in em.get_enemies().duplicate():
			em._enemies.erase(enemy)
			enemy.free()
		seed(s)
		em._on_invasion_triggered(rooms, 4)
		if em.get_enemies().size() >= 6:
			break
	for enemy: Enemy in em.get_enemies():
		enemy.current_hp = 99999
	for hero: Player in main2d.heroes:
		hero.set_zone(rooms[0].zone_id, rm.get_center(rooms[0].zone_id), main2d.floor_layer)
	print("wave of 4: %d enemies in %s: %s" % [em.get_enemies().size(), rooms[0].zone_id, em.get_enemies().map(func(e: Enemy) -> String: return e.type.id)])
	_look(main2d, rooms[0].zone_id, 1.5)
	await _shot("sala_mas_enemigos", 90)

	for id: String in ["axe_orc", "cloak_hunter", "symbol_sun"]:
		inv.add_item(ItemCatalog.find(id))
	for id: String in ["goblin", "skelet", "ogre"]:
		root.get_node("BestiaryService").register_kill(load("res://resources/enemies/%s.tres" % id), 2)
	main2d.pause_menu.open()
	await _shot("pausa", 60)
	main2d.pause_menu.bestiary_button.pressed.emit()
	await _shot("bestiario_pausa", 60)
	main2d.pause_menu.bestiary_panel.show_tab(1)
	main2d.pause_menu.bestiary_panel._select_item(ItemCatalog.find("axe_orc"))
	await _shot("objetos", 60)
	paused = false
	quit()


## balance-51: the Relic hit with the camera far away, only the HUD tells.
func _hud_hit(main2d: Node) -> void:
	var rooms: Array = main2d.room_manager.get_group_ids()
	_look(main2d, rooms[rooms.size() - 1], 1.0)
	main2d.relic.take_damage(4)
	await _shot("hud_golpe", 2)
	root.get_node("SettingsManager").text_scale = 1.5
	await _shot("hud_golpe_letra15", 10)
	root.get_node("SettingsManager").text_scale = 1.0


func _look(main2d: Node, zone_id: String, zoom: float) -> void:
	var cam: Camera2D = main2d.camera
	cam.set_process(false)
	cam.position_smoothing_enabled = false
	cam.global_position = main2d.room_manager.get_center(zone_id)
	cam.zoom = Vector2.ONE * zoom


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(shot_name: String, wait: int = 20) -> void:
	await _frames(wait)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_dir.path_join(shot_name + ".png"))
	print("saved ", shot_name)
