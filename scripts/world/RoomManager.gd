extends Node2D
class_name RoomManager

## RoomManager: owns the room/corridor graph — geometry (rects/cells/world
## centers), adjacency, and the clickable RoomZone nodes. Reveal/visited state
## stays owned by DoorTurnSystem (keyed by "group_id", i.e. its room_id); this
## class only ever reads that via `is_zone_revealed()`, never duplicates it.
##
## Vocabulary (ids are all plain Strings, easy to mix up):
##   zone  — one clickable RoomZone: a room OR a corridor (`zones` key, `zone_id`).
##   room  — a zone of kind "room" (`get_zone_kind(id) == "room"`); RoomData.id.
##   group — reveal unit = a room + its entry corridor; its id is the room's id.
##           DoorTurnSystem keys by it (its `room_id` args, `Door.target_room_id`).
##
## Ownership split: RoomManager = geometry/graph/queries, RoomZone = visuals/
## input, DoorTurnSystem = per-room state/lifecycle. Outside callers use the
## query API below, never `zones[...]` directly.
##
## Two graph grains, one source of truth: the zone-graph (`zones[id].neighbors`,
## derived from MapLayout corridors, includes corridors) is what movement
## uses (`find_zone_path`). The room-graph (door endpoints `Door.room_a_id`/
## `room_b_id`, `RoomZone.connected_doors`) only has rooms as nodes and is
## always derived from the zone-graph by `register_door()`, never authored
## separately.
##
## Discovery vs visibility (all derived from DoorTurnSystem, none stored here):
##   revealed/discovered — lifecycle state (`is_zone_revealed`/`is_group_revealed`);
##                         gates gameplay: movement, dark-room, enemy pathing.
##   visible             — whether the zone should be drawn (`is_zone_visible`);
##                         today == revealed, the single extension point for
##                         future line-of-sight / re-hiding.
##   shown               — what RoomZone/FloorGenerator actually display; pushed
##                         by `apply_zone_visibility()`, never queried as truth.

signal zone_clicked(zone_id: String)
signal zone_hovered(zone_id: String)
signal zone_unhovered(zone_id: String)
## Any light change (paid, refunded or scripted); bubbled from RoomZone.light_changed.
signal room_light_changed(zone_id: String, lit: bool)
signal slot_clicked(zone_id: String, slot: BuildingSlot)
## A building was built in a lit room (enemy AI re-evaluates its target).
signal building_built(zone_id: String, building: Building)
signal building_clicked(zone_id: String, slot: BuildingSlot)

const ZONE_SCENE := preload("res://scenes/world/RoomZone.tscn")
const DEFAULT_TILE_SIZE := Vector2(64, 64)

## Lighting + exit-hint tunables (shared with ExitIndicator via this node).
@export var visual_config: MapVisualConfig = preload("res://resources/maps/map_visual_config.tres")

var tilemap: TileMapLayer
## Art layer (set by Main2d); receives the same reveal events as the logical `tilemap`.
var tile_renderer: MapTileRenderer
var door_turn_system: DoorTurnSystem

var zones: Dictionary = {}          # zone_id -> {id, kind, rect, cells, center_position, neighbors, group_id, node}
var groups: Dictionary = {}         # group_id -> Array[String] ordered zone ids (corridor-first)
var _doors_by_group: Dictionary = {}  # group_id -> Door
var rooms_dict: Dictionary = {}     # room_id -> RoomZone (room-kind zones only; graph nodes)
var _current_zone_id: String = ""
var _start_zone_id: String = ""


func _ready() -> void:
	add_to_group("room_manager")


func setup(p_tilemap: TileMapLayer, p_door_turn_system: DoorTurnSystem) -> void:
	tilemap = p_tilemap
	door_turn_system = p_door_turn_system


func _tile_size() -> Vector2:
	if tilemap and tilemap.tile_set:
		return Vector2(tilemap.tile_set.tile_size)
	return DEFAULT_TILE_SIZE


