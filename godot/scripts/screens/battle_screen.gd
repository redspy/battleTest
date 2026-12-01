class_name BattleScreen
extends Control
## 대회 팀 1:1 대전 화면. 위 = 상대, 아래 = 나. 상태는 Net.view["battle"], 연출은 Net.view["events"] 를 순서대로 재생한다.

var _set_id: String
const STAT_KO := {
	"atk": "공격", "def": "방어", "spa": "특수공격", "spd": "특수방어", "spe": "스피드",
	"accuracy": "명중률", "evasion": "회피율",
}
const FieldBackdrop := preload("res://scripts/widgets/field_backdrop.gd")
const SubstituteEffect := preload("res://scripts/widgets/substitute_effect.gd")
const FIELD_CASTS := {
	"Stealth Rock": ["stones", Color("#a8805b")], "Spikes": ["stones", Color("#bd885e")],
	"Toxic Spikes": ["stones", Color("#bd76c4")], "Sticky Web": ["net", Color("#a6ad56")],
	"Rapid Spin": ["wind", Color("#88a0b1")], "Defog": ["wind", Color("#a5bcce")],
	"Reflect": ["prism", Color("#f6aa72")], "Light Screen": ["prism", Color("#7caaff")],
	"Aurora Veil": ["prism", Color("#b287e6")], "Misty Terrain": ["pulse", Color("#df9fc8")],
}
const RankEffect := preload("res://scripts/widgets/rank_effect.gd")
const RANK_STYLES := {
	"Parting Shot": "voice", "Snarl": "voice", "Icy Wind": "wind", "Lumina Crash": "prism",
	"Chilling Water": "water", "Liquidation": "water", "Rock Tomb": "stones",
	"Earth Power": "stones", "Electroweb": "net", "Mystical Fire": "flame",
}
const SELF_RANK_STYLES := {
	"Nasty Plot": ["self_ideas", Color("#c18cff")],
	"Calm Mind": ["self_ripple", Color("#7ce9f7")],
	"Swords Dance": ["self_swords", Color("#d9f2ff")],
	"Dragon Dance": ["self_spiral", Color("#6ca6ff")],
	"Quiver Dance": ["self_wings", Color("#f7a5d7")],
	"Shell Smash": ["self_shell", Color("#ffbe7c")],
	"Iron Defense": ["self_plates", Color("#a6c5eb")],
	"Bulk Up": ["self_power", Color("#ff906c")],
	"Acid Armor": ["self_acid", Color("#a2e9b3")],
	"Clangorous Soul": ["self_beat", Color("#d8acff")],
}
const ANIMATION_PACE := 1.65
const ATTACK_STYLES := {
	"물": "water", "불꽃": "flame", "비행": "wind", "바위": "stones",
	"땅": "stones", "얼음": "prism", "페어리": "prism", "전기": "bolt",
	"에스퍼": "prism", "고스트": "prism",
}
const PLAYBACK_RATES := [1.0, 1.5, 2.0]
const FIELD_EFFECTS := {
	"쾌청": "불꽃 기술이 강해지고 물 기술이 약해집니다.",
	"비": "물 기술이 강해지고 불꽃 기술이 약해집니다.",
	"모래바람": "일부 포켓몬이 턴 끝에 피해를 받고 바위 타입의 특수방어가 오릅니다.",
	"눈": "얼음 타입의 방어가 오릅니다.",
	"그래스필드": "지면에 있는 포켓몬의 풀 기술이 강해지고 턴 끝에 HP가 회복됩니다.",
	"일렉트릭필드": "지면에 있는 포켓몬의 전기 기술이 강해지고 잠들지 않습니다.",
	"미스트필드": "지면에 있는 포켓몬이 상태이상과 혼란에 걸리지 않고 드래곤 기술 피해를 절반만 받습니다.",
	"사이코필드": "지면에 있는 포켓몬의 에스퍼 기술이 강해지고 상대의 선공기를 막습니다.",
	"트릭룸": "같은 우선도에서는 스피드가 느린 포켓몬부터 행동합니다.",
}

var _b := {}                  # 지금 화면에 보이는 상태 (사건을 재생하며 따라간다)
var _me := 0
var _gimmick := ""
var _playing := false
var _playback_index := 0
var _pending := []            # 재생을 기다리는 보기
var _leave_armed := 0.0

var _turn: Label
var _conditions: HFlowContainer
var _backdrop: Control
var _arena_effects: Node2D
var _log: Label
var _history: Array[Dictionary] = []
var _history_cursor := 0
var _history_group: VBoxContainer
var _decoys: Array[Control] = [null, null]
var _hp_bars: Array[ProgressBar] = [null, null]
var _hp_tweens: Array[Tween] = [null, null]
var _hp_occupants := ["", ""]
var _hp_targets := [-1.0, -1.0]
var _info := [null, null]     # 자리별 정보 칸 (VBoxContainer)
var _spr := [null, null]      # 자리별 그림
var _actions: VBoxContainer
var _bench: VBoxContainer
var _status_layer: Control
var _status_content: VBoxContainer
var _sheet_mode: StringName

