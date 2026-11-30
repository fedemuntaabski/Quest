extends Area2D
class_name Relic

## Relic: clickable pickup in the start room (just above its center). Click
## plumbing mirrors Door.gd. RelicController owns the pickup rule (exit room
## discovered + hero in the start room), the confirmation dialog and the
## extraction kick-off.

signal relic_clicked(relic: Relic)
## reliquia-49: its life = the party's Brasas (ResourceManager).
signal hp_changed(current: int, maximum: int)
## true on a hit, false UNDER_ATTACK_SEC after the last one (HUD alert).
signal under_attack_changed(active: bool)
## A hit took `lost` Brasas (host, and the client's mirror).
signal hit_taken(lost: int)
## A hit took the last Brasa: Main2d applies the usual defeat.
signal destroyed
## It fell with its carrier (true) or a hero took it (false): marker, HUD, minimap.
signal drop_changed(dropped: bool)

const FLASH_SHADER := preload("res://resources/shaders/white_flash.gdshader")
const FLASH_SEC := 0.15
const UNDER_ATTACK_SEC := 1.5
## Crack i shows once the Brasas <= CRACK_THRESHOLDS[i] of full_embers (local px polylines).
const CRACK_THRESHOLDS := [0.75, 0.5, 0.25]
const UNSHADED: Material = preload("res://resources/maps/unshaded_material.tres")
const DROP_MARKER_RADIUS := 34.0
## Over the fallen hero's body (heroes: z 2).
const DROPPED_Z := 6
const CRACK_LINES := [
	[Vector2(-2, -14), Vector2(2, -8), Vector2(-3, -3)],
	[Vector2(6, -6), Vector2(1, 0), Vector2(5, 7)],
	[Vector2(-8, 2), Vector2(-3, 6), Vector2(-6, 13)],
]

const BAR_SIZE := Vector2(44, 6)
## Above the gem: heroes stand right below it.
const BAR_TEXT_INTENSITY := 1.3
const BAR_OFFSET := Vector2(-22, -30)

## Brasas that make it whole: cracks and bar are measured against it (FloorConfig.relic_full_embers, by floor).
var full_embers: int = 40
## Brasas its hits have burnt this floor (RunState: the client replays the difference).
var embers_lost: int = 0
## Tests: hits are felt but cost nothing.
var immune: bool = false
var broken: bool = false
var under_attack: bool = false
var cracks: Array[Line2D] = []
## Zone where the carrier fell; "" = at its start-room spot or carried.
var drop_zone_id: String = ""
var _picked_up: bool = false
var _flash_material: ShaderMaterial
var _flash_tween: Tween
var _attack_timer: Timer
var _drop_marker: Node2D
var _drop_tween: Tween
var _bar: Node2D


func _ready() -> void:
	add_to_group("relic")
	var resources := ManagerLocator.get_resource_manager()
	if resources:
		resources.resource_changed.connect(_on_resource_changed)
	z_index = 2
	input_event.connect(_on_input_event)
	_build_feedback()
	_update_cracks()


func embers() -> int:
	var resources := ManagerLocator.get_resource_manager()
	return resources.get_resource("embers") if resources else full_embers


## 0..1: Brasas over full_embers (the bar under it).
func bar_ratio() -> float:
	return clampf(float(embers()) / maxi(full_embers, 1), 0.0, 1.0)


func _on_resource_changed(key: String, amount: int, _delta: int) -> void:
	if key == "embers":
		_update_cracks()
		hp_changed.emit(amount, full_embers)


func _on_input_event(_viewport: Node, event: InputEvent, _shape_idx: int) -> void:
	if _picked_up:
		return
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	if get_viewport().is_input_handled():
		return
	relic_clicked.emit(self)
	get_viewport().set_input_as_handled()


func take_damage(amount: int) -> void:
	if broken or amount <= 0:
		return
	var resources := ManagerLocator.get_resource_manager()
	var extraction := ManagerLocator.get_extraction_manager()
	if extraction and extraction.current_phase == ExtractionManager.Phase.EXTRACTION:
		return  # reliquia-50: carried to the exit, its Brasas are safe
	if immune or resources == null:
		show_hit(0)
		return
	var floor_manager := ManagerLocator.get_floor_manager()
	show_hit(resources.burn_embers(floor_manager.relic_hit_cost(amount) if floor_manager else amount))
	if embers() <= 0:
		broken = true
		QuestLogger.info(QuestLogger.Category.RELIC, "Relic destroyed: a hit took the last Brasa.")
		destroyed.emit()


## Flash, number and alert of a hit that took `lost` Brasas (also the client's mirror, RunState).
func show_hit(lost: int) -> void:
	embers_lost += lost
	_play_hit(lost)
	_set_under_attack(true)
	hit_taken.emit(lost)
	_attack_timer.start(UNDER_ATTACK_SEC)


## 0 = intact .. CRACK_THRESHOLDS.size() = most cracked.
func crack_stage() -> int:
	var stage := 0
	for threshold in CRACK_THRESHOLDS:
		if embers() <= threshold * full_embers:
			stage += 1
	return stage


func is_alive() -> bool:
	return not broken


## The hero carrying it, or null while it sits in the start room.
func get_carrier() -> Player:
	for hero in ManagerLocator.get_heroes():
		if hero.is_carrying_relic:
			return hero
	return null


## Where raiders must go: the carrier once picked up, else where the Relic lies
## (its start-room spot, or where the carrier fell).
func get_target_position() -> Vector2:
	var carrier := get_carrier()
	return carrier.global_position if carrier else global_position