## Builds zones/groups/RoomZone nodes from a MapLayout. Each room is its own
## reveal group (group id = room id) together with its entry corridor, listed
## corridor-first. A loop corridor is its own corridor-only group (group id =
## corridor id). Zone-graph edges: room_a <-> corridor <-> room_b.
func build_from_map(layout: MapLayout) -> void:
	zones.clear()
	groups.clear()
	rooms_dict.clear()
	_start_zone_id = layout.get_start_room_id()

	for room in layout.rooms:
		_add_zone(room.id, "room", room.get_rect(), room.id, room.is_exit, room.get_room_type(), room.get_cells(), room.corner_cuts)
		groups[room.id] = [] as Array[String]
	for corridor in layout.corridors:
		var group_id := corridor.id if corridor.is_loop else corridor.room_b
		# Zone owns the door cell too (the Door is disabled once opened).
		_add_zone(corridor.id, "corridor", corridor.get_zone_rect(), group_id, false)
		_link_zones(corridor.room_a, corridor.id)
		_link_zones(corridor.id, corridor.room_b)
		if corridor.is_loop:
			groups[group_id] = [] as Array[String]
		(groups[group_id] as Array[String]).append(corridor.id)
	for room in layout.rooms:
		(groups[room.id] as Array[String]).append(room.id)

	for zone_id in zones.keys():
		_spawn_zone_node(zone_id)
	_ensure_dark_canvas()

	QuestLogger.info(QuestLogger.Category.MAP, "RoomManager: built %d zones, %d groups (seed %d)." % [zones.size(), groups.size(), layout.map_seed])


## mazmorra-31: rooms pass their real cells and corner cuts (rect = bounding box).
func _add_zone(zone_id: String, kind: String, rect: Rect2i, group_id: String, is_exit: bool, room_type: RoomData.RoomType = RoomData.RoomType.COMBAT, cells: Array[Vector2i] = [], cuts: Vector4i = Vector4i.ZERO) -> void:
	zones[zone_id] = {
		"id": zone_id,
		"kind": kind,
		"rect": rect,
		"cells": cells if not cells.is_empty() else _rect_cells(rect),
		"corner_cuts": cuts,
		"center_position": (Vector2(rect.position) + Vector2(rect.size) / 2.0) * _tile_size(),
		"neighbors": [],
		"group_id": group_id,
		"is_exit_room": is_exit,
		"room_type": room_type,
		"node": null,
	}


func _link_zones(a: String, b: String) -> void:
	if zones.has(a) and zones.has(b):
		(zones[a]["neighbors"] as Array).append(b)
		(zones[b]["neighbors"] as Array).append(a)


func _spawn_zone_node(zone_id: String) -> void:
	var record: Dictionary = zones[zone_id]
	var rect: Rect2i = record["rect"]

	var zone := ZONE_SCENE.instantiate() as RoomZone
	zone.name = zone_id
	zone.position = record["center_position"]
	add_child(zone)
	zone.configure(zone_id, Vector2(rect.size) * _tile_size(), record["kind"], Vector4(record["corner_cuts"]) * _tile_size().x)
	zone.center_position = record["center_position"]
	zone.clicked.connect(func(z: RoomZone): zone_clicked.emit(z.zone_id))
	zone.hovered.connect(func(z: RoomZone): zone_hovered.emit(z.zone_id))
	zone.unhovered.connect(func(z: RoomZone): zone_unhovered.emit(z.zone_id))
	zone.light_changed.connect(func(zid: String, on: bool):
		room_light_changed.emit(zid, on)
		_refresh_light_hints())
	zone.slot_clicked.connect(func(zid: String, slot: BuildingSlot): slot_clicked.emit(zid, slot))
	zone.building_clicked.connect(func(zid: String, slot: BuildingSlot): building_clicked.emit(zid, slot))
	zone.building_built.connect(func(zid: String, building: Building): building_built.emit(zid, building))

	record["node"] = zone
	if record["kind"] == "room":
		register_room(zone)
		zone.attach_light(Vector2(rect.size) * _tile_size(), visual_config)
		zone.set_room_type(record["room_type"], Vector2(rect.size) * _tile_size(), visual_config)


