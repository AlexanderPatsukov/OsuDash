class_name PlayerView
extends Node2D
## Visual representation of the player (icon per gamemode).

var rot := 0.0
var anim := 0.0
var p1 := Color8(125, 255, 0)
var p2 := Color8(0, 255, 255)
var mode := 0
var flip := false
var mini_scale := 1.0
var _target_mini := 1.0
var squash := 0.0


func update_from(sim: PlayerSim, delta: float) -> void:
	position = GDC.w2s(sim.x, sim.y)
	if sim.mode != mode:
		mode = sim.mode
		rot = 0.0
	flip = sim.gs < 0.0
	_target_mini = 0.6 if sim.is_mini else 1.0
	mini_scale = lerpf(mini_scale, _target_mini, minf(1.0, delta * 12.0))
	match sim.mode:
		GDC.CUBE:
			if sim.on_ground:
				var target := snappedf(rot, PI * 0.5)
				rot = lerp_angle(rot, target, minf(1.0, delta * 22.0))
			else:
				rot += delta * 7.0 * sim.gs
		GDC.SHIP:
			var t := -atan2(sim.vy, sim.speed * 2.2)
			rot = lerp_angle(rot, t, minf(1.0, delta * 16.0))
		GDC.WAVE:
			rot = -atan2(sim.vy, sim.speed)
			if sim.on_ground or absf(sim.vy) < 0.01:
				rot = 0.0
		GDC.BALL:
			rot += delta * sim.speed * 0.9 * sim.gs
		GDC.UFO:
			rot = lerp_angle(rot, clampf(-sim.vy * 0.02, -0.3, 0.3), minf(1.0, delta * 10.0))
		GDC.ROBOT, GDC.SPIDER:
			rot = 0.0
			if sim.on_ground:
				anim += delta * sim.speed * 0.22
	squash = maxf(0.0, squash - delta * 6.0)
	queue_redraw()


func _draw() -> void:
	var s := mini_scale
	var fl := flip and mode != GDC.CUBE and mode != GDC.BALL and mode != GDC.WAVE
	GDDraw.draw_icon(self, mode, Vector2.ZERO, s, rot, p1, p2, fl, anim)
