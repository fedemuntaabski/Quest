extends SceneTree

## coop-12: the client half of tests/test_net_sync.gd, launched by it as a second
## headless Godot. Joins the host over local ENet, picks a free hero, gets ready,
## plays the shared run (Main.tscn, like the real game) and reports what it saw
## to user://net_probe_<token>.json. `--leave-after=N`: drop the connection after
## the checks and rejoin N s later (reconnection test). audio-18: `--audio-keys=a,b`
## (tests/test_audio_net.gd): once the host opened a door, wait for those
## AudioDirector keys, report `sfx_fired` and stop there.
##   godot --headless --path . --script res://tests/tools/net_client_probe.gd -- --port=7801 --net-token=probe1

const TIMEOUT := 40.0

var report := {"ok": false, "step": "start"}
var net: CoopSession
var token := "probe"
var port := 7801
var leave_after := -1.0
var refusals: Array = []
var audio_keys: PackedStringArray = []
var projectiles_seen := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--port="):
			port = int(a.substr(7))
		elif a.begins_with("--net-token="):
			token = a.substr(12)
		elif a.begins_with("--leave-after="):
			leave_after = float(a.substr(14))
		elif a.begins_with("--audio-keys="):
			audio_keys = a.substr(13).split(",")
	process_frame.connect(func() -> void:
		var texts := ManagerLocator.get_floating_text_manager()
		if texts:
			for label: Label in texts.find_children("*", "Label", true, false):
				report["relic_text"] = report.get("relic_text", false) or label.text == "-1 Brasas")
	node_added.connect(func(node: Node) -> void: projectiles_seen += 1 if node is Projectile else 0)
	await process_frame
	root.add_child((load("res://scenes/Main.tscn") as PackedScene).instantiate())
	net = root.get_node("NetSession") as CoopSession
	net.lobby_changed.connect(_on_lobby)
	(root.get_node("NetCommands") as CoopCommands).refused.connect(func(cmd: String, reason: String) -> void:
		refusals.append([cmd, reason]))
	await _join()
	if not await _wait(func() -> bool: return _sync() != null and _sync().snapshots_received > 5, "snapshots"):
		return _finish()
	var main2d := ManagerLocator.get_main2d()
	report["map_seed"] = main2d.floor_manager.map_seed
	report["own_hero"] = _own_hero_id()
	# Wait for the host to open a door, then walk our hero there through a command.
	if not await _wait(func() -> bool: return _revealed_rooms(main2d).size() >= 2, "door opened by host"):
		return _finish()
	if not audio_keys.is_empty():
		await _audio_report()
		return
	var target: String = _revealed_rooms(main2d)[1]
	report["move_target"] = target
	ManagerLocator.get_net_commands().request("move", {"heroes": [report.own_hero], "zone": target})
	if not await _wait(func() -> bool: return _hero(report.own_hero).current_zone_id == target, "own hero arrived (snapshots)"):
		return _finish()
	ManagerLocator.get_net_commands().request("move", {"heroes": [_other_hero_id()], "zone": rm_start(main2d)})
	await _wait(func() -> bool: return not refusals.is_empty(), "refusal for a foreign hero")
	# juego-22: a move into the fog is refused by the host (validated there, not here).
	var hidden := ""
	for zone_id in main2d.room_manager.get_zone_ids():
		if not main2d.room_manager.is_zone_revealed(zone_id):
			hidden = zone_id
	report["fog_zone"] = hidden
	report["fog_hero_zone_before"] = _hero(report.own_hero).current_zone_id
	if hidden != "":
		ManagerLocator.get_net_commands().request("move", {"heroes": [report.own_hero], "zone": hidden})
		await _wait(func() -> bool: return refusals.size() >= 2, "refusal for a move into the fog")
	report["fog_hero_zone_after"] = _hero(report.own_hero).current_zone_id
	report["refusals"] = refusals
	await _wait(func() -> bool: return _sync().hash_checks >= 1, "a hash check")
	# reliquia-50: the host's Relic was hit. Its text may be gone by now: relic_text is caught in _process.
	await _wait(func() -> bool: return main2d.relic.embers_lost > 0, "a hit on the Relic")
	report["relic_lost"] = main2d.relic.embers_lost
	report["relic_embers"] = ManagerLocator.get_resource_manager().get_resource("embers")
	report["relic_cracks"] = main2d.relic.crack_stage()
	report["relic_cracks_drawn"] = main2d.relic.cracks.filter(func(c: Line2D) -> bool: return c.visible).size()
	# heroes-48: the host's Calabacero shoots and its Ballesta turns: both must show up here.
	await _wait(func() -> bool:
		for node in get_nodes_in_group("enemies"):
			report["pumpkin_puppet"] = (node as Enemy).type != null and (node as Enemy).type.id == "pumpkin"
		for building: Building in main2d.room_manager.get_buildings_in_group(rm_start(main2d)):
			if building is DefenseBuilding and building.art and absf(building.art.rotation) > 0.05:
				report["aim_seen"] = true
		return projectiles_seen > 0 and report.get("aim_seen", false), "a Calabacero shot and a Defensa turning")
	report["projectiles_seen"] = projectiles_seen
	report["hash_checks"] = _sync().hash_checks
	report["desyncs"] = _sync().desyncs
	report["revealed"] = _revealed_rooms(main2d)
	report["embers"] = ManagerLocator.get_resource_manager().get_resource("embers")
	report["enemies_seen"] = main2d.enemy_manager.get_enemies().size()
	report["other_hero_zone"] = _hero(_other_hero_id()).current_zone_id
	if leave_after >= 0.0:
		report["step"] = "leaving"
		_write()
		var old_main2d := main2d
		net.leave("probe_leave")
		await create_timer(leave_after).timeout
		await _join(old_main2d)
		if not await _wait(func() -> bool: return _sync() != null and _sync().snapshots_received > 3, "snapshots after rejoin"):
			return _finish()
		report["rejoin_revealed"] = _revealed_rooms(ManagerLocator.get_main2d())
		report["rejoin_owns"] = net.owns(report.own_hero)
		report["rejoin_hero_zone"] = _hero(report.own_hero).current_zone_id
	report["ok"] = true
	report["step"] = "done"
	_finish()