## mazmorra-32: each room's torch / brazier / candles flames (tile renderer plan "lights") join its
## RoomLight, so they show and light up with the room. A torch's light sits just below its wall face.
func attach_flames() -> void:
	if tile_renderer == null:
		return
	var plan_zones: Dictionary = tile_renderer.get_plan().get("zones", {})
	for zone_id: String in plan_zones:
		var node: RoomZone = zones.get(zone_id, {}).get("node")
		if node == null or node.get_light() == null:
			continue
		for light: Array in plan_zones[zone_id]["lights"]:
			var at := tile_renderer.to_global((Vector2(light[0]) + Vector2(0.5, 0.5)) * ArtConfig.TILE_SIZE)
			if light[1] == "torch":
				at.y += ArtConfig.TILE_SIZE * ArtConfig.ART_SCALE * 0.75
			node.get_light().add_flame(at, light[1])


## Dark canvas: one CanvasModulate for the world canvas (HUD CanvasLayers are
## unaffected). Lit rooms stand out through their RoomLight PointLight2D.
func _ensure_dark_canvas() -> void:
	var dark := get_node_or_null("DarkCanvas") as CanvasModulate
	if visual_config == null or not visual_config.dark_canvas_enabled:
		if dark:
			dark.queue_free()
		return
	if dark == null:
		dark = CanvasModulate.new()
		dark.name = "DarkCanvas"
		add_child(dark)
	dark.color = visual_config.dark_canvas_color


## Registers a room node in the graph. Only room-kind zones are graph nodes.
func register_room(room: RoomZone) -> void:
	if room == null or room.room_id == "":
		return
	rooms_dict[room.room_id] = room


func register_door(door: Door) -> void:
	if door == null:
		return
	door.global_position = GridUtils.cell_to_world(tilemap, door.cell)
	_doors_by_group[door.target_room_id] = door
	_link_door_to_rooms(door)


## Graph edge registration: resolves the door's two endpoints (deriving them
## from from_zone_id / target group's room zone when unset) and injects the
## door into both rooms' `connected_doors`.
func _link_door_to_rooms(door: Door) -> void:
	door.room_a_id = door.from_zone_id
	door.room_b_id = get_room_zone_id_in_group(door.target_room_id)
	if door.room_b_id == "":
		door.room_b_id = _far_room_of_group(door.target_room_id, door.from_zone_id)

	var room_a: RoomZone = get_room(door.room_a_id)
	var room_b: RoomZone = get_room(door.room_b_id)
	if room_a == null or room_b == null:
		QuestLogger.warn(QuestLogger.Category.MAP, "RoomManager: door '%s' not linked, unknown room(s) '%s' / '%s'." % [door.door_id, door.room_a_id, door.room_b_id])
		return

	for room in [room_a, room_b]:
		if not room.connected_doors.has(door):
			room.connected_doors.append(door)


## The room-kind zone of a reveal group ("" if the group has none). Single
## definition of "the room of a group" — spawns and door endpoints both use it.
func get_room_zone_id_in_group(group_id: String) -> String:
	for zone_id in (groups.get(group_id, []) as Array):
		if get_zone_kind(zone_id) == "room":
			return zone_id
	return ""


## Corridor-only (loop) group: the room its corridor reaches that isn't `from_room`.
func _far_room_of_group(group_id: String, from_room: String) -> String:
	for zone_id in (groups.get(group_id, []) as Array):
		for neighbor in (zones[zone_id]["neighbors"] as Array):
			if get_zone_kind(neighbor) == "room" and neighbor != from_room:
				return neighbor
	return ""


func get_zone(zone_id: String) -> Dictionary:
	return zones.get(zone_id, {})


func get_zone_ids() -> Array:
	return zones.keys()


