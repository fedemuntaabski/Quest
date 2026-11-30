extends HBoxContainer
class_name StatPanelUI

## Top-left resource bar: per resource an icon, the amount and the per-turn
## gain (ResourceManager.get_turn_yield).

@onready var amount_labels := {
	"iron": $ChipIron/LabelIron as Label,
	"food": $ChipFood/LabelFood as Label,
	"lore": $ChipLore/LabelLore as Label,
	"embers": $ChipEmbers/LabelEmbers as Label,
}

@onready var gain_labels := {
	"iron": $ChipIron/GainIron as Label,
	"food": $ChipFood/GainFood as Label,
	"lore": $ChipLore/GainLore as Label,
	"embers": $ChipEmbers/GainEmbers as Label,
}


## balance-51: "-N" over the Brasas number (outside the row, so the bar keeps its width).
var _loss: Label
## Clears the panel's top padding: "9-1" side by side read as a sum.
const LOSS_GAP := 6.0
var _embers_tween: Tween


func _ready() -> void:
	_loss = Label.new()
	_loss.name = "Loss"
	_loss.visible = false
	_loss.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_loss.add_theme_font_size_override("font_size", Accessibility.font(20))
	_loss.add_theme_color_override("font_color", QuestPalette.BLOOD_LIGHT)
	_loss.add_theme_color_override("font_outline_color", Color.BLACK)
	_loss.add_theme_constant_override("outline_size", 6)
	amount_labels["embers"].add_child(_loss)


## The Relic is being hit: the Brasas number turns red and blinks ("Reducir destellos": steady red).
func set_embers_alert(active: bool) -> void:
	var label: Label = amount_labels["embers"]
	if _embers_tween:
		_embers_tween.kill()
	label.self_modulate.a = 1.0
	if not active:
		_loss.visible = false
		label.remove_theme_color_override("font_color")
		return
	label.add_theme_color_override("font_color", QuestPalette.BLOOD_LIGHT)
	if Accessibility.reduce_flashes:
		return
	_embers_tween = create_tween().set_loops().set_ignore_time_scale()
	_embers_tween.tween_property(label, "self_modulate:a", 0.3, 0.25)
	_embers_tween.tween_property(label, "self_modulate:a", 1.0, 0.25)


## A hit on the Relic took `lost` Brasas (0 = it was felt but cost nothing).
func show_embers_loss(lost: int) -> void:
	_loss.text = "-%d" % lost
	_loss.visible = lost > 0
	_loss.reset_size()
	var number: Label = amount_labels["embers"]
	_loss.position = Vector2((number.size.x - _loss.size.x) / 2.0, -_loss.size.y - LOSS_GAP)


func update_resource(key: String, amount: int) -> void:
	var label: Label = amount_labels.get(key)
	if label:
		label.text = str(amount)


## Hidden when the resource has no per-turn income (embers today).
func update_gain(key: String, amount: int) -> void:
	var label: Label = gain_labels.get(key)
	if label == null:
		return
	label.text = "+%d" % amount
	label.visible = amount > 0