func _ready() -> void:
	_set_id = str(Net.view["set"])
	var bg := ColorRect.new()
	bg.color = UI.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 10)
	add_child(root)
	var m := UI.margin(20)
	m.add_theme_constant_override("margin_top", int(UI.safe_top(self)) + 16)
	m.add_theme_constant_override("margin_bottom", int(UI.safe_bottom(self)) + 16)
	m.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(m)
	var fit_columns := func():
		var side_margin := maxi(20, int((root.size.x - 1024.0) * 0.5))
		m.add_theme_constant_override("margin_left", side_margin)
		m.add_theme_constant_override("margin_right", side_margin)
	root.resized.connect(fit_columns)
	fit_columns.call()
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	m.add_child(col)

	var head := HBoxContainer.new()
	_turn = UI.label("턴 1", 30, UI.ACCENT)
	_turn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_turn)
	var speed := UI.button("속도 1×", 22)
	var speed_label: Label = speed.get_meta("label")
	speed.tapped.connect(func():
		_playback_index = (_playback_index + 1) % PLAYBACK_RATES.size()
		speed_label.text = "속도 " + str(PLAYBACK_RATES[_playback_index]).trim_suffix(".0") + "×")
	head.add_child(speed)
	var details := UI.button("상태 보기", 22)
	details.tapped.connect(_show_status)
	head.add_child(details)
	var matchup := UI.button("상성", 22)
	matchup.tapped.connect(_show_matchups)
	head.add_child(matchup)
	var roster := UI.button("팀 현황", 22)
	roster.tapped.connect(_show_roster)
	head.add_child(roster)
	var quit := UI.button("나가기", 22)
	quit.tapped.connect(_ask_leave)
	head.add_child(quit)
	col.add_child(head)
	_conditions = HFlowContainer.new()
	_conditions.add_theme_constant_override("h_separation", 8)
	_conditions.add_theme_constant_override("v_separation", 4)
	col.add_child(_conditions)

	var arena := PanelContainer.new()
	arena.add_theme_stylebox_override("panel", UI.box(Color("#e0eee7"), 26))
	arena.clip_contents = true
	arena.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(arena)
	_backdrop = FieldBackdrop.new()
	arena.add_child(_backdrop)
	_arena_effects = Node2D.new()
	arena.add_child(_arena_effects)
	var positions := VBoxContainer.new()
	positions.add_theme_constant_override("separation", 10)
	arena.add_child(positions)

	# 위: 상대 (정보 왼쪽, 그림 오른쪽) / 아래: 나 (그림 왼쪽, 정보 오른쪽)
	for who in ["foe", "me"]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var card := Lay.card(UI.PANEL, 14)
		(card[0] as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		(card[0] as Control).size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var spr := SpriteAnim.new()
		spr.custom_minimum_size = Vector2(252, 188)
		spr.bottom = true
		spr.size_flags_vertical = Control.SIZE_SHRINK_END
		var i := 0 if who == "foe" else 1
		_info[i] = card[1]
		_spr[i] = spr
		var decoy := SubstituteEffect.new()
		decoy.mouse_filter = Control.MOUSE_FILTER_IGNORE
		decoy.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		spr.add_child(decoy)
		_decoys[i] = decoy
		if who == "foe":
			row.add_child(card[0])
			row.add_child(spr)
		else:
			row.add_child(spr)
			row.add_child(card[0])
		positions.add_child(row)

	var log_card := Lay.tap_card(UI.BG_DEEP, 12)
	var log_button: TapArea = log_card[0]
	log_button.tapped.connect(_show_history)
	var log_row := HBoxContainer.new()
	log_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_log = Lay.wrap("", 24, UI.TEXT)
	_log.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_log.custom_minimum_size = Vector2(0, 48)
	_log.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	log_row.add_child(_log)
	log_row.add_child(UI.label("기록 ›", 21, UI.ACCENT))
	(log_card[1] as VBoxContainer).add_child(log_row)
	col.add_child(log_button)

	var action_scroll := ScrollContainer.new()
	action_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	action_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	action_scroll.scroll_deadzone = 10
	action_scroll.custom_minimum_size.y = 510
	col.add_child(action_scroll)
	_actions = VBoxContainer.new()
	_actions.add_theme_constant_override("separation", 8)
	_actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	action_scroll.add_child(_actions)
	_bench = VBoxContainer.new()
	_bench.add_theme_constant_override("separation", 4)
	col.add_child(_bench)

	Net.changed.connect(_on_changed)
	_me = int(Net.view.get("seat", 0))
	_b = Net.view.get("battle", {})
	_log.text = "대전 시작! 기술이나 교체를 고르세요."
	_draw_all()

func _process(delta: float) -> void:
	_leave_armed = maxf(0.0, _leave_armed - delta)

func on_back() -> bool:
	if is_instance_valid(_status_layer):
		_status_layer.hide()
		_status_layer.queue_free()
		_status_layer = null
		_status_content = null
		return true
	_ask_leave()
	return true

func _ask_leave() -> void:
	if _leave_armed > 0.0 or _b.get("over", false):
		Net.leave()
		Nav.pop_to_root()
	else:
		_leave_armed = 2.5
		_log.text = "한 번 더 누르면 대전에서 나갑니다."

func _on_changed() -> void:
	var v: Dictionary = Net.view
	if str(v.get("phase", "")) != "battle":
		if Nav.current() == self:
			Nav.pop()
		return
	_pending.append(v)
	if not _playing:
		_drain()

func _drain() -> void:
	_playing = true
	while not _pending.is_empty():
		var v: Dictionary = _pending.pop_front()
		var events: Array = v.get("events", [])
		if not events.is_empty():
			_actions_message("…")
			for e in _group_stage_events(events):
				if not is_inside_tree():
					return
				await _play(e, v["battle"])
		_b = v["battle"]
		if is_inside_tree():
			_draw_all()
	_playing = false

func _group_stage_events(events: Array) -> Array:
	var grouped := []
	for event: Dictionary in events:
		if event["e"] != "stage":
			grouped.append(event)
			continue
		var previous: Dictionary = grouped.back() if not grouped.is_empty() else {}
		if previous.get("e") == "stage" and previous["seat"] == event["seat"] and previous.get("source", "") == event.get("source", "") and signi(previous["delta"]) == signi(event["delta"]):
			previous["changes"].append(event)
		else:
			var entry := event.duplicate()
			entry["changes"] = [event]
			grouped.append(entry)
	return grouped

# ───────────── 그리기 ─────────────

## 자리(0/1) → 화면 칸(0 위 = 상대, 1 아래 = 나)
func _slot(seat: int) -> int:
	return 1 if seat == _me else 0

func _active(seat: int) -> Dictionary:
	var side: Dictionary = _b["sides"][seat]
	return side["mons"][int(side["active"])]

func _name(seat: int) -> String:
	var mon := _active(seat)
	return Data.display_name(_set_id, mon["id"], mon["form"])

func _draw_all() -> void:
	if _b.is_empty():
		return
	_turn.text = "턴 %d" % int(_b["turn"])
	_draw_conditions()
	for seat in 2:
		_draw_side(seat)
	_draw_actions()
	if is_instance_valid(_status_content):
		_draw_status()

func _draw_conditions() -> void:
	var weather := str(_b.get("weather", ""))
	var terrain := str(_b.get("terrain", ""))
	var room := int(_b.get("trickRoom", 0))
	_backdrop.show_field(weather, terrain, room > 0, _animation_time(0.38))
	for child in _conditions.get_children():
		_conditions.remove_child(child)
		child.queue_free()
	if weather != "":
		_condition_button(weather, int(_b.get("weatherTurns", 0)))
	if terrain != "":
		_condition_button(terrain, int(_b.get("terrainTurns", 0)))
	if room > 0:
		_condition_button("트릭룸", room)
	_conditions.visible = _conditions.get_child_count() > 0

func _condition_button(name: String, turns: int) -> void:
	var badge := UI.button("%s · %d턴" % [name, turns], 22)
	var label: Label = badge.get_meta("label")
	var tint: Color = FieldBackdrop.TINTS.get(name, UI.TEXT)
	label.add_theme_color_override("font_color", tint.lerp(UI.TEXT, 0.74))
	badge.tapped.connect(_show_status)
	_conditions.add_child(badge)

func _show_status() -> void:
	_open_status_sheet(&"status", "상태 보기")

func _show_roster() -> void:
	_open_status_sheet(&"roster", "팀 현황")

func _show_matchups() -> void:
	_open_status_sheet(&"matchups", "상성")

func _show_history() -> void:
	_open_status_sheet(&"history", "전투 기록")

func _open_status_sheet(mode: StringName, title: String) -> void:
	if _b.is_empty() or is_instance_valid(_status_layer):
		return
	_leave_armed = 0.0
	_status_layer = Control.new()
	_status_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_status_layer)
	var veil := ColorRect.new()
	veil.color = Color("#182b3b66")
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	_status_layer.add_child(veil)
	var sheet := Control.new()
	_status_layer.add_child(sheet)
	sheet.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sheet.anchor_top = 0.16
	_sheet_mode = mode
	_history_cursor = 0
	_history_group = null
	_status_content = Lay.page(sheet, title)
	_draw_status()

