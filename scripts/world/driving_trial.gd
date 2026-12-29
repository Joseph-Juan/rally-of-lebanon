class_name DrivingTrial
extends RefCounted

## Coordinates are local to Cedar Field, driving along -Z. Scoring never
## modifies the car. The timing planes pass through the first and last cones.
enum Kind { NONE, SLALOM, LANE_CHANGE }
const START := 55.0
const STEP := 30.48
const HALF := Vector2(0.90, 2.13)
const RADIUS := 0.15
const GATE_HALF := 1.8
const RUNOUT := 20.0
const EPS := 0.00001
var kind: Kind
var rows: Array[Vector2] = []
var cones: Array[Vector2] = []
var passed := 0
var side := 0
var elapsed := 0.0
var entry_kmh := 0.0
var speed_kmh := 0.0
var failure := ""
var complete := false
var _previous := Vector2(0, 212)
var _yaw := 0.0


func _init(test: Kind, mirror: int = 1) -> void:
	kind = test
	if kind == Kind.SLALOM:
		for i in 7:
			rows.append(Vector2(0, START - STEP * i))
		cones.assign(rows)
	elif kind == Kind.LANE_CHANGE:
		for zone in [Vector2(0, 0), Vector2(-3.5 * mirror, 36), Vector2(0, 74)]:
			for j in 3:
				var row := Vector2(zone.x, START - zone.y - j * 6)
				rows.append(row)
				cones.append(row - Vector2.RIGHT * GATE_HALF)
				cones.append(row + Vector2.RIGHT * GATE_HALF)


static func _gap(p: Vector2, yaw: float, cone: Vector2) -> float:
	# Positive Godot yaw rotates forward towards -X.
	var outside := (cone - p).rotated(yaw).abs() - HALF
	return outside.max(Vector2.ZERO).length() - RADIUS


static func touches(p: Vector2, yaw: float, cone: Vector2) -> bool:
	return _gap(p, yaw, cone) <= EPS


static func swept_hit(a: Vector2, ay: float, b: Vector2, by: float, cone: Vector2) -> bool:
	# Bound motion of every body point from the midpoint. Only subdivide
	# intervals where a touch cannot be excluded. Includes rotation in place.
	var angle := angle_difference(ay, by)
	var motion := (a.distance_to(b) + HALF.length() * absf(angle)) * 0.5
	var mid := a.lerp(b, 0.5)
	var heading := ay + 0.5 * angle
	var gap := _gap(mid, heading, cone)
	if gap > motion + EPS:
		return false
	if gap <= EPS or motion < 0.0001:
		return true
	return swept_hit(a, ay, mid, heading, cone) or swept_hit(mid, heading, b, by, cone)


func sample(p: Vector2, yaw: float, dt: float) -> void:
	if complete or not failure.is_empty() or rows.is_empty():
		return
	var advance := _previous.y - p.y
	if dt <= 0 or p.distance_to(_previous) > 2.0:
		failure = "Restart from the grid"
	elif absf(p.x) > 7.0:
		failure = "Outside the lane"
	elif cos(yaw) <= 0.0 or advance < -0.002:
		failure = "Wrong direction"
	if not failure.is_empty():
		return
	for cone in cones:
		if absf(p.y - cone.y) <= 2.5 + absf(advance) and swept_hit(_previous, _yaw, p, yaw, cone):
			failure = "Cone contact"
			return
	if passed < rows.size():
		var row := rows[passed]
		if p.y <= row.y and advance > 0:
			var fraction := clampf((_previous.y - row.y) / advance, 0, 1)
			var x := lerpf(_previous.x, p.x, fraction)
			if kind == Kind.SLALOM:
				if passed > 0 and x * side <= 0:
					failure = "Wrong side of cone %d" % (passed + 1)
					return
				side = -1 if x > 0 else 1
			elif absf(x - row.x) >= GATE_HALF:
				failure = "Missed gate %d" % (passed + 1)
				return
			if passed == 0:
				entry_kmh = 3.6 * advance / dt
				elapsed = dt * (1.0 - fraction)
			else:
				elapsed += dt * (fraction if passed == rows.size() - 1 else 1.0)
			passed += 1
		elif passed > 0:
			elapsed += dt
	elif p.y <= rows[-1].y - RUNOUT:
		if absf(p.x) > 3.0 or cos(yaw) < cos(deg_to_rad(15)):
			failure = "Unsettled exit"
		else:
			complete = true
			speed_kmh = (START - rows[-1].y) * 3.6 / elapsed
	_previous = p
	_yaw = yaw


func instruction(p: Vector2) -> String:
	if not failure.is_empty():
		return failure.to_upper() + "   •   RETRY"
	if complete:
		return "CLEAN   •   %.1f km/h AVG" % speed_kmh
	if passed == rows.size():
		return "STRAIGHTEN    •    %d m" % ceili(p.y - rows[-1].y + RUNOUT)
	var row := rows[passed]
	var direction := "EITHER SIDE" if passed == 0 else ("LEFT" if side < 0 else "RIGHT")
	if kind == Kind.LANE_CHANGE:
		direction = "LEFT LANE" if row.x < 0 else "CENTER"
	return "%s    •    %d m" % [direction, maxi(0, ceili(p.y - row.y))]