## "room", "corridor", or "" for an unknown zone.
func get_zone_kind(zone_id: String) -> String:
	return zones.get(zone_id, {}).get("kind", "")


func get_zone_node(zone_id: String) -> RoomZone:
	return zones.get(zone_id, {}).get("node") as RoomZone


func get_center(zone_id: String) -> Vector2:
	return zones.get(zone_id, {}).get("center_position", Vector2.ZERO)


## World point inside that zone's shape (a walking hero crossing into it).
func zone_has_point(zone_id: String, point: Vector2) -> bool:
	var record: Dictionary = zones.get(zone_id, {})
	var rect: Rect2i = record.get("rect", Rect2i())
	if not Rect2(Vector2(rect.position) * _tile_size(), Vector2(rect.size) * _tile_size()).has_point(point):
		return false
	var cell := Vector2i((point / _tile_size()).floor())
	return not RoomData.in_cut(cell - rect.position, rect.size, record.get("corner_cuts", Vector4i.ZERO))


## Corner cut-outs of a room (cells; zero for rect rooms and corridors).
func get_zone_cuts(zone_id: String) -> Vector4i:
	return zones.get(zone_id, {}).get("corner_cuts", Vector4i.ZERO)


func get_cells(zone_id: String) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	cells.assign(zones.get(zone_id, {}).get("cells", []))
	return cells


func get_group_id(zone_id: String) -> String:
	return zones.get(zone_id, {}).get("group_id", "")


func get_group_cells(group_id: String) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for zone_id in (groups.get(group_id, []) as Array):
		result.append_array(get_cells(zone_id))
	return result


func get_group_zone_ids(group_id: String) -> Array[String]:
	var ids: Array[String] = []
	ids.assign(groups.get(group_id, []))
	return ids


func get_group_centers(group_id: String) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for zone_id in (groups.get(group_id, []) as Array):
		result.append(get_center(zone_id))
	return result


func get_door_for_group(group_id: String) -> Door:
	return _doors_by_group.get(group_id) as Door


func get_all_doors() -> Array[Door]:
	var doors: Array[Door] = []
	for door in _doors_by_group.values():
		doors.append(door)
	return doors


## Discovery (gameplay semantics): has the hero opened this zone's reveal group?
func is_zone_revealed(zone_id: String) -> bool:
	return is_group_revealed(get_group_id(zone_id))


func is_group_revealed(group_id: String) -> bool:
	if door_turn_system == null:
		return false
	return door_turn_system.is_room_visited(group_id)


## Visibility (render semantics): should this zone be drawn? Derived, no state.
## Currently == discovered; the one place to add sight/re-hiding later.
func is_zone_visible(zone_id: String) -> bool:
	return is_zone_revealed(zone_id)


## Rooms lit with embers (the free start room doesn't count): each raises the next light cost.
func get_lit_count() -> int:
	var count := 0
	for room: RoomZone in rooms_dict.values():
		if room.is_paid_light():
			count += 1
	return count


## The next cost changed: refresh every room's "Clic central" text and affordable outline.
func _refresh_light_hints() -> void:
	for room: RoomZone in rooms_dict.values():
		room.refresh_light_hints()


func is_zone_lit(zone_id: String) -> bool:
	var node: RoomZone = zones.get(zone_id, {}).get("node")
	return node.is_lit if node else false


func set_zone_lit(zone_id: String, v: bool) -> void:
	var node: RoomZone = zones.get(zone_id, {}).get("node")
	if node:
		node.set_lit(v)


func is_exit_room(zone_id: String) -> bool:
	return zones.get(zone_id, {}).get("is_exit_room", false)


## RoomData.get_room_type() of a room zone; COMBAT for corridors/unknown ids.
func get_room_type(zone_id: String) -> RoomData.RoomType:
	return zones.get(zone_id, {}).get("room_type", RoomData.RoomType.COMBAT)


## The layout's is_exit room ("" if none). First match if several.
func get_exit_zone_id() -> String:
	for zone_id in zones.keys():
		if is_exit_room(zone_id):
			return zone_id
	return ""