func _draw_status() -> void:
	if _sheet_mode == &"history":
		_draw_history()
		return
	for child in _status_content.get_children():
		_status_content.remove_child(child)
		child.queue_free()
	if _sheet_mode == &"roster":
		_draw_roster()
		return
	if _sheet_mode == &"matchups":
		_draw_matchups()
		return
	var field := _status_card("필드 · 턴 %d" % int(_b["turn"]))
	var field_sources: Dictionary = _b.get("effectSources", {})
	for entry in [["날씨", "weather"], ["필드 효과", "terrain"]]:
		var key: String = entry[1]
		var name := str(_b.get(key, ""))
		_show_effect(field, str(entry[0]) + "  " + _timed_effect(name, int(_b.get(key + "Turns", 0))), field_sources.get(key, "") if name != "" else "", FIELD_EFFECTS.get(name, ""))
	var room := int(_b.get("trickRoom", 0))
	_show_effect(field, "트릭룸  " + _timed_effect("적용 중" if room > 0 else "", room), field_sources.get("trickRoom", "") if room > 0 else "", FIELD_EFFECTS["트릭룸"] if room > 0 else "")
	for seat in [_me, 1 - _me]:
		var side: Dictionary = _b["sides"][seat]
		var roster := _status_card("내 포켓몬" if seat == _me else "상대 포켓몬")
		var side_sources: Dictionary = side.get("effectSources", {})
		if side.get("stealthRock", false):
			_show_effect(roster, "스텔스록", side_sources.get("stealthRock", ""), "교체로 나온 포켓몬이 바위 타입 상성에 따라 피해를 받습니다.")
		if int(side.get("toxicSpikes", 0)) > 0:
			_show_effect(roster, "독압정 · %d겹" % int(side["toxicSpikes"]), side_sources.get("toxicSpikes", ""), "지면에 있는 포켓몬이 교체로 등장할 때 독에 걸릴 수 있습니다.")
		for key in ["spikes", "stickyWeb"]:
			var count := int(side.get(key, 0))
			if count > 0:
				var name: String = BEngine.HAZARDS[key]
				_show_effect(roster, "%s · %d겹" % [name, count] if key == "spikes" else name, side_sources.get(key, ""), "교체로 나온 지상 포켓몬에게 영향을 줍니다.")
		for key in BEngine.SCREENS:
			if int(side.get(key, 0)) > 0:
				_show_effect(roster, _timed_effect(BEngine.SCREENS[key], int(side[key])), side_sources.get(key, ""), "해당 기술로 받는 피해가 줄어듭니다.")
		var tailwind := int(side.get("tailwind", 0))
		if tailwind > 0:
			_show_effect(roster, _timed_effect("순풍", tailwind), side_sources.get("tailwind", ""), "이 진영 포켓몬의 스피드가 두 배가 됩니다.")
		var residual_turns := int(side.get("gmaxResidualTurns", 0))
		if residual_turns > 0:
			_show_effect(roster, _timed_effect(str(side["gmaxResidual"]) + " 지속 피해", residual_turns), side_sources.get("gmaxResidual", ""), "해당 타입이 아닌 포켓몬이 턴 끝에 피해를 받습니다.")
		for index in side["mons"].size():
			var mon: Dictionary = side["mons"][index]
			if mon.get("hidden", false):
				roster.add_child(Lay.wrap("아직 등장하지 않은 포켓몬", 22, UI.TEXT_DIM))
				continue
			var deployed: bool = int(side["active"]) == index and int(mon["hp"]) > 0
			var name := Data.display_name(_set_id, str(mon["id"]), str(mon["form"]))
			roster.add_child(Lay.wrap(name + (" · 출전 중" if deployed else ""), 25, UI.ACCENT if deployed else UI.TEXT))
			var hp := "%d/%d" % [int(mon["hp"]), int(mon["max"])] if seat == _me else "%d%%" % ceili(100.0 * float(mon["hp"]) / float(mon["max"]))
			roster.add_child(Lay.wrap("HP %s  ·  %s" % [hp, _pokemon_status(mon)], 22, UI.TEXT_DIM))
			if deployed:
				var stages := PackedStringArray()
				for key in Data.BATTLE_RANKS:
					if int(mon.get(key, 0)) != 0:
						stages.append("%s %+d" % [STAT_KO[key], int(mon[key])])
				roster.add_child(Lay.wrap("능력 변화  " + ("없음" if stages.is_empty() else " · ".join(stages)), 22, UI.TEXT_DIM))
				_show_stage_history(roster, mon.get("stageHistory", []))

func _draw_roster() -> void:
	var teams := HBoxContainer.new()
	teams.add_theme_constant_override("separation", 12)
	_status_content.add_child(teams)
	for seat in [_me, 1 - _me]:
		var side: Dictionary = _b["sides"][seat]
		var team := VBoxContainer.new()
		team.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		team.add_theme_constant_override("separation", 10)
		teams.add_child(team)
		team.add_child(UI.label("내 팀" if seat == _me else "상대 팀", 27, UI.ACCENT))
		for index in side["mons"].size():
			var mon: Dictionary = side["mons"][index]
			var active: bool = index == int(side["active"])
			var card := Lay.card(UI.PANEL_HI if active else UI.PANEL, 14)
			team.add_child(card[0])
			var body: VBoxContainer = card[1]
			if mon.get("hidden", false):
				body.add_child(Lay.wrap("미공개", 23, UI.TEXT_DIM))
				continue
			var name := Data.display_name(_set_id, str(mon["id"]), str(mon["form"]))
			body.add_child(Lay.wrap(name, 25, UI.TEXT))
			var sprite := SpriteAnim.new(_set_id, str(Data.form(_set_id, mon["id"], mon["form"]).get("file", "")), true)
			sprite.custom_minimum_size.y = 84
			sprite.playing = false
			body.add_child(sprite)
			var hp := int(mon["hp"])
			var max_hp := maxi(1, int(mon["max"]))
			var health := "%d / %d" % [hp, max_hp] if seat == _me else "%d%%" % ceili(100.0 * hp / max_hp)
			body.add_child(Lay.wrap("HP " + health, 22))
			var position_label := "출전 중" if active else "대기 중"
			var condition := _pokemon_status(mon)
			body.add_child(Lay.wrap(condition if hp <= 0 else position_label + " · " + condition, 21, UI.TEXT_DIM))

	_draw_public_rosters()

