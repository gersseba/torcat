class_name GoalBeacon
extends Node2D

## Marks the tile that ends a story level: a pulsing golden ring with a small pennant.

const GOLD := Color("f2c14e")
const POLE := Color("5b3a1e")
const PENNANT := Color("d9552b")

var extra_offsets := PackedVector2Array()
var _pulse := 0.0


func _ready() -> void:
	z_index = 2
	var tween := create_tween().set_loops()
	tween.tween_property(self, "_pulse", 1.0, 0.9).set_trans(Tween.TRANS_SINE)
	tween.tween_property(self, "_pulse", 0.0, 0.9).set_trans(Tween.TRANS_SINE)


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var radius := 24.0 + 5.0 * _pulse
	var ring := Color(GOLD, 0.45 + 0.35 * (1.0 - _pulse))
	for offset in [Vector2.ZERO] + Array(extra_offsets):
		draw_arc(offset, radius, 0.0, TAU, 32, ring, 4.0)
		draw_circle(offset, 18.0, Color(GOLD, 0.18))
	draw_rect(Rect2(-2, -30, 4, 32), POLE)
	draw_colored_polygon(PackedVector2Array([Vector2(2, -30), Vector2(20, -24), Vector2(2, -17)]), PENNANT)
