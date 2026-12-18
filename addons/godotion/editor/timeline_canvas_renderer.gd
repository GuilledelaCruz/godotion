@tool
extends RefCounted

## Drawing half of [TimelineCanvas].
##
## Split out so the canvas keeps input, hit-testing and view state while this
## owns the pixels. Every call still draws through the canvas that invoked
## [method render], so Godot's NOTIFICATION_DRAW context and the canvas's own
## clip/transform apply unchanged.

const GodotionTheme := preload("res://addons/godotion/editor/godotion_theme.gd")


static func render(canvas) -> void:
	var font := GodotionTheme.font()
	var fsize := GodotionTheme.font_size()
	var bg := GodotionTheme.color(&"dark_color_2", Color("21262d"))
	var gutter_bg := GodotionTheme.color(&"dark_color_3", Color("1a1e24"))
	var line_col := GodotionTheme.color(&"contrast_color_1", Color(1, 1, 1, 0.08))
	var text_col := GodotionTheme.color(&"font_color", Color("d4d7dd"))
	var accent := GodotionTheme.color(&"accent_color", Color("4b9fea"))

	canvas.draw_rect(Rect2(Vector2.ZERO, canvas.size), bg)
	canvas._sync_scrollbars()

	if canvas.timeline == null:
		var msg := "Select a MotionPlayer, or create a timeline to begin."
		canvas.draw_string(font, Vector2(canvas.GUTTER_W * 0.5, canvas.size.y * 0.5), msg,
			HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color(text_col, 0.6))
		return

	_draw_lane_background(canvas, line_col)
	_draw_ruler(canvas, font, fsize, text_col, line_col, accent)
	_draw_tracks(canvas, font, fsize, text_col, line_col)
	_draw_gutter(canvas, font, fsize, text_col, gutter_bg, line_col)
	_draw_box(canvas, accent)
	_draw_playhead(canvas, font, fsize, accent)


static func _draw_lane_background(canvas, line_col: Color) -> void:
	var lane_h: float = canvas.size.y - canvas.RULER_H
	# Shade beyond the authored duration so overruns are obvious.
	var end_x: float = canvas.time_to_x(canvas.timeline.duration)
	if end_x < canvas.size.x:
		canvas.draw_rect(Rect2(maxf(end_x, canvas.GUTTER_W), canvas.RULER_H, canvas.size.x - maxf(end_x, canvas.GUTTER_W), lane_h),
			Color(0, 0, 0, 0.18))

	# Shade outside the loop region, which reads as "this part will not play".
	if canvas.timeline.loop_region_enabled and canvas.timeline.loop_region_end > canvas.timeline.loop_region_start:
		var rs: float = canvas.time_to_x(canvas.timeline.loop_region_start)
		var re: float = canvas.time_to_x(canvas.timeline.loop_region_end)
		if rs > canvas.GUTTER_W:
			canvas.draw_rect(Rect2(canvas.GUTTER_W, canvas.RULER_H, minf(rs, canvas.size.x) - canvas.GUTTER_W, lane_h), Color(0, 0, 0, 0.22))
		if re < canvas.size.x:
			canvas.draw_rect(Rect2(maxf(re, canvas.GUTTER_W), canvas.RULER_H, canvas.size.x - maxf(re, canvas.GUTTER_W), lane_h), Color(0, 0, 0, 0.22))

	for i in range(canvas.rows().size()):
		var y: float = canvas.row_y(i)
		if y + canvas.ROW_H < canvas.RULER_H or y > canvas.size.y:
			continue
		if i % 2 == 1:
			canvas.draw_rect(Rect2(canvas.GUTTER_W, y, canvas.size.x - canvas.GUTTER_W, canvas.ROW_H), Color(1, 1, 1, 0.02))
		canvas.draw_line(Vector2(canvas.GUTTER_W, y + canvas.ROW_H), Vector2(canvas.size.x, y + canvas.ROW_H), line_col, 1.0)


static func _draw_ruler(canvas, font: Font, fsize: int, text_col: Color, line_col: Color, accent: Color) -> void:
	canvas.draw_rect(Rect2(0, 0, canvas.size.x, canvas.RULER_H), GodotionTheme.color(&"dark_color_1", Color("15191e")))

	var step := _pick_ruler_step(canvas)
	var t := floorf(canvas.view.pan_time / step) * step
	while true:
		var x: float = canvas.time_to_x(t)
		if x > canvas.size.x:
			break
		if x >= canvas.GUTTER_W:
			canvas.draw_line(Vector2(x, 0), Vector2(x, canvas.size.y), line_col, 1.0)
			canvas.draw_string(font, Vector2(x + 4, canvas.RULER_H - 8), _format_time(canvas, t),
				HORIZONTAL_ALIGNMENT_LEFT, -1, fsize - 2, Color(text_col, 0.75))
		t += step
	canvas.draw_line(Vector2(0, canvas.RULER_H), Vector2(canvas.size.x, canvas.RULER_H), line_col, 1.0)

	_draw_loop_region(canvas, accent)
	_draw_markers(canvas, font, fsize, text_col)