func _draw_matchups() -> void:
	var foe := _active(1 - _me)
	if foe.get("hidden", false) or int(foe.get("hp", 0)) <= 0:
		_status_content.add_child(Lay.wrap("상대가 새 포켓몬을 내보내면 상성을 표시합니다.", 24, UI.TEXT_DIM))
		return
	var opponent := _status_card("현재 상대 · " + _name(1 - _me), null, _matchup_portrait(foe))
	opponent.add_child(Lay.type_chips(foe["types"]))
	opponent.add_child(Lay.wrap("타입 상성만 비교합니다.", 20, UI.TEXT_DIM))
	var side: Dictionary = _b["sides"][_me]
	for index in side["mons"].size():
		var mon: Dictionary = side["mons"][index]
		var name := Data.display_name(_set_id, mon["id"], mon["form"])
		var position := "출전 중" if index == int(side["active"]) else "대기 중"
		var dealt := TypeChart.best(mon["types"], foe["types"])
		var taken := TypeChart.best(foe["types"], mon["types"])
		var verdict := "대등"
		var tint := Color("#bdcbd1")
		if dealt > 1.0 and taken > 1.0:
			verdict = "서로 약점"
			tint = Color("#f1cb8c")
		elif dealt > taken:
			verdict = "공격 유리" if dealt > 1.0 else "받기 유리"
			tint = Color("#9bd8b7")
		elif dealt < taken:
			verdict = "방어 불리" if taken > 1.0 else "공격 불리"
			tint = Color("#f4b3a8")
		elif dealt < 1.0:
			verdict = "서로 무효" if dealt == 0.0 else "서로 반감"
		var verdict_badge := PanelContainer.new()
		var surface := UI.box(Color.WHITE.lerp(tint, 0.48), 16)
		surface.content_margin_left = 16
		surface.content_margin_right = 16
		surface.content_margin_top = 8
		surface.content_margin_bottom = 8
		verdict_badge.add_theme_stylebox_override("panel", surface)
		verdict_badge.add_child(UI.label(verdict, 27, tint.darkened(0.66), HORIZONTAL_ALIGNMENT_CENTER))
		var card := _status_card("%s · %s" % [name, position if int(mon["hp"]) > 0 else "기절"], verdict_badge, _matchup_portrait(mon))
		card.add_child(Lay.type_chips(mon["types"]))
		var pair := HBoxContainer.new()
		pair.add_theme_constant_override("separation", 14)
		card.add_child(pair)
		_matchup_row(pair, "주는 피해 →", mon["types"], foe["types"], true)
		_matchup_row(pair, "← 받는 피해", foe["types"], mon["types"], false)

func _matchup_portrait(mon: Dictionary) -> SpriteAnim:
	var form := Data.form(_set_id, mon["id"], mon["form"])
	var sprite := SpriteAnim.new(_set_id, str(form.get("file", "")))
	sprite.custom_minimum_size = Vector2(116, 90)
	sprite.playing = false
	if int(mon["hp"]) <= 0:
		sprite.modulate.a = 0.5
	return sprite

func _matchup_row(pair: HBoxContainer, label: String, attack_types: Array, defense_types: Array, attacking: bool) -> void:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pair.add_child(column)
	column.add_child(Lay.wrap(label, 20, UI.TEXT_DIM))
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 8)
	column.add_child(chips)
	for type in attack_types:
		var multiplier := TypeChart.mult(str(type), defense_types)
		var tint := Color("#bdcbd1")
		if multiplier != 1.0:
			var favorable := multiplier > 1.0 if attacking else multiplier < 1.0
			tint = Color("#9bd8b7") if favorable else Color("#f4b3a8")
		var value := "무효" if multiplier == 0.0 else str(multiplier).trim_suffix(".0") + "배"
		var badge := VBoxContainer.new()
		badge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		badge.add_theme_constant_override("separation", 5)
		chips.add_child(badge)
		badge.add_child(UI.label("%s %s" % [type, value], 22, UI.TEXT))
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.custom_minimum_size.y = 16
		bar.max_value = 4.0
		bar.step = 0.25
		bar.value = multiplier
		bar.add_theme_stylebox_override("background", UI.box(Color("#e4ebe9"), 8))
		bar.add_theme_stylebox_override("fill", UI.box(tint.darkened(0.31), 8))
		badge.add_child(bar)
	if attack_types.size() == 1:
		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chips.add_child(spacer)

func _draw_public_rosters() -> void:
	var players: Array = Net.view.get("players", [])
	if players.size() != 2:
		return
	_status_content.add_child(Lay.wrap("공개 로스터 · 6마리", 28, UI.ACCENT))
	for seat in [_me, 1 - _me]:
		var player: Dictionary = players[seat]
		var team := Data.team(_set_id, str(player["team"]))
		if team.is_empty():
			continue
		var side: Dictionary = _b["sides"][seat]
		var known: Array = side.get("knownRosterSlots", player.get("picks", []))
		_status_content.add_child(UI.label("내 로스터" if seat == _me else "상대 로스터", 25, UI.TEXT))
		var grid := GridContainer.new()
		grid.columns = 3
		grid.add_theme_constant_override("h_separation", 8)
		grid.add_theme_constant_override("v_separation", 8)
		_status_content.add_child(grid)
		for index in team["members"].size():
			var member: Dictionary = team["members"][index]
			var selected: bool = index in known
			var card := Lay.card(UI.PANEL_HI if selected else UI.PANEL, 10)
			var panel: Control = card[0]
			panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(panel)
			var body: VBoxContainer = card[1]
			var form := str(member.get("form", "base"))
			var sprite := SpriteAnim.new(_set_id, str(Data.form(_set_id, member["species"], form).get("file", "")), true)
			sprite.custom_minimum_size.y = 72
			sprite.playing = false
			if not selected:
				sprite.modulate.a = 0.57
			body.add_child(sprite)
			body.add_child(Lay.wrap(Data.display_name(_set_id, member["species"], form), 20))
			var full_team: bool = side["mons"].size() == Net.FULL_TEAM_COUNT
			var mark := "선출 확인" if selected else ("미선출" if seat == _me else ("미등장" if full_team else "선출 미공개"))
			body.add_child(Lay.wrap(mark, 19, UI.ACCENT if selected else UI.TEXT_DIM))

func _show_effect(col: VBoxContainer, title: String, source: String, effect: String) -> void:
	col.add_child(Lay.wrap(title, 24))
	if source != "":
		col.add_child(Lay.wrap("원인  " + source, 21, UI.TEXT_DIM))
	if effect != "":
		col.add_child(Lay.wrap(effect, 21, UI.TEXT_DIM))

func _show_stage_history(col: VBoxContainer, history: Array) -> void:
	if history.is_empty():
		return
	col.add_child(Lay.wrap("최근 능력 변화 원인", 21, UI.ACCENT))
	var groups: Array[Dictionary] = []
	for entry in history:
		var source := str(entry["source"])
		var change := "%s %+d" % [STAT_KO[entry["stat"]], int(entry["delta"])]
		if groups.is_empty() or groups.back()["source"] != source or groups.back()["stats"].has(entry["stat"]):
			groups.append({ "source": source, "changes": [], "stats": [] })
		groups.back()["changes"].append(change)
		groups.back()["stats"].append(entry["stat"])
	for entry in groups.slice(-5):
		col.add_child(Lay.wrap("%s\n%s" % [entry["source"], " · ".join(entry["changes"])], 20, UI.TEXT_DIM))

func _status_card(title: String, badge: Control = null, portrait: Control = null) -> VBoxContainer:
	var card := Lay.card()
	_status_content.add_child(card[0])
	var content: VBoxContainer = card[1]
	var heading := Lay.wrap(title, 27, UI.ACCENT)
	if badge or portrait:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		content.add_child(row)
		if portrait:
			row.add_child(portrait)
		row.add_child(heading)
		heading.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if badge:
			badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(badge)
	else:
		content.add_child(heading)
	return content

func _timed_effect(name: String, turns: int) -> String:
	if name.is_empty():
		return "없음"
	return "%s · %d턴 남음" % [name, turns] if turns > 0 else name

