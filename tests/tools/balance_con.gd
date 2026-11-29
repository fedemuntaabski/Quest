extends "res://tests/test_balance.gd"

## heroes-48: test_balance over what-if data (the "data json" of sweep.gd), the .tres untouched.
##   godot --headless --path . --script res://tests/tools/balance_con.gd -- '{"characters/ranger.base_hp": 23}'

const Sweep := preload("res://tests/tools/sweep.gd")


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var keep := Sweep.apply_data(a[0] if a.size() > 0 else "")
	super._initialize()
	keep.clear()