static func _draw_loop_region(canvas, accent: Color) -> void:
	if not canvas.timeline.loop_region_enabled or canvas.timeline.loop_region_end <= canvas.timeline.loop_region_start:
		return
	var rs: float = clampf(canvas.time_to_x(canvas.timeline.loop_region_start), canvas.GUTTER_W, canvas.size.x)
	var re: float = clampf(canvas.time_to_x(canvas.timeline.loop_region_end), canvas.GUTTER_W, canvas.size.x)
	canvas.draw_rect(Rect2(rs, 0, re - rs, 4), Color(accent, 0.8))
	# Grab handles at each edge.
	canvas.draw_rect(Rect2(rs - 2, 0, 4, canvas.RULER_H), Color(accent, 0.5))
	canvas.draw_rect(Rect2(re - 2, 0, 4, canvas.RULER_H), Color(accent, 0.5))


static func _draw_markers(canvas, font: Font, fsize: int, text_col: Color) -> void:
	for marker in canvas.timeline.get_valid_markers():
		var x: float = canvas.time_to_x(marker.time)
		if x < canvas.GUTTER_W or x > canvas.size.x:
			continue
		canvas.draw_line(Vector2(x, canvas.RULER_H), Vector2(x, canvas.size.y), Color(marker.color, 0.28), 1.0)
		var flag := PackedVector2Array([
			Vector2(x, canvas.RULER_H - 12), Vector2(x + 9, canvas.RULER_H - 9),
			Vector2(x, canvas.RULER_H - 6),
		])
		canvas.draw_colored_polygon(flag, marker.color)
		canvas.draw_string(font, Vector2(x + 12, canvas.RULER_H - 6), marker.name,
			HORIZONTAL_ALIGNMENT_LEFT, 90, fsize - 3, Color(text_col, 0.8))


static func _pick_ruler_step(canvas) -> float:
	var frame: float = 1.0 / float(maxi(1, canvas.timeline.fps if canvas.timeline != null else 60))
	var candidates := [frame, frame * 2.0, frame * 5.0, 0.1, 0.25, 0.5, 1.0, 2.0, 5.0, 10.0, 30.0, 60.0, 300.0]
	for candidate in candidates:
		if candidate * canvas.view.pixels_per_second >= 64.0:
			return candidate
	return candidates[candidates.size() - 1]


static func _format_time(canvas, t: float) -> String:
	if canvas.timeline != null and canvas.show_frames:
		return "%d" % roundi(t * float(canvas.timeline.fps))
	if canvas.view.pixels_per_second > 400.0:
		return "%.2fs" % t
	if t >= 60.0:
		return "%d:%05.2f" % [int(t / 60.0), fmod(t, 60.0)]
	return "%.2fs" % t


static func _draw_tracks(canvas, font: Font, fsize: int, text_col: Color, line_col: Color) -> void:
	var track_rows: Array[MotionTrack] = canvas.rows()
	for i in range(track_rows.size()):
		var track: MotionTrack = track_rows[i]
		var y: float = canvas.row_y(i)
		if y + canvas.ROW_H < canvas.RULER_H or y > canvas.size.y:
			continue
		var accent := GodotionTheme.accent_for(track)
		if not track.enabled:
			accent = Color(accent, 0.35)
		var mid: float = y + canvas.ROW_H * 0.5

		# Span bar between the first and last key, in timeline space. Trigger
		# tracks get none: nothing is interpolated between two cues, and a bar
		# joining them would claim otherwise.
		var track_keys := track.get_valid_keys()
		if track_keys.size() > 1 and not track.is_trigger():
			var x0: float = canvas.time_to_x(track_keys[0].time + track.time_offset)
			var x1: float = canvas.time_to_x(track_keys[track_keys.size() - 1].time + track.time_offset)
			var from_x := maxf(x0, canvas.GUTTER_W)
			var to_x := minf(x1, canvas.size.x)
			if to_x > from_x:
				canvas.draw_line(Vector2(from_x, mid), Vector2(to_x, mid), Color(accent, 0.45), 2.0)

		for key in track_keys:
			var x: float = canvas.time_to_x(key.time + track.time_offset)
			if x < canvas.GUTTER_W - canvas.KEY_RADIUS or x > canvas.size.x + canvas.KEY_RADIUS:
				continue
			if track.is_trigger():
				_draw_trigger_key(canvas, Vector2(x, mid), accent, canvas.view.is_selected(key))
			else:
				_draw_key(canvas, Vector2(x, mid), accent, canvas.view.is_selected(key), key.interp)

		# Drop indicator while reordering rows. A target one past the last row
		# means "drop at the end", drawn on that row's bottom edge.
		if canvas._drag_mode == canvas.DragMode.ROW:
			if canvas._drag_row_to == i:
				canvas.draw_line(Vector2(0, y), Vector2(canvas.size.x, y), Color(1, 1, 1, 0.7), 2.0)
			elif canvas._drag_row_to == track_rows.size() and i == track_rows.size() - 1:
				canvas.draw_line(Vector2(0, y + canvas.ROW_H), Vector2(canvas.size.x, y + canvas.ROW_H), Color(1, 1, 1, 0.7), 2.0)


