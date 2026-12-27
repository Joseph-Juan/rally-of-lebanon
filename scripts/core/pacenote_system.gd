class_name PacenoteSystem
extends Node

## Tracks progress along the SS1 spline and emits upcoming co-driver pacenote callouts.

signal note_triggered(note: Dictionary)

var notes: Array = []
var next_index: int = 0
var active_note: Dictionary = {}
var active_timer: float = 0.0


func load_notes(pacenotes: Array) -> void:
	notes = pacenotes.duplicate(true)
	reset()


func reset() -> void:
	next_index = 0
	active_note = {}
	active_timer = 0.0


func update_distance(dist_m: float, delta: float) -> void:
	if active_timer > 0.0:
		active_timer -= delta
		if active_timer <= 0.0:
			active_note = {}

	while next_index < notes.size():
		var note: Dictionary = notes[next_index]
		if dist_m >= float(note.get("trigger_m", 0.0)):
			active_note = note
			active_timer = 4.6
			note_triggered.emit(note)
			next_index += 1
		else:
			break