## The layout's is_start room (hero spawn + Relic). Its group starts revealed.
func get_start_zone_id() -> String:
	return _start_zone_id


func get_group_ids() -> Array[String]:
	var ids: Array[String] = []
	ids.assign(groups.keys())
	return ids


func get_buildings_in_group(group_id: String) -> Array[Building]:
	var buildings: Array[Building] = []
	for zone_id in (groups.get(group_id, []) as Array):
		var node: RoomZone = zones.get(zone_id, {}).get("node")
		if node:
			buildings.append_array(node.get_buildings())
	return buildings


## Built (alive) buildings of one type across the whole floor: drives the rising build cost.
func count_buildings(type: int) -> int:
	var n := 0
	for zone_id in zones:
		var node: RoomZone = zones[zone_id].get("node")
		if node:
			for building in node.get_buildings():
				if building.building_type == type and building.is_targetable():
					n += 1
	return n


## Group ids whose room-kind zone is revealed but not yet lit — the
## dark-room pool for enemy spawns (extraction ticks and door-open waves).
func get_unlit_revealed_room_group_ids() -> Array[String]:
	var result: Array[String] = []
	for group_id in groups.keys():
		var room_zone_id := get_room_zone_id_in_group(group_id)
		if room_zone_id != "" and is_room_dark(room_zone_id):
			result.append(group_id)
	return result


func get_room(room_id: String) -> RoomZone:
	return rooms_dict.get(room_id) as RoomZone


## Single "dark room" predicate: revealed but not lit.
func is_room_dark(zone_id: String) -> bool:
	return is_zone_revealed(zone_id) and not is_zone_lit(zone_id)


## Visited rooms without light — vulnerable zones for enemy spawn risk.
func get_dark_rooms() -> Array[RoomZone]:
	var dark_rooms: Array[RoomZone] = []
	for room: RoomZone in rooms_dict.values():
		if is_room_dark(room.zone_id):
			dark_rooms.append(room)
	return dark_rooms


## Visited rooms with light — safe, buildable zones.
func get_lit_rooms() -> Array[RoomZone]:
	var lit_rooms: Array[RoomZone] = []
	for room: RoomZone in rooms_dict.values():
		if is_zone_revealed(room.zone_id) and room.is_lit:
			lit_rooms.append(room)
	return lit_rooms


## Integrity check: the door-graph must match the room-graph derived from the
## zone-graph (rooms reachable through corridor-only chains). Logs every
## problem via QuestLogger.warn; returns false if any was found.
func validate_graph() -> bool:
	var problems: Array[String] = []

	for zone_id in zones.keys():
		var group_id: String = zones[zone_id]["group_id"]
		if not groups.has(group_id):
			problems.append("zone '%s' references unknown group '%s'" % [zone_id, group_id])
		for neighbor in (zones[zone_id]["neighbors"] as Array):
			if not zones.has(neighbor):
				problems.append("zone '%s' has unknown neighbor '%s'" % [zone_id, neighbor])
			elif not (zones[neighbor]["neighbors"] as Array).has(zone_id):
				problems.append("edge '%s' -> '%s' is not symmetric" % [zone_id, neighbor])

	for group_id in groups.keys():
		for zone_id in (groups[group_id] as Array):
			if not zones.has(zone_id):
				problems.append("group '%s' lists unknown zone '%s'" % [group_id, zone_id])
			elif zones[zone_id]["group_id"] != group_id:
				problems.append("zone '%s' listed in group '%s' but tagged '%s'" % [zone_id, group_id, zones[zone_id]["group_id"]])

	var expected := _derive_room_edges()
	var actual: Dictionary = {}
	for door in get_all_doors():
		if not (rooms_dict.has(door.room_a_id) and rooms_dict.has(door.room_b_id)):
			problems.append("door '%s' has unknown endpoint(s) '%s' / '%s'" % [door.door_id, door.room_a_id, door.room_b_id])
			continue
		actual[_edge_key(door.room_a_id, door.room_b_id)] = true

	for key in expected.keys():
		if not actual.has(key):
			problems.append("rooms %s are connected in the zone-graph but have no door" % key)
	for key in actual.keys():
		if not expected.has(key):
			problems.append("door between %s has no matching zone-graph connection" % key)

	for problem in problems:
		QuestLogger.warn(QuestLogger.Category.MAP, "RoomManager.validate_graph: %s." % problem)
	if problems.is_empty():
		QuestLogger.info(QuestLogger.Category.MAP, "RoomManager.validate_graph: OK (%d rooms, %d doors)." % [rooms_dict.size(), actual.size()])
	return problems.is_empty()