## A cue, not a pose. Drawn as a stem with a pennant so it cannot be mistaken
## for any of the interpolation glyphs below — a trigger key has no
## interpolation to encode, and reading one as "linear" would be misleading.
static func _draw_trigger_key(canvas, center: Vector2, accent: Color, selected: bool) -> void:
	var r: float = canvas.KEY_RADIUS
	var outline_col := Color(1, 1, 1, 0.95) if selected else Color(0, 0, 0, 0.6)
	canvas.draw_line(center + Vector2(0, -r), center + Vector2(0, r), accent, 2.0)
	var points := PackedVector2Array([
		center + Vector2(0, -r), center + Vector2(r * 1.4, -r * 0.45),
		center + Vector2(0, 0.1 * r),
	])
	canvas.draw_colored_polygon(points, accent)
	var outline := points.duplicate()
	outline.append(points[0])
	canvas.draw_polyline(outline, outline_col, 1.5)


## Key glyphs encode interpolation, so the mode is readable without clicking:
## square holds, diamond is linear, the eases lean, bezier is a circle.
static func _draw_key(canvas, center: Vector2, accent: Color, selected: bool, interp: int) -> void:
	var r: float = canvas.KEY_RADIUS
	var outline_col := Color(1, 1, 1, 0.95) if selected else Color(0, 0, 0, 0.6)
	if interp == MotionKey.Interp.BEZIER:
		canvas.draw_circle(center, r, accent)
		canvas.draw_arc(center, r, 0.0, TAU, 16, outline_col, 1.5)
		return
	var points: PackedVector2Array
	match interp:
		MotionKey.Interp.CONSTANT:
			points = PackedVector2Array([
				center + Vector2(-r, -r), center + Vector2(r, -r),
				center + Vector2(r, r), center + Vector2(-r, r),
			])
		MotionKey.Interp.EASE_IN:
			points = PackedVector2Array([
				center + Vector2(-r, -r), center + Vector2(r, 0),
				center + Vector2(-r, r),
			])
		MotionKey.Interp.EASE_OUT:
			points = PackedVector2Array([
				center + Vector2(r, -r), center + Vector2(-r, 0),
				center + Vector2(r, r),
			])
		MotionKey.Interp.EASE_IN_OUT:
			points = PackedVector2Array([
				center + Vector2(0, -r), center + Vector2(r * 0.7, 0),
				center + Vector2(0, r), center + Vector2(-r * 0.7, 0),
			])
		_:
			points = PackedVector2Array([
				center + Vector2(0, -r), center + Vector2(r, 0),
				center + Vector2(0, r), center + Vector2(-r, 0),
			])
	canvas.draw_colored_polygon(points, accent)
	var outline := points.duplicate()
	outline.append(points[0])
	canvas.draw_polyline(outline, outline_col, 1.5)


