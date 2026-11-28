extends Control
## The floor-clear screen: each category counts up in turn, the total rolls up, then the grade
## lands. Teaches what could be done better (see gameplay-craft, scoring). R plays the floor again.

const LINE_TIME := 0.45 # seconds per category to count up
const INK := Color("1c1218")
const PAPER := Color("f6ede4")
const MAG := Color("ff2e88")
const YEL := Color("ffc93c")

var result: Dictionary
var t := 0.0
var _font: Font


func show_result(p_result: Dictionary) -> void:
	result = p_result
	t = 0.0
	visible = true
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font


func done() -> bool:
	return t >= LINE_TIME * (result.lines.size() + 2)


func _process(delta: float) -> void:
	if visible:
		t += delta
		queue_redraw()


func _draw() -> void:
	if result.is_empty():
		return
	var sz := get_viewport_rect().size
	var u := minf(sz.x, sz.y) / 360.0
	draw_rect(Rect2(Vector2.ZERO, sz), Color(0.05, 0.03, 0.04, 0.78))
	var x := sz.x * 0.5 - 150.0 * u
	var y := sz.y * 0.5 - 110.0 * u
	_text(Vector2(x, y), "FLOOR CLEAR", 26 * u, MAG)
	y += 34.0 * u
	var shown_total := 0
	for i in result.lines.size():
		var k := clampf((t - i * LINE_TIME) / LINE_TIME, 0.0, 1.0)
		if k <= 0.0:
			break
		var pts := int(int(result.lines[i][1]) * k)
		shown_total += pts
		_text(Vector2(x, y), result.lines[i][0], 14 * u, PAPER)
		_text(Vector2(x + 220.0 * u, y), str(pts), 14 * u, PAPER, true)
		y += 22.0 * u
	y += 8.0 * u
	_text(Vector2(x, y), "TOTAL", 16 * u, YEL)
	_text(Vector2(x + 220.0 * u, y), str(shown_total), 16 * u, YEL, true)
	if t >= LINE_TIME * (result.lines.size() + 1):
		_text(Vector2(x + 260.0 * u, sz.y * 0.5 - 70.0 * u), result.grade, 72 * u, MAG)
		_text(Vector2(x, y + 30.0 * u), "R  play the floor again", 11 * u, PAPER)


func _text(at: Vector2, s: String, size: float, col: Color, right := false) -> void:
	var w := 80.0 * size / 14.0
	var align := HORIZONTAL_ALIGNMENT_RIGHT if right else HORIZONTAL_ALIGNMENT_LEFT
	var pos := at - (Vector2(w, 0) if right else Vector2.ZERO)
	draw_string(_font, pos + Vector2(2, 2), s, align, w if right else -1, int(size), INK)
	draw_string(_font, pos, s, align, w if right else -1, int(size), col)
