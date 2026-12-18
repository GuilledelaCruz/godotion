@tool
extends RefCounted

## Builds and owns the panel's two toolbar rows.
##
## Wiring calls back into the host panel dynamically: `timeline_panel.gd`
## preloads this script, so typing the host as that script would be a cyclic
## preload. The panel copies the controls it drives into its own fields.

const GodotionTheme := preload("res://addons/godotion/editor/godotion_theme.gd")

## Preview speed multipliers, and the index of the 1x entry.
const PREVIEW_SPEEDS := [0.25, 0.5, 1.0, 2.0]
const PREVIEW_SPEED_NAMES := ["0.25x", "0.5x", "1x", "2x"]
const PREVIEW_SPEED_DEFAULT := 2

## Interpolation labels, indexed by [enum MotionKey.Interp]. The three eases are
## named for the curve they are — cubic — so they no longer read as synonyms of
## the CSS-named bezier presets, which are a different thing entirely.
const INTERP_NAMES := ["Constant", "Linear", "Cubic In", "Cubic Out", "Cubic In-Out", "Bezier"]

var play_button: Button
var stop_button: Button
var key_button: Button
var add_track_button: Button
var delete_button: Button
var snap_button: Button
var loop_button: Button
var region_button: Button
var frames_button: Button
var curve_button: Button
var normalize_button: Button
var save_button: Button
var interp_picker: OptionButton
var preset_picker: OptionButton
var speed_picker: OptionButton
var duration_spin: SpinBox
var fps_spin: SpinBox
var filter_edit: LineEdit
var time_label: Label
var key_label: Label
var title_label: Label
var status_label: Label

var _host