func _audio_report() -> void:
	var audio := root.get_node("AudioDirector")
	await _wait(func() -> bool:
		for k in audio_keys:
			if not audio.fired.has(StringName(k)):
				return false
		return true, "audio keys heard")
	await create_timer(1.5).timeout  # a duplicate (RunState apply, late relay) would land here
	var fired := {}
	for k in audio.fired:
		fired[String(k)] = audio.fired[k]
	report["sfx_fired"] = fired
	report["music"] = audio.music_path
	report["ok"] = true
	report["step"] = "done"
	_finish()


## `old`: the previous floor scene (a rejoin waits for the new one).
func _join(old: Node = null) -> void:
	var t := EnetTransport.new(net.api)
	net.join("127.0.0.1:%d" % port, t)
	await _wait(func() -> bool:
		var m := ManagerLocator.get_main2d()
		return m != null and m != old and not m.is_queued_for_deletion() and _sync() != null and net.in_run, "run started")


func rm_start(main2d: Node) -> String:
	return (main2d.room_manager as RoomManager).get_start_zone_id()


func _on_lobby() -> void:
	if net.in_run or not net.players.has(net.local_peer()):
		return
	var me: Dictionary = net.players[net.local_peer()]
	if me.heroes.size() < net.heroes_per_player():
		for data in CharacterDatabase.get_all():
			if net.hero_taken_by(data.character_id) == 0:
				net.request_pick(data.character_id)
				return
	elif not me.ready:
		net.request_set_ready(true)


func _sync() -> NetSync:
	var main2d := ManagerLocator.get_main2d()
	return main2d.net_sync if main2d and is_instance_valid(main2d) else null


func _own_hero_id() -> String:
	for id in net.hero_owner:
		if net.hero_owner[id] == net.local_peer():
			return id
	return ""


func _other_hero_id() -> String:
	for id in net.hero_owner:
		if net.hero_owner[id] != net.local_peer():
			return id
	return ""


func _hero(id: String) -> Player:
	for hero in ManagerLocator.get_heroes():
		if hero.stats.hero_id == id:
			return hero
	return null


func _revealed_rooms(main2d: Node) -> Array:
	var out := []
	var rm: RoomManager = main2d.room_manager
	for zone_id in rm.get_zone_ids():
		if rm.get_zone_kind(zone_id) == "room" and rm.is_zone_revealed(zone_id):
			out.append(zone_id)
	out.sort()
	out.erase(rm.get_start_zone_id())
	out.push_front(rm.get_start_zone_id())
	return out


func _wait(cond: Callable, step: String) -> bool:
	report["step"] = step
	var t := 0.0
	while t < TIMEOUT:
		if cond.call():
			return true
		await create_timer(0.1).timeout
		t += 0.1
	report["error"] = "timeout: " + step
	return false


func _write() -> void:
	var f := FileAccess.open("user://net_probe_%s.json" % token, FileAccess.WRITE)
	f.store_string(JSON.stringify(report))
	f.close()


func _finish() -> void:
	_write()
	net.leave("probe_done")
	quit(0 if report.ok else 1)