## Room<->room adjacency implied by the zone-graph: two rooms are adjacent when
## joined directly or through a chain of corridor zones. Keys from _edge_key().
func _derive_room_edges() -> Dictionary:
	var edges: Dictionary = {}
	for start_id in rooms_dict.keys():
		var visited: Dictionary = {start_id: true}
		var frontier: Array[String] = [start_id]
		while not frontier.is_empty():
			var current: String = frontier.pop_front()
			for neighbor in (zones[current]["neighbors"] as Array):
				if visited.has(neighbor) or not zones.has(neighbor):
					continue
				visited[neighbor] = true
				if zones[neighbor]["kind"] == "room":
					edges[_edge_key(start_id, neighbor)] = true
				else:
					frontier.append(neighbor)
	return edges


func _edge_key(a_id: String, b_id: String) -> String:
	return "%s<->%s" % ([a_id, b_id] if a_id < b_id else [b_id, a_id])


## BFS over `neighbors`, traversing only revealed zones. Returns the full
## path [from_id, ..., to_id], or [] when unreachable / ids unknown.
func find_zone_path(from_id: String, to_id: String) -> Array[String]:
	var result: Array[String] = []
	if not (zones.has(from_id) and zones.has(to_id)):
		return result
	if from_id == to_id:
		result.append(from_id)
		return result

	var frontier: Array[String] = [from_id]
	var came_from: Dictionary = {from_id: ""}

	while not frontier.is_empty():
		var current: String = frontier.pop_front()
		if current == to_id:
			break
		for neighbor in (zones[current]["neighbors"] as Array):
			if came_from.has(neighbor) or not is_zone_revealed(neighbor):
				continue
			came_from[neighbor] = current
			frontier.append(neighbor)

	if not came_from.has(to_id):
		return result

	var step: String = to_id
	while step != "":
		result.push_front(step)
		step = came_from[step]
	return result


# ─────────────────────────────────────────────
# PRESENTATION
# ─────────────────────────────────────────────
func set_current_zone(zone_id: String) -> void:
	if _current_zone_id != "" and zones.has(_current_zone_id):
		var prev: RoomZone = zones[_current_zone_id]["node"]
		if prev:
			prev.set_highlight(RoomZone.Highlight.NONE)
	_current_zone_id = zone_id
	var node: RoomZone = zones.get(zone_id, {}).get("node")
	if node:
		node.set_highlight(RoomZone.Highlight.CURRENT)


func set_zone_highlight(zone_id: String, state: int) -> void:
	var node: RoomZone = zones.get(zone_id, {}).get("node")
	if node:
		node.set_highlight(state)


func clear_highlights(except_zone_id: String = "") -> void:
	for zone_id in zones.keys():
		if zone_id == except_zone_id:
			continue
		var node: RoomZone = zones[zone_id]["node"]
		if node == null:
			continue
		node.set_highlight(RoomZone.Highlight.CURRENT if zone_id == _current_zone_id else RoomZone.Highlight.NONE)