func build(host) -> void:
	_host = host

	# HFlowContainer, not HBoxContainer. An HBox reports the *sum* of its
	# children as its minimum width, and a bottom panel's minimum width
	# propagates up to the editor's dock splitter — so two full toolbars of
	# buttons made the whole editor wider than the screen and pushed the
	# right-hand docks off the edge. A flow container's minimum is its widest
	# single child, so the toolbar wraps onto a second line instead.
	var bar := HFlowContainer.new()
	bar.add_theme_constant_override("h_separation", 4)
	_host.add_child(bar)

	_make_button(bar, "|<", &"", "Go to start.").pressed.connect(_call("_on_go_start"))
	_make_button(bar, "", &"ArrowLeft", "Step back one frame.").pressed.connect(_call("_step_frame").bind(-1))
	play_button = _make_button(bar, "Play", &"Play", "Preview the timeline in the editor viewport.")
	play_button.pressed.connect(_call("_on_play_pressed"))
	_make_button(bar, "", &"ArrowRight", "Step forward one frame.").pressed.connect(_call("_step_frame").bind(1))
	_make_button(bar, ">|", &"", "Go to end.").pressed.connect(_call("_on_go_end"))
	stop_button = _make_button(bar, "Stop", &"Stop", "Stop preview and rewind to 0.")
	stop_button.pressed.connect(_call("_on_stop_pressed"))

	loop_button = _make_button(bar, "", &"Loop", "Loop the editor preview.")
	loop_button.toggle_mode = true

	speed_picker = OptionButton.new()
	speed_picker.tooltip_text = "Preview playback speed. Does not change the MotionPlayer's own speed_scale."
	speed_picker.custom_minimum_size.x = 72
	for label in PREVIEW_SPEED_NAMES:
		speed_picker.add_item(label)
	speed_picker.select(PREVIEW_SPEED_DEFAULT)
	bar.add_child(speed_picker)

	bar.add_child(VSeparator.new())

	key_button = _make_button(bar, "Key", &"Key",
		"Key the playhead from each track's current scene value. Press again on an existing key to re-record it.")
	key_button.pressed.connect(_call("_on_key_pressed"))
	add_track_button = _make_button(bar, "Add Track", &"Add", "Add a track for a scene node.")
	add_track_button.pressed.connect(_call("_on_add_track_pressed"))
	delete_button = _make_button(bar, "", &"Remove", "Delete the selected keys.")
	delete_button.pressed.connect(_call("_on_delete_pressed"))

	bar.add_child(VSeparator.new())

	interp_picker = OptionButton.new()
	interp_picker.tooltip_text = "Interpolation of the selected keys."
	interp_picker.custom_minimum_size.x = 116
	# Named for the curve they actually are. They used to be "Ease In/Out",
	# which collided word-for-word with the CSS presets one dropdown along —
	# same words, different curves, no way to tell which you were getting.
	for name in INTERP_NAMES:
		interp_picker.add_item(name)
	interp_picker.item_selected.connect(_call("_on_interp_selected"))
	bar.add_child(interp_picker)

	preset_picker = OptionButton.new()
	preset_picker.tooltip_text = "Apply an easing preset to the selected keys."
	preset_picker.custom_minimum_size.x = 116
	preset_picker.add_item("Preset…")
	for name in MotionEasing.preset_names():
		preset_picker.add_item(name)
	preset_picker.item_selected.connect(_call("_on_preset_selected"))
	bar.add_child(preset_picker)

	bar.add_child(VSeparator.new())

	snap_button = _make_button(bar, "Snap", &"SnapGrid", "Snap keys and the playhead to frames. Hold Ctrl to bypass.")
	snap_button.toggle_mode = true
	snap_button.button_pressed = true
	snap_button.toggled.connect(func(on: bool) -> void: _host._view.snap_enabled = on)

	_make_button(bar, "Fit", &"Zoom", "Zoom so the whole duration is visible.") \
		.pressed.connect(func() -> void: _host._canvas.zoom_to_fit())
	_make_button(bar, "", &"ZoomMore", "Zoom to the selected keys.") \
		.pressed.connect(func() -> void: _host._canvas.zoom_to_selection())

	curve_button = _make_button(bar, "Curves", &"EditBezier", "Switch between the dope sheet and the value graph.")
	curve_button.toggle_mode = true
	curve_button.toggled.connect(_call("_on_curve_toggled"))

	normalize_button = _make_button(bar, "Norm", &"",
		"Scale each curve to its own value range, so a 0..1 track is readable next to a 0..600 one.")
	normalize_button.toggle_mode = true
	normalize_button.toggled.connect(func(on: bool) -> void: _host._curve.normalize = on)

	bar.add_child(VSeparator.new())

	_make_button(bar, "", &"Marker", "Add a marker at the playhead.").pressed.connect(_call("_on_add_marker"))
	region_button = _make_button(bar, "Region", &"Loop", "Restrict playback to a loop region.")
	region_button.toggle_mode = true
	region_button.toggled.connect(_call("_on_region_toggled"))

	var bar2 := HFlowContainer.new()
	bar2.add_theme_constant_override("h_separation", 4)
	_host.add_child(bar2)

	bar2.add_child(_make_label("Duration"))
	duration_spin = SpinBox.new()
	duration_spin.min_value = 0.1
	duration_spin.max_value = 3600.0
	duration_spin.step = 0.1
	duration_spin.suffix = "s"
	duration_spin.custom_minimum_size.x = 88
	duration_spin.value_changed.connect(_call("_on_duration_changed"))
	bar2.add_child(duration_spin)

	bar2.add_child(_make_label("FPS"))
	fps_spin = SpinBox.new()
	fps_spin.min_value = 1
	fps_spin.max_value = 240
	fps_spin.step = 1
	fps_spin.custom_minimum_size.x = 64
	fps_spin.value_changed.connect(_call("_on_fps_changed"))
	bar2.add_child(fps_spin)

	frames_button = _make_button(bar2, "Frames", &"Time", "Show the ruler in frames instead of seconds.")
	frames_button.toggle_mode = true
	frames_button.toggled.connect(func(on: bool) -> void: _host._canvas.show_frames = on)

	bar2.add_child(VSeparator.new())
	bar2.add_child(_make_label("Filter"))
	filter_edit = LineEdit.new()
	filter_edit.placeholder_text = "Track or property…"
	filter_edit.custom_minimum_size.x = 160
	# Both views filter, or switching views silently changes what you are
	# looking at while the filter box still claims otherwise.
	filter_edit.text_changed.connect(func(t: String) -> void:
		_host._canvas.filter_text = t
		_host._curve.filter_text = t)
	bar2.add_child(filter_edit)

	time_label = _make_readout(bar2, 108)

	bar2.add_child(VSeparator.new())
	key_label = _make_readout(bar2, 300)
	key_label.add_theme_color_override("font_color", Color("ffd166"))
	key_label.tooltip_text = "The selected key: property, value, time and interpolation. '● REC' means it sits at the playhead and will absorb viewport moves."

	bar2.add_child(VSeparator.new())
	status_label = _make_readout(bar2, 0)
	status_label.add_theme_color_override("font_color", Color("8fd694"))

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar2.add_child(spacer)

	title_label = _make_readout(bar2, 0)
	title_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.6))

	save_button = _make_button(bar2, "Save", &"Save", "Write the timeline resource to disk.")
	save_button.pressed.connect(_call("_on_save_pressed"))


func _call(method: StringName) -> Callable:
	return Callable(_host, method)


func _make_button(parent: Node, text: String, icon_name: StringName, tooltip: String) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	button.focus_mode = Control.FOCUS_NONE
	var icon := GodotionTheme.icon(icon_name) if icon_name != &"" else null
	if icon != null:
		button.icon = icon
	elif button.text.is_empty():
		# Never leave a button with neither text nor icon — it would be invisible.
		button.text = tooltip.get_slice(" ", 0)
	parent.add_child(button)
	return button


func _make_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", Color(1, 1, 1, 0.6))
	return label


## A toolbar readout whose text length cannot widen the panel.
##
## A plain [Label] reports its full untruncated text as its minimum width, an
## [HBoxContainer] sums its children's minimums, and a bottom panel's minimum
## width propagates all the way up to the editor's dock splitter. So a timeline
## with a long name and a long resource path — [code]_title_label[/code] shows
## both — silently forced the whole editor wider than the screen and pushed the
## right-hand docks off the edge. Trimming with an ellipsis drops the minimum to
## whatever is asked for here instead.
func _make_readout(parent: Control, min_width: int) -> Label:
	var label := Label.new()
	label.custom_minimum_size.x = min_width
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	parent.add_child(label)
	return label