func get_target_zone(room_manager: RoomManager) -> String:
	var carrier := get_carrier()
	if carrier:
		return carrier.current_zone_id
	return drop_zone_id if drop_zone_id != "" else room_manager.get_start_zone_id()


## True while a hero carries it (hidden, `_picked_up`).
func is_carried() -> bool:
	return _picked_up


## True while it lies where its carrier fell (another hero can take it from there).
func is_dropped() -> bool:
	return not _picked_up and drop_zone_id != ""


func pick_up() -> void:
	_picked_up = true
	var was_dropped := drop_zone_id != ""
	drop_zone_id = ""
	visible = false
	input_pickable = false
	_set_drop_marker(false)
	if was_dropped:
		drop_changed.emit(false)


## The carrier fell: the Relic stays on the floor of `zone_id` at `world_position`, clickable again.
func drop_at(zone_id: String, world_position: Vector2) -> void:
	_picked_up = false
	drop_zone_id = zone_id
	global_position = world_position
	visible = true
	input_pickable = true
	_set_drop_marker(true)
	drop_changed.emit(true)
	QuestLogger.info(QuestLogger.Category.RELIC, "Relic dropped in '%s'." % zone_id)


func get_icon() -> Texture2D:
	return $Pickup/Sprite2D.texture


func is_drop_marker_visible() -> bool:
	return _drop_marker != null and _drop_marker.visible


## Pulsing ring + name: the Relic lies under a body and must be findable.
func _set_drop_marker(on: bool) -> void:
	if _drop_marker == null:
		_build_drop_marker()
	z_index = DROPPED_Z if on else 2
	_drop_marker.visible = on
	if _drop_tween:
		_drop_tween.kill()
	_drop_marker.modulate.a = 1.0
	if on and not Accessibility.reduce_flashes:
		_drop_tween = create_tween().set_loops().set_ignore_time_scale()
		_drop_tween.tween_property(_drop_marker, "modulate:a", 0.35, 0.5)
		_drop_tween.tween_property(_drop_marker, "modulate:a", 1.0, 0.5)


func _build_drop_marker() -> void:
	_drop_marker = Node2D.new()
	_drop_marker.name = "DropMarker"
	var ring := Line2D.new()
	ring.width = 3.0
	ring.default_color = QuestPalette.GOLD_LIGHT
	ring.closed = true
	ring.material = UNSHADED
	for i in 32:
		ring.add_point(Vector2.RIGHT.rotated(TAU * i / 32.0) * DROP_MARKER_RADIUS)
	_drop_marker.add_child(ring)
	var label := Label.new()
	label.text = "Reliquia"
	label.material = UNSHADED
	label.add_theme_color_override("font_color", QuestPalette.GOLD_LIGHT)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 5)
	label.position = Vector2(-30, -DROP_MARKER_RADIUS - 26)
	_drop_marker.add_child(label)
	add_child(_drop_marker)


func _build_feedback() -> void:
	_flash_material = ShaderMaterial.new()
	_flash_material.shader = FLASH_SHADER
	$Pickup/Sprite2D.material = _flash_material
	for points in CRACK_LINES:
		var line := Line2D.new()
		line.points = PackedVector2Array(points)
		line.width = 1.5
		line.default_color = Color(0.1, 0.02, 0.02, 0.9)
		line.z_index = 1
		line.visible = false
		add_child(line)
		cracks.append(line)
	_bar = Node2D.new()
	_bar.name = "EmbersBar"
	_bar.material = UNSHADED
	_bar.position = BAR_OFFSET
	_bar.draw.connect(_draw_bar)
	add_child(_bar)
	_attack_timer = Timer.new()
	_attack_timer.one_shot = true
	_attack_timer.timeout.connect(_set_under_attack.bind(false))
	add_child(_attack_timer)


func _update_cracks() -> void:
	var stage := crack_stage()
	for i in cracks.size():
		cracks[i].visible = i < stage
	_bar.queue_redraw()


func _draw_bar() -> void:
	_bar.draw_rect(Rect2(Vector2.ZERO, BAR_SIZE).grow(1.0), Color.BLACK)
	_bar.draw_rect(Rect2(Vector2.ZERO, Vector2(BAR_SIZE.x * bar_ratio(), BAR_SIZE.y)), QuestPalette.GOLD if crack_stage() < CRACK_THRESHOLDS.size() else QuestPalette.BLOOD_LIGHT)


func _set_under_attack(active: bool) -> void:
	if under_attack != active:
		under_attack = active
		under_attack_changed.emit(active)


## White flash on the sprite (hidden once carried) + the damage number where raiders strike.
func _play_hit(amount: int) -> void:
	if _flash_tween:
		_flash_tween.kill()
	if not Accessibility.reduce_flashes:
		_flash_material.set_shader_parameter("flash", 1.0)
		_flash_tween = create_tween().set_ignore_time_scale()
		_flash_tween.tween_property(_flash_material, "shader_parameter/flash", 0.0, FLASH_SEC)
	FloatingTextManager.say(get_target_position() + Vector2(0, -44), "-%d %s" % [amount, "Brasa" if amount == 1 else "Brasas"], QuestPalette.GOLD_LIGHT, true, BAR_TEXT_INTENSITY)  # over the bar: red on the gem was unreadable
	var vfx := ManagerLocator.get_vfx_manager()
	if vfx:
		vfx.hurt(get_target_position(), amount, full_embers)
