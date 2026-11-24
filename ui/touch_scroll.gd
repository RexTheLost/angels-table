class_name TouchScroll
extends Node
## Phone-style drag scrolling for every ScrollContainer, ItemList and Tree in the app: put a finger
## anywhere on a menu (buttons and sliders included) and drag up/down. A press on a scrollable is held
## back until it is clear what it is: a vertical move past START scrolls (the press is never
## delivered, so nothing under the finger fires or changes); a sideways move or a short tap replays
## the press, so sliders, the timeline and buttons work as before. Letting go of a scroll flings it.
## Works on mouse events, which Android makes from touches.

const START := 14.0          # px of vertical movement before a drag becomes a scroll
const FRICTION := 5.0        # fling slows by this factor per second

var _target: Control = null  # the scrollable under the press
var _start := Vector2.ZERO
var _active: bool = false
var _passed: bool = false    # moved sideways first: not ours
var _vel: float = 0.0        # px/s, for the fling
var _fling: Control = null
var _faking: bool = false
var _last_t: int = 0


static func _bar(c: Control) -> ScrollBar:
	if c is ScrollContainer:
		return (c as ScrollContainer).get_v_scroll_bar()
	if c is ItemList:
		return (c as ItemList).get_v_scroll_bar()
	for ch in c.get_children(true):        # Tree keeps its bars as internal children
		if ch is VScrollBar:
			return ch
	return null


static func _scrollable(c: Control) -> bool:
	var b := _bar(c)
	return b != null and b.max_value - b.page > 0.5


## The innermost visible scrollable under p (canvas coordinates).
func _find(p: Vector2) -> Control:
	var best: Control = null
	var stack: Array = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for ch in n.get_children():
			if ch is CanvasItem and not (ch as CanvasItem).visible:
				continue
			if ch is Control and (ch is ScrollContainer or ch is ItemList or ch is Tree):
				var c: Control = ch
				if c.get_global_rect().has_point(p) and _scrollable(c):
					best = c               # deeper ones are found later and win
			stack.push_back(ch)
	return best


var _held: Array = []        # held-back press events (touch + the mouse press Android makes from it)
var _down: bool = false


func _is_press(ev: InputEvent) -> bool:
	return (ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT) 		or (ev is InputEventScreenTouch and (ev as InputEventScreenTouch).index == 0)


func _input(ev: InputEvent) -> void:
	if _faking:
		return
	if _is_press(ev):
		var pos: Vector2 = ev.position
		if ev.is_pressed():
			if not _down:                          # first event of a new gesture
				_down = true
				_fling = null
				_held = []
				_active = false
				_passed = false
				_vel = 0.0
				_target = _find(pos)
				_start = pos
				_last_t = Time.get_ticks_msec()
			if _target != null and not _passed:
				_held.append(ev.duplicate())
				get_viewport().set_input_as_handled()
		else:
			if _active:
				get_viewport().set_input_as_handled()
				if ev is InputEventMouseButton and absf(_vel) > 120.0:
					_fling = _target
			elif not _held.is_empty():
				_held.append(ev.duplicate())       # a tap: deliver the press, then this release
				_replay()
				get_viewport().set_input_as_handled()   # (a nested push marks this one handled anyway)
			if ev is InputEventMouseButton or not _active:
				_down = false
				_target = null
				_active = false
				_held = []
	elif ev is InputEventScreenDrag and (ev as InputEventScreenDrag).index == 0:
		if _target != null and not _passed:
			get_viewport().set_input_as_handled()  # the mouse motion made from it does the work
	elif ev is InputEventMouseMotion and _target != null and not _passed:
		var mm := ev as InputEventMouseMotion
		var d: Vector2 = mm.position - _start
		if not _active:
			if absf(d.x) > START and absf(d.x) > absf(d.y):
				_passed = true                     # sideways: a slider or the timeline
				_held.append(ev.duplicate())
				_replay()
				get_viewport().set_input_as_handled()
				return
			if absf(d.y) < START or not is_instance_valid(_target):
				get_viewport().set_input_as_handled()
				return
			_active = true
			_held = []
		var now := Time.get_ticks_msec()
		var dt: float = maxf((now - _last_t) / 1000.0, 0.001)
		_last_t = now
		_vel = lerpf(_vel, -mm.relative.y / dt, 0.5)
		_scroll_by(_target, -mm.relative.y)
		get_viewport().set_input_as_handled()


func _replay() -> void:
	var evs := _held
	_held = []
	_faking = true
	for e in evs:
		get_viewport().push_input(e, true)
	_faking = false


func _scroll_by(c: Control, dy: float) -> void:
	if not is_instance_valid(c):
		return
	var b := _bar(c)
	if b == null:
		return
	b.value = clampf(b.value + dy, b.min_value, b.max_value - b.page)
	if c is ScrollContainer:
		(c as ScrollContainer).scroll_vertical = int(b.value)


func _process(dt: float) -> void:
	if _fling == null:
		return
	if not is_instance_valid(_fling) or not _fling.is_visible_in_tree():
		_fling = null
		return
	_scroll_by(_fling, _vel * dt)
	_vel *= maxf(0.0, 1.0 - FRICTION * dt)
	if absf(_vel) < 30.0:
		_fling = null


## Wider scroll bars, easy to grab with a thumb.
static func style(t: Theme) -> void:
	var tr := StyleBoxFlat.new()
	tr.bg_color = Color(1, 1, 1, 0.06)
	tr.set_corner_radius_all(9)
	tr.content_margin_left = 9
	tr.content_margin_right = 9
	var gb := StyleBoxFlat.new()
	gb.bg_color = Color(0.85, 0.5, 0.18, 0.75)
	gb.set_corner_radius_all(9)
	gb.content_margin_left = 9
	gb.content_margin_right = 9
	gb.content_margin_top = 18
	gb.content_margin_bottom = 18
	var gh := gb.duplicate() as StyleBoxFlat
	gh.bg_color = Color(1.0, 0.65, 0.3, 0.95)
	t.set_stylebox("scroll", "VScrollBar", tr)
	t.set_stylebox("scroll_focus", "VScrollBar", tr)
	t.set_stylebox("grabber", "VScrollBar", gb)
	t.set_stylebox("grabber_highlight", "VScrollBar", gh)
	t.set_stylebox("grabber_pressed", "VScrollBar", gh)