# ─────────────────────────────────────────────
# PRESENTATION (single path; driven by is_zone_visible, never decides it)
# ─────────────────────────────────────────────
## Idempotent: pushes the zone's derived visibility to its RoomZone node and,
## when visible, paints its floor tiles. Zones stay hidden/inert until visible.
func apply_zone_visibility(zone_id: String) -> void:
	var node: RoomZone = zones.get(zone_id, {}).get("node")
	if node == null:
		return
	var v := is_zone_visible(zone_id)
	node.set_shown(v)
	if v:
		_paint_cells(get_cells(zone_id))
		if tile_renderer:
			tile_renderer.show_zone(zone_id)


## Discovery event handler: presents one newly revealed group (door tile first,
## then its zones), then updates door markers.
func on_group_revealed(group_id: String) -> void:
	_apply_group_door_cell(group_id)
	for zone_id in (groups.get(group_id, []) as Array):
		apply_zone_visibility(zone_id)
	refresh_door_visibility()
	if OS.is_debug_build():
		validate_visibility()


## Presents everything from current state (bootstrap; handles any initially
## revealed group, not just the start room).
func refresh_visibility() -> void:
	for group_id in groups.keys():
		_apply_group_door_cell(group_id)
	for zone_id in zones.keys():
		apply_zone_visibility(zone_id)
	refresh_door_visibility()


func refresh_door_visibility() -> void:
	for group_id in _doors_by_group.keys():
		var door: Door = _doors_by_group[group_id]
		door.visible = door_discovered(door)
		door.set_leaf(door.is_opened())
		if door.visible and tile_renderer:  # the wall that hid a loop's door gives way to it
			tile_renderer.open_mouth(door.door_id, door.from_zone_id)


## The door shows and may be opened: its room is discovered and, for a loop corridor (it reveals no
## room), the far one too, or it would end at a wall of fog with no door (reliquia-49). A secret one
## only once its group opened by itself.
func door_discovered(door: Door) -> bool:
	if door.from_zone_id != "" and not is_zone_visible(door.from_zone_id):
		return false
	if door.is_secret:
		return is_group_revealed(door.target_room_id)
	return is_group_revealed(door.target_room_id) or get_room_zone_id_in_group(door.target_room_id) != "" or is_zone_visible(door.room_b_id)


## Dev check: fog tiles and RoomZone display must agree with is_zone_visible
## (FloorGenerator/RoomZone hold no discovery state of their own). Warns per
## divergence; skipped when the whole map is force-filled for debugging.
func validate_visibility() -> bool:
	var floor_gen := tilemap as FloorGenerator
	if floor_gen == null or floor_gen.auto_fill_full_map:
		return true
	var problems: Array[String] = []
	for zone_id in zones.keys():
		var v := is_zone_visible(zone_id)
		var node: RoomZone = zones[zone_id].get("node")
		if node != null and node.is_shown() != v:
			problems.append("zone '%s' visible=%s but RoomZone shown=%s" % [zone_id, v, node.is_shown()])
		for cell in get_cells(zone_id):
			if floor_gen.is_cell_filled(cell) != v:
				problems.append("zone '%s' visible=%s but tile %s filled=%s" % [zone_id, v, cell, not v])
				break
	for problem in problems:
		QuestLogger.warn(QuestLogger.Category.MAP, "RoomManager.validate_visibility: %s." % problem)
	if problems.is_empty():
		QuestLogger.info(QuestLogger.Category.MAP, "RoomManager.validate_visibility: OK.")
	return problems.is_empty()


func _apply_group_door_cell(group_id: String) -> void:
	var door := get_door_for_group(group_id)
	if door == null or not is_group_revealed(group_id):
		return
	var door_cell: Array[Vector2i] = [door.cell]
	_paint_cells(door_cell)


func _paint_cells(cells: Array[Vector2i]) -> void:
	if tilemap is FloorGenerator:
		(tilemap as FloorGenerator).fill_cells(cells)


# ─────────────────────────────────────────────
# INTERNAL
# ─────────────────────────────────────────────
func _rect_cells(rect: Rect2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for x in range(rect.position.x, rect.position.x + rect.size.x):
		for y in range(rect.position.y, rect.position.y + rect.size.y):
			cells.append(Vector2i(x, y))
	return cells