func _pokemon_status(mon: Dictionary) -> String:
	if int(mon["hp"]) <= 0:
		return "기절"
	var effects := PackedStringArray()
	if int(mon.get("sleep", 0)) > 0:
		effects.append("잠듦")
	elif str(mon.get("status", "")) != "":
		effects.append(str(mon["status"]))
	var volatile := {"confusion": "혼란", "destinyBond": "길동무", "encoreTurns": "앙코르", "taunt": "도발", "disableTurns": "기술 봉쇄", "leechSeed": "씨뿌리기", "trapped": "교체 제한", "throatChop": "소리 기술 제한", "charge": "충전 중", "recharge": "반동으로 휴식", "dot": "그을음", "slow": "둔화"}
	for flag in volatile:
		if mon.get(flag):
			effects.append(volatile[flag])
	if int(mon.get("substitute", 0)) > 0:
		effects.append("대타출동")
	if int(mon.get("gmaxTurns", 0)) > 0:
		effects.append(_timed_effect("거다이맥스" if mon.get("gmax", false) else "다이맥스", int(mon["gmaxTurns"])))
	return "정상" if effects.is_empty() else " · ".join(effects)

func _draw_side(seat: int) -> void:
	var slot := _slot(seat)
	var side: Dictionary = _b["sides"][seat]
	var mon := _active(seat)
	var spr: SpriteAnim = _spr[slot]
	var down := int(mon.get("hp", 0)) <= 0
	spr.show_sprite(_set_id, str(Data.form(_set_id, str(mon["id"]), mon["form"]).get("file", "")), false)
	spr.modulate.a = 0.0 if down else 1.0
	var has_decoy := int(mon.get("substitute", 0)) > 0
	_decoys[slot].present(has_decoy)
	spr.self_modulate.a = 0.28 if has_decoy else 1.0
	var col: VBoxContainer = _info[slot]
	var bar := _hp_bars[slot]
	for child in col.get_children():
		if child != bar:
			col.remove_child(child)
			child.queue_free()
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.add_child(Lay.wrap(("나 · " if seat == _me else "상대 · ") + _name(seat), 26, UI.TEXT))
	col.add_child(head)
	col.add_child(Lay.type_chips(mon["types"]))
	_update_hp_bar(col, slot, int(side["active"]), mon)
	col.add_child(UI.label("체력 %d / %d" % [int(mon["hp"]), int(mon["max"])], 21, UI.TEXT_DIM))
	if seat == _me:
		col.add_child(Lay.wrap("도구 " + _item_text(mon), 21, UI.TEXT_DIM if _item_spent(mon) else UI.ACCENT))
	var st := []
	if int(mon.get("dot", 0)) > 0: st.append("그을음 %d" % int(mon["dot"]))
	if int(mon.get("slow", 0)) > 0: st.append("둔화 %d" % int(mon["slow"]))
	if mon.get("guard", false): st.append("수비 태세")
	if mon.get("status", "") != "": st.append(mon["status"])
	if has_decoy: st.append("대타출동")
	if mon.get("cursed", false): st.append("저주")
	if mon.get("terastallized", false): st.append("테라스탈 · " + str(mon["teraType"]))
	if mon.get("sleep", 0) > 0: st.append("잠듦")
	if mon.get("gmaxTurns", 0) > 0:
		st.append("%s %d" % ["거다이맥스" if mon.get("gmax", false) else "다이맥스", int(mon["gmaxTurns"])])
	for k in Data.BATTLE_RANKS:
		if int(mon.get(k, 0)) != 0:
			st.append("%s %+d" % [STAT_KO[k], int(mon[k])])
	if not st.is_empty():
		col.add_child(Lay.chips(st, func(_x): return Color(0.62, 0.82, 1.0)))
	# 팀: ● 남음 ✕ 쓰러짐 ？ 아직 안 나옴
	var team := ""
	for m in side["mons"]:
		team += "？ " if m.get("hidden", false) else ("✕ " if int(m["hp"]) <= 0 else "● ")

func _update_hp_bar(col: VBoxContainer, slot: int, index: int, mon: Dictionary) -> void:
	var bar := _hp_bars[slot]
	if not is_instance_valid(bar):
		bar = ProgressBar.new()
		bar.max_value = 1.0
		bar.step = 0.0
		bar.show_percentage = false
		bar.custom_minimum_size.y = 22
		bar.add_theme_stylebox_override("background", UI.box(UI.BG_DEEP, 11))
		var fill := UI.box(Color("#5acf85"), 11)
		bar.add_theme_stylebox_override("fill", fill)
		bar.value_changed.connect(func(value: float):
			if value <= 0.34:
				fill.bg_color = Color("#f5736b").lerp(Color("#fac74d"), smoothstep(0.12, 0.34, value))
			else:
				fill.bg_color = Color("#fac74d").lerp(Color("#5acf85"), smoothstep(0.34, 0.65, value)))
		col.add_child(bar)
		_hp_bars[slot] = bar
	col.move_child(bar, 2)
	var occupant := "%d:%s" % [index, mon["id"]]
	var ratio := clampf(float(mon["hp"]) / maxf(1.0, float(mon["max"])), 0.0, 1.0)
	var changed_mon: bool = occupant != _hp_occupants[slot]
	if not changed_mon and is_equal_approx(_hp_targets[slot], ratio):
		return
	_hp_occupants[slot] = occupant
	_hp_targets[slot] = ratio
	if _hp_tweens[slot] != null:
		_hp_tweens[slot].kill()
	if changed_mon:
		bar.value = ratio
		return
	var tween := bar.create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(bar, "value", ratio, _animation_time(0.42))
	_hp_tweens[slot] = tween

## 지닌 도구가 없거나 이미 써 버렸는지 (엔진: 소모·떨어뜨리기 모두 itemUsed)
func _item_spent(mon: Dictionary) -> bool:
	return str(mon.get("item", "")) == "" or mon.get("itemUsed", false)

## 우리 편 몬스터가 지닌 도구 이름. 한글 이름이 없으면 영문 이름을 쓴다.
func _item_text(mon: Dictionary) -> String:
	var item := str(mon.get("item", ""))
	if item == "":
		return "없음"
	var ko = Data.sets[_set_id]["items"].get(item, {}).get("ko")
	var text := str(ko) if ko != null and str(ko) != "" else item
	return text + " (사용함)" if mon.get("itemUsed", false) else text

func _clear_actions() -> void:
	for container in [_actions, _bench]:
		for child in container.get_children():
			container.remove_child(child)
			child.queue_free()
	_bench.hide()

func _actions_message(text: String) -> void:
	_clear_actions()
	var l := UI.label(text, 26, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER)
	l.custom_minimum_size = Vector2(0, 120)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_actions.add_child(l)