static func _draw_gutter(canvas, font: Font, fsize: int, text_col: Color, gutter_bg: Color, line_col: Color) -> void:
	canvas.draw_rect(Rect2(0, 0, canvas.GUTTER_W, canvas.size.y), gutter_bg)
	canvas.draw_line(Vector2(canvas.GUTTER_W, 0), Vector2(canvas.GUTTER_W, canvas.size.y), line_col, 1.0)
	canvas.draw_string(font, Vector2(10, canvas.RULER_H - 8), "Tracks", HORIZONTAL_ALIGNMENT_LEFT, -1,
		fsize - 2, Color(text_col, 0.55))

	var track_rows: Array[MotionTrack] = canvas.rows()
	for i in range(track_rows.size()):
		var track: MotionTrack = track_rows[i]
		var y: float = canvas.row_y(i)
		if y + canvas.ROW_H < canvas.RULER_H or y > canvas.size.y:
			continue
		var accent := GodotionTheme.accent_for(track)
		var alpha := 1.0 if track.enabled else 0.4

		canvas.draw_rect(Rect2(0, y + 3, 3, canvas.ROW_H - 6), Color(accent, alpha))

		var cy: float = y + (canvas.ROW_H - 12) * 0.5
		# Enable (mute) toggle.
		var toggle := Rect2(canvas.TOGGLE_X.x, cy, 12, 12)
		canvas.draw_rect(toggle, Color(accent, 0.85 if track.enabled else 0.0))
		canvas.draw_rect(toggle, Color(accent, 0.85), false, 1.0)
		# Solo.
		var solo := Rect2(canvas.SOLO_X.x, cy, 12, 12)
		var solo_col := Color("f0c674")
		canvas.draw_rect(solo, Color(solo_col, 0.9 if track.solo else 0.0))
		canvas.draw_rect(solo, Color(solo_col, 0.7), false, 1.0)
		canvas.draw_string(font, Vector2(canvas.SOLO_X.x + 3, cy + 10), "S", HORIZONTAL_ALIGNMENT_LEFT, -1,
			fsize - 4, Color(0, 0, 0, 0.8) if track.solo else Color(solo_col, 0.7))
		# Lock.
		var lock := Rect2(canvas.LOCK_X.x, cy, 12, 12)
		var lock_col := Color("e06c75")
		canvas.draw_rect(lock, Color(lock_col, 0.9 if track.locked else 0.0))
		canvas.draw_rect(lock, Color(lock_col, 0.7), false, 1.0)
		canvas.draw_string(font, Vector2(canvas.LOCK_X.x + 3, cy + 10), "L", HORIZONTAL_ALIGNMENT_LEFT, -1,
			fsize - 4, Color(0, 0, 0, 0.8) if track.locked else Color(lock_col, 0.7))

		var node := _resolve_track_node(canvas, track)
		var icon := GodotionTheme.icon_for_node(node)
		if icon != null:
			canvas.draw_texture_rect(icon, Rect2(58, y + (canvas.ROW_H - canvas.ICON_SIZE) * 0.5, canvas.ICON_SIZE, canvas.ICON_SIZE),
				false, Color(1, 1, 1, alpha))

		canvas.draw_string(font, Vector2(80, y + canvas.ROW_H * 0.5 + 4), track.get_display_name(),
			HORIZONTAL_ALIGNMENT_LEFT, 76, fsize, Color(text_col, alpha))
		var prop := track.property
		if not is_zero_approx(track.time_offset):
			prop += "  %+.2fs" % track.time_offset
		canvas.draw_string(font, Vector2(160, y + canvas.ROW_H * 0.5 + 4), prop,
			HORIZONTAL_ALIGNMENT_LEFT, canvas.GUTTER_W - 166, fsize - 2, Color(accent, alpha))

		canvas.draw_line(Vector2(0, y + canvas.ROW_H), Vector2(canvas.GUTTER_W, y + canvas.ROW_H), line_col, 1.0)


static func _draw_box(canvas, accent: Color) -> void:
	if canvas._drag_mode != canvas.DragMode.BOX:
		return
	var rect: Rect2 = canvas._box_rect()
	canvas.draw_rect(rect, Color(accent, 0.12))
	canvas.draw_rect(rect, Color(accent, 0.7), false, 1.0)


static func _draw_playhead(canvas, font: Font, fsize: int, accent: Color) -> void:
	var x: float = canvas.time_to_x(canvas.view.playhead)
	if x < canvas.GUTTER_W or x > canvas.size.x:
		return
	canvas.draw_line(Vector2(x, 0), Vector2(x, canvas.size.y), accent, 1.0)
	var head := PackedVector2Array([
		Vector2(x - 6, 0), Vector2(x + 6, 0), Vector2(x + 6, 10), Vector2(x, 16), Vector2(x - 6, 10),
	])
	canvas.draw_colored_polygon(head, accent)


static func _resolve_track_node(canvas, track: MotionTrack) -> Node:
	if canvas.root_node == null:
		return null
	if track.node_path.is_empty():
		return canvas.root_node
	return canvas.root_node.get_node_or_null(track.node_path)