func _draw_actions() -> void:
	_clear_actions()
	if _b["over"]:
		var w := int(_b["winner"])
		var text := "무승부" if w < 0 else ("승리!" if w == _me else "패배")
		var surviving := [0, 0]
		for seat in 2:
			for mon: Dictionary in _b["sides"][seat]["mons"]:
				if int(mon.get("hp", 1)) > 0:
					surviving[seat] += 1
		_log.text = "대전이 끝났습니다."
		_actions.add_child(UI.label(text, 56, UI.ACCENT, HORIZONTAL_ALIGNMENT_CENTER))
		_actions.add_child(UI.label("%d턴 · 남은 포켓몬  나 %d / 상대 %d" % [int(_b["turn"]), surviving[_me], surviving[1 - _me]], 24, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
		var solo := bool(Net.view.get("solo", false))
		if solo:
			var replay := UI.button("다시 연습", 28, true, true)
			replay.tapped.connect(func(): Net.send({ "t": "again", "rematch": true }))
			_actions.add_child(replay)
		var again := UI.button("팀 변경", 28, not solo)
		again.tapped.connect(func(): Net.send({ "t": "again" }))
		_actions.add_child(again)
		return
	if not _b["waiting"]:
		_actions_message("상대를 기다리는 중…")
		return
	var need: bool = _b["sides"][_me]["need"]
	if need:
		_log.text = "기술 사용 후 교체할 포켓몬을 고르세요." if _b.get("pivotSwitch", false) else "다음에 내보낼 몬스터를 고르세요."
	var foe := _active(1 - _me)
	var me := _active(_me)
	var options: Array = _b.get("gimmicks", [])
	if _gimmick not in options:
		_gimmick = ""
	if not options.is_empty():
		var row := HBoxContainer.new()
		for option in options:
			var kind := str(option)
			var text: String = {"mega": "메가진화", "gmax": "거다이맥스" if me.get("gmax", false) else "다이맥스", "tera": "테라스탈"}[kind]
			var button := UI.button(text + (" ✓" if kind == _gimmick else ""), 24, kind == _gimmick)
			button.tapped.connect(func():
				_gimmick = "" if _gimmick == kind else kind
				_draw_actions())
			row.add_child(button)
		_actions.add_child(row)
	var bench := GridContainer.new()
	bench.columns = 2
	bench.add_theme_constant_override("h_separation", 8)
	bench.add_theme_constant_override("v_separation", 8)
	for a in _b["legal"]:
		if a["k"] == "move":
			_actions.add_child(_move_button(a, me, foe))
		else:
			bench.add_child(_swap_button(a))
	if bench.get_child_count() > 0:
		var large_team: bool = _b["sides"][_me]["mons"].size() == Net.FULL_TEAM_COUNT
		var destination := _actions if large_team else _bench
		destination.add_child(UI.label("교체" if not need else "내보낼 몬스터", 22, UI.TEXT_DIM))
		destination.add_child(bench)
		if destination == _bench:
			_bench.show()
	else:
		bench.free()

func _move_button(a: Dictionary, me: Dictionary, foe: Dictionary) -> Control:
	var preview := BEngine.preview_combatant(me, _gimmick)
	var field := _b
	if _gimmick == "mega":
		var weather: String = { "Drought": "쾌청", "Drizzle": "비", "Sand Stream": "모래바람", "Snow Warning": "눈" }.get(preview["ability"], "")
		if weather != "":
			field = _b.duplicate()
			field["weather"] = weather
	var mv := BEngine.preview_move(field, preview, str(a["id"]), "")
	var c := Lay.tap_card(UI.PANEL_HI, 12)
	var tap: TapArea = c[0]
	var col: VBoxContainer = c[1]
	col.add_theme_constant_override("separation", 2)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(UI.chip(str(mv["type"]), Data.type_color(str(mv["type"]))))
	var name := Lay.wrap(str(mv["ko"]), 25, UI.TEXT)
	head.add_child(name)
	var order_preview := ""
	if mv.get("power") != null and not mv.get("retaliate", false) and not foe.get("hidden", false):
		var eff := str(BEngine.effectiveness(str(mv["type"]), foe, preview)[1])
		if eff != "":
			var label: String = { "strong": "▲ 유리", "weak": "▼ 불리", "immune": "효과 없음" }[eff]
			head.add_child(UI.label(label, 21, Color("#14664d") if eff == "strong" else Color("#9d3937")))
		if eff != "immune":
			var range_after := BEngine.damage_range(preview, foe, mv, field)
			if mv.get("doublesBeforeTarget", false) and not mv.get("maxMove", false):
				var range_first := BEngine.damage_range(preview, foe, mv, field, true)
				order_preview = "선공·교체 상대 %d–%d  /  후공 %d–%d" % (range_first + range_after)
			else:
				head.add_child(UI.label("%d–%d" % range_after, 21, UI.TEXT_DIM))
	var move_id := str(a["id"])
	var max_pp := BEngine.max_pp(_set_id, move_id)
	if max_pp > 0:
		var remaining := int(me.get("pp", {}).get(move_id, 0))
		head.add_child(UI.chip("PP %d/%d" % [remaining, max_pp], Color(0.62, 0.82, 1.0)))
	col.add_child(head)
	if not order_preview.is_empty():
		col.add_child(Lay.wrap(order_preview, 19, UI.TEXT_DIM))
	var description := str(mv.get("desc", "")) if a["ok"] else "사용 불가: %s" % a["why"]
	if a.has("target"):
		var ally: Dictionary = _b["sides"][_me]["mons"][int(a["target"])]
		description = "되살리기 · " + Data.display_name(_set_id, ally["id"], ally["form"])
	col.add_child(Lay.wrap(description, 19, UI.TEXT_DIM))
	if a["ok"]:
		var id := str(a["id"])
		tap.tapped.connect(func():
			var action := { "k": "move", "id": id }
			if a.has("target"):
				action["target"] = a["target"]
			if _gimmick != "":
				action["gimmick"] = _gimmick
			_gimmick = ""
			_act(action))
	else:
		tap.modulate.a = 0.4
	return tap

func _swap_button(a: Dictionary) -> Control:
	var mon: Dictionary = _b["sides"][_me]["mons"][int(a["to"])]
	var c := Lay.tap_card(UI.PANEL_HI, 8)
	var tap: TapArea = c[0]
	tap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	var spr := SpriteAnim.new(_set_id, str(Data.form(_set_id, str(mon["id"]), mon["form"]).get("file", "")), true)
	spr.custom_minimum_size = Vector2(67, 67)
	spr.playing = false
	row.add_child(spr)
	var info := VBoxContainer.new()
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(Lay.wrap(Data.display_name(_set_id, mon["id"], mon["form"]), 21, UI.TEXT))
	info.add_child(UI.label("%d / %d" % [int(mon["hp"]), int(mon["max"])], 19, UI.TEXT_DIM))
	var item := UI.label(_item_text(mon), 18, UI.TEXT_DIM if _item_spent(mon) else UI.ACCENT)
	item.clip_text = true
	info.add_child(item)
	row.add_child(info)
	(c[1] as VBoxContainer).add_child(row)
	var to := int(a["to"])
	tap.tapped.connect(func(): _act({ "k": "swap", "to": to }))
	return tap

func _act(a: Dictionary) -> void:
	if _playing:
		return
	_actions_message("상대를 기다리는 중…")
	Net.send({ "t": "act", "a": a })

# ───────────── 사건 재생 ─────────────

func _animation_time(seconds: float) -> float:
	return seconds * ANIMATION_PACE / float(PLAYBACK_RATES[_playback_index])

func _wait(t: float) -> void:
	await get_tree().create_timer(_animation_time(t)).timeout

func _who(seat: int) -> String:
	return "나의 " if seat == _me else "상대 "

func _rank_effect(slot: int, style: String, tint: Color) -> Control:
	var effect := RankEffect.new()
	var from: Control = _spr[slot]
	var to: Control = _spr[1 - slot]
	var local := _arena_effects.get_global_transform().affine_inverse()
	effect.start = local * from.get_global_rect().get_center()
	if style == "self_field":
		effect.start = local * _backdrop.get_global_rect().get_center()
	effect.finish = effect.start if style in ["drop", "rise"] or style.begins_with("self_") else local * to.get_global_rect().get_center()
	effect.style = style
	effect.tint = tint
	_arena_effects.add_child(effect)
	return effect

func _animate_rank_effect(slot: int, style: String, tint: Color, duration: float) -> void:
	var effect := _rank_effect(slot, style, tint)
	var tween := effect.create_tween()
	tween.tween_property(effect, "progress", 1.0, _animation_time(duration))
	tween.tween_callback(effect.queue_free)

func _float_text(slot: int, text: String, color: Color, font_size := 52) -> void:
	var spr: Control = _spr[slot]
	var l := UI.label(text, font_size, color, HORIZONTAL_ALIGNMENT_CENTER)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 10)
	l.size = Vector2(spr.size.x, 70)
	l.position = spr.global_position + Vector2(0, spr.size.y * 0.3)
	add_child(l)
	if is_instance_valid(_status_layer):
		move_child(_status_layer, -1)
	var tw := l.create_tween()
	tw.tween_property(l, "position:y", l.position.y - 80, _animation_time(0.7)).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(l, "modulate:a", 0.0, _animation_time(0.3)).set_delay(_animation_time(0.4))
	tw.tween_callback(l.queue_free)

func _draw_history() -> void:
	if _history_cursor == 0 and _status_content.get_child_count() == 0:
		_status_content.add_child(Lay.wrap("대전 시작", 22, UI.TEXT_DIM))
	while _history_cursor < _history.size():
		var entry := _history[_history_cursor]
		_history_cursor += 1
		if entry["kind"] == "turn":
			_history_group = _status_card(entry["title"])
			continue
		if not is_instance_valid(_history_group):
			_history_group = _status_card("전투 진행")
		_history_group.add_child(Lay.wrap(entry["title"], 23, UI.TEXT))
		if not str(entry["detail"]).is_empty():
			_history_group.add_child(Lay.wrap(entry["detail"], 20, UI.TEXT_DIM))

func _record_event(e: Dictionary) -> void:
	var seat := int(e.get("seat", 0))
	var kind := str(e["e"])
	var title := ""
	var detail := ""
	var mon := _name(seat)
	match kind:
		"turn":
			title = "턴 %d" % int(e["n"])
		"order":
			title = "행동 순서 · " + str(e["reason"])
			var lines := PackedStringArray()
			for action in e["actions"]:
				var priority := "%+d" % int(action["pri"])
				if action["pri"] != action["basePriority"]:
					priority += " (기본 %+d)" % int(action["basePriority"])
				lines.append("%d. %s  |  우선도 %s · 스피드 %d" % [lines.size() + 1, action["name"], priority, int(action["speed"])])
			if int(e["room"]) > 0:
				lines.append("트릭룸 · %d턴 남음" % int(e["room"]))
			detail = "\n".join(lines)
		"use":
			title = "%s의 %s" % [mon, e["name"]]
		"swap":
			title = "%s%s 등장" % [_who(seat), Data.species(_set_id, e["id"]).get("ko", e["id"])]
		"dmg":
			var source := str(e.get("src", ""))
			title = "%s · 피해 %d · 남은 HP %d" % [mon, int(e["amount"]), int(e["hp"])]
			if not source.is_empty():
				title += " · " + source
		"heal":
			title = "%s · HP %d 회복 · 남은 HP %d" % [mon, int(e["amount"]), int(e["hp"])]
		"substitute":
			title = "%s · 대타 %s" % [mon, e["what"]]
			if e.has("amount"):
				title += " · 피해 %d" % int(e["amount"])
		"transform":
			title = "%s · %s" % [mon, e["what"]]
		"status", "damage_note":
			title = "%s · %s" % [mon, e["what"]]
		"field":
			title = str(e["what"])
			detail = str(e.get("source", ""))
		"stage":
			var changes := PackedStringArray()
			for entry in e.get("changes", [e]):
				changes.append("%s %+d" % [STAT_KO.get(entry["stat"], entry["stat"]), int(entry["delta"])])
			title = "%s · %s" % [mon, " · ".join(changes)]
			detail = str(e.get("source", ""))
		"need":
			title = "%s 교체 대상 선택" % _who(seat).strip_edges()
		"faint":
			title = "%s 기절" % mon
		"over":
			title = "대전 종료 · " + ("무승부" if e["winner"] < 0 else ("승리" if e["winner"] == _me else "패배"))
	if title.is_empty():
		return
	if e.has("trace"):
		detail = " · ".join(PackedStringArray(e["trace"]))
	_history.append({"kind": kind, "title": title, "detail": detail})
	if _sheet_mode == &"history" and is_instance_valid(_status_content):
		_draw_history()

func _play(e: Dictionary, final: Dictionary) -> void:
	_record_event(e)
	var seat := int(e.get("seat", 0))
	var slot := _slot(seat)
	var spr: SpriteAnim = _spr[slot]
	match str(e["e"]):
		"turn":
			_turn.text = "턴 %d" % int(e["n"])
		"swap":
			_animate_rank_effect(slot, "self_warp", Color("#44a98c"), 0.36)
			var side: Dictionary = _b["sides"][seat]
			var to := int(e["to"])
			if side["mons"][to].get("hidden", false):
				var fresh: Dictionary = (final["sides"][seat]["mons"][to] as Dictionary).duplicate()
				fresh["hp"] = fresh["max"]
				fresh.erase("substitute")
				for k in ["dot", "slow"] + Data.RANK_STATS:
					fresh[k] = 0
				side["mons"][to] = fresh
			var tw := spr.create_tween()
			tw.tween_property(spr, "modulate:a", 0.0, _animation_time(0.15))
			await tw.finished
			side["active"] = to
			_draw_side(seat)
			_animate_rank_effect(slot, "self_warp", Data.type_color(str(_active(seat)["types"][0])), 0.52)
			spr.modulate.a = 0.0
			spr.create_tween().tween_property(spr, "modulate:a", 1.0, _animation_time(0.2))
			_log.text = "%s%s 등장!" % [_who(seat), _name(seat)]
			await _wait(0.55)
		"use":
			var move_id := str(e["move"])
			var move := BEngine.move(_set_id, move_id)
			var move_name := str(e.get("name", move.get("ko", "")))
			_log.text = "%s%s의 [%s]!" % [_who(seat), _name(seat), move_name]
			if move_name == move.get("ko", "") and FIELD_CASTS.has(move_id):
				var visual: Array = FIELD_CASTS[move_id]
				var target_slot := 1 - slot if move_id in ["Stealth Rock", "Spikes", "Toxic Spikes", "Sticky Web", "Defog"] else slot
				_animate_rank_effect(target_slot, visual[0], visual[1], 0.62)
				await _wait(0.65)
				return
			if move_name == move.get("ko", "") and SELF_RANK_STYLES.has(move_id):
				var visual: Array = SELF_RANK_STYLES[move_id]
				_animate_rank_effect(slot, visual[0], visual[1], 0.86)
				await _wait(0.90)
				return
			if move_name == move.get("ko", "") and move.get("effects", []).any(func(effect): return effect["kind"] == "debuff"):
				_animate_rank_effect(slot, RANK_STYLES.get(move_id, "pulse"), Data.type_color(str(move["type"])), 0.62)
				await _wait(0.66)
				return
			var move_type := str(move.get("type", "노말"))
			var tint := Data.type_color(move_type)
			if move.get("power") != null:
				_animate_rank_effect(slot, ATTACK_STYLES.get(move_type, "pulse"), tint, 0.48)
			elif move_id != "Substitute":
				_animate_rank_effect(slot, "self_charge", tint, 0.46)
			var dir := -1.0 if slot == 1 else 1.0
			var tw := spr.create_tween().set_trans(Tween.TRANS_QUAD)
			tw.tween_property(spr, "position", spr.position + Vector2(-50 * dir, 40 * dir), _animation_time(0.12))
			tw.tween_property(spr, "position", spr.position, _animation_time(0.18))
			await _wait(0.55)
		"substitute":
			var mon := _active(seat)
			mon["substitute"] = int(e["hp"])
			if e.has("userHp"):
				mon["hp"] = int(e["userHp"])
			_draw_side(seat)
			_decoys[slot].animate(str(e["what"]), _animation_time(0.33))
			_animate_rank_effect(slot, "self_impact" if e["what"] == "파괴" else "self_warp", Color("#55a955"), 0.43)
			_log.text = "대타출동!" if e["what"] == "발동" else ("대타가 사라졌다!" if e["what"] == "파괴" else "대타가 공격을 막았다!")
			await _wait(0.36)
		"dmg":
			_active(seat)["hp"] = int(e["hp"])
			_draw_side(seat)
			spr.modulate.a = 1.0
			var big := str(e.get("eff", "")) == "strong"
			var critical: bool = e.get("critical", false)
			var impact_tint := Color("#d88d14") if big or critical else Color("#d2544a")
			_animate_rank_effect(slot, "self_impact_heavy" if big or critical else "self_impact", impact_tint, 0.54)
			_float_text(slot, "-%d" % int(e["amount"]), Color(1.0, 0.35, 0.3) if not big else Color(1.0, 0.8, 0.2))
			var note: String = { "strong": "효과가 좋다!", "weak": "효과가 별로다…", "immune": "효과가 없다!" }.get(str(e.get("eff", "")), "")
			if str(e.get("src", "")) == "dot": note = "그을음 피해"
			if str(e.get("src", "")) == "recoil": note = "반동 피해"
			if e.get("guard", false): note = "수비 태세로 막았다! " + note
			if e.get("critical", false):
				note = ("급소에 맞았다! " + note).strip_edges()
			if note != "":
				_log.text = note
			var amp := 16.0 if big else 9.0
			var tw := spr.create_tween()
			for i in 4:
				tw.tween_property(spr, "position:x", spr.position.x + (amp if i % 2 == 0 else -amp), _animation_time(0.04))
			tw.tween_property(spr, "position:x", spr.position.x, _animation_time(0.04))
			Input.vibrate_handheld(30 if big else 15)
			await _wait(0.6)
		"heal":
			_active(seat)["hp"] = int(e["hp"])
			_draw_side(seat)
			_animate_rank_effect(slot, "self_heal", Color("#25a472"), 0.55)
			_float_text(slot, "+%d" % int(e["amount"]), Color(0.4, 0.9, 0.55))
			await _wait(0.5)
		"transform":
			var effect := str(e.get("effect", ""))
			match effect:
				"disguise_break", "ice_break":
					var tint := Color(0.94, 0.74, 0.98) if effect == "disguise_break" else Color(0.58, 0.88, 1.0)
					_animate_rank_effect(slot, "self_shell", tint, 0.62)
					await _wait(0.28)
				"ice_restore":
					_animate_rank_effect(slot, "self_ice_restore", Color(0.58, 0.88, 1.0), 0.62)
					await _wait(0.28)
			_b["sides"][seat]["mons"][int(_b["sides"][seat]["active"])] = e["mon"].duplicate(true)
			_draw_side(seat)
			_log.text = "%s%s · %s" % [_who(seat), _name(seat), e["what"]]
			if effect.is_empty():
				var tint := Data.type_color(str(e["mon"].get("teraType", ""))) if e["what"] == "테라스탈" else Color("#985bc9")
				_animate_rank_effect(slot, "self_transform", tint, 0.74)
			await _wait(0.6)
		"field":
			var key := str(e.get("key", ""))
			var field_name := str(e.get("value", e["what"]))
			var field_tint: Color = FieldBackdrop.TINTS.get(field_name, Color("#7566c4"))
			_animate_rank_effect(slot, "self_field" if key in ["weather", "terrain", "trickRoom"] else "self_charge", field_tint, 0.54)
			if key in ["weather", "terrain", "trickRoom"]:
				var turns := int(e["turns"])
				if key == "trickRoom":
					_b["trickRoom"] = turns
				else:
					_b[key] = e["value"]
					_b[key + "Turns"] = turns
				var sources: Dictionary = _b.get("effectSources", {}).duplicate()
				sources[key] = e.get("source", "")
				_b["effectSources"] = sources
				_draw_conditions()
				if is_instance_valid(_status_content):
					_draw_status()
			var source := str(e.get("source", ""))
			_log.text = str(e["what"]) if source.is_empty() else "%s · %s" % [e["what"], source]
			await _wait(0.55)
		"status":
			_log.text = "%s%s: %s" % [_who(seat), _name(seat), e["what"]]
			_animate_rank_effect(slot, "self_status", Color("#8869b8"), 0.44)
			await _wait(0.45)
		"stage":
			var source := str(e.get("source", ""))
			var delta := int(e["delta"])
			var changes := PackedStringArray()
			for entry: Dictionary in e.get("changes", [e]):
				changes.append("%s %+d" % [STAT_KO.get(str(entry["stat"]), ""), int(entry["delta"])])
			var change := "%s%s · %s" % [_who(seat), _name(seat), " · ".join(changes)]
			_log.text = change if source.is_empty() else "%s\n%s" % [change, source]
			var tint := Color(0.71, 0.74, 1.0) if delta < 0 else Color(0.49, 0.93, 0.69)
			var float_label := changes[0] if changes.size() == 1 else "%d개 능력 %s" % [changes.size(), "↓" if delta < 0 else "↑"]
			_animate_rank_effect(slot, "drop" if delta < 0 else "rise", tint, 0.60)
			_float_text(slot, float_label, tint, 31)
			await _wait(0.70)
		"faint":
			_log.text = "%s%s 쓰러졌다!" % [_who(seat), _name(seat)]
			_animate_rank_effect(slot, "self_faint", Color("#78799a"), 0.6)
			var tw := spr.create_tween()
			tw.tween_property(spr, "modulate:a", 0.0, _animation_time(0.35))
			Input.vibrate_handheld(40)
			await _wait(0.7)
		"over":
			await _wait(0.3)
