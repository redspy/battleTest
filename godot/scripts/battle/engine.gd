class_name BEngine
## 대회 팀 싱글 대전 엔진 (순수 함수, 상태는 Dictionary).
## 레벨 50 능력치와 기술별 PP 규칙을 사용한다.
##
## 상태: { turn, over, winner(-1 무승부), rng, sides:[{active, mons:[...], choice, need}] }
## 행동: { k:"move", id } | { k:"swap", to }
## 사건: turn / swap / use / dmg / heal / status / stage / faint / need / over  (화면 연출용)

const SET := "pokemon"

const HAZARDS := {"stealthRock": "스텔스록", "spikes": "압정", "toxicSpikes": "독압정", "stickyWeb": "끈적끈적네트"}
const SCREENS := {"reflect": "리플렉터", "lightScreen": "빛의장막", "auroraVeil": "오로라베일"}

static func rules() -> Dictionary:
	return Data.battle_rules

static func create(picks0: Array, picks1: Array, rng_seed: int, set_id: String = SET, allow_gmax := false) -> Dictionary:
	var sides := []
	for picks in [picks0, picks1]:
		var seat := sides.size()
		var mons := []
		for member in picks:
			var id := str(member["species"])
			var listed := str(member.get("form", "base"))
			var mega := listed if listed.begins_with("mega") else ""
			var form := str(member.get("preMegaForm", "eternal" if id == "floette" else "base")) if mega != "" else ("base" if listed == "gmax" else listed)
			if id == "zacian":
				form = "crowned" if member.get("item") == "Rusted Sword" else "base"
			var detail := Data.form(set_id, id, form)
			var gmax := Data.form(set_id, id, "gmax")
			var training: Dictionary = member.get("training", {})
			var sp := Data.species(set_id, id)
			var base_stats: Dictionary = detail["baseStats"]
			var stats := Data.battle_stats(base_stats, training)
			var hp := int(stats["hp"])
			var moves := _configured_moves(set_id, member, sp)
			var pp := {}
			for id_move in moves:
				pp[id_move] = max_pp(set_id, str(id_move))
			var mon := { "id": id, "set": set_id, "form": form, "types": Data.types(set_id, id, form),
				"moves": moves, "pp": pp, "stats": stats, "canEvolve": sp.get("canEvolve", false), "teraType": member.get("teraType", ""),
				"seat": seat, "mega": mega, "gmax": gmax.get("id") == "gmax", "dynamax": member.get("dynamax", false), "gmaxTurns": 0, "training": training,
				"ability": member.get("ability", detail.get("battleAbility", "")), "item": member.get("item", ""),
				"itemUsed": false, "choiceMove": "", "fresh": true, "status": "", "sleep": 0, "hp": hp, "max": hp,
				"atk": 0, "def": 0, "spa": 0, "spd": 0, "spe": 0, "accuracy": 0, "evasion": 0, "dot": 0, "slow": 0,
				"guard": false, "guardChain": 0, "seen": false, "stageHistory": [] }
			var memory_type := _memory_type(mon)
			if memory_type != "" and mon["ability"] == "RKS System":
				mon["types"] = [memory_type]
			mons.append(mon)
		mons[0]["seen"] = true
		sides.append({ "active": 0, "mons": mons, "choice": null, "need": false, "usedGimmick": false, "tailwind": 0, "gmaxResidual": "", "gmaxResidualTurns": 0, "faints": 0, "effectSources": {} })
	var state := { "turn": 1, "over": false, "winner": -1, "rng": rng_seed & 0x7fffffff, "sides": sides,
		"weather": "", "weatherTurns": 0, "terrain": "", "terrainTurns": 0, "trickRoom": 0, "effectSources": {}, "allowGmax": allow_gmax }
	var first := 0 if _stat(active(state, 0), "spe") >= _stat(active(state, 1), "spe") else 1
	_enter(state, first, [])
	_enter(state, 1 - first, [])
	return state

static func _rand(s: Dictionary) -> float:
	s["rng"] = (int(s["rng"]) * 1103515245 + 12345) & 0x7fffffff
	return float(int(s["rng"]) >> 8) / float(0x800000)

static func active(s: Dictionary, seat: int) -> Dictionary:
	var side: Dictionary = s["sides"][seat]
	return side["mons"][int(side["active"])]

static func move(set_id: String, id: String) -> Dictionary:
	if id == "practice_struggle":
		return { "ko": "발버둥", "type": "노말", "power": 50, "damageClass": "physical", "typeless": true,
			"effects": [{ "kind": "struggle" }], "desc": "사용할 수 있는 기술이 없을 때 공격하고 최대 HP의 ¼을 잃습니다." }
	if id == "practice_recharge":
		return { "ko": "반동으로 쉬기", "type": "노말", "desc": "직전 기술의 반동으로 이번 턴에 쉽니다." }
	return Data.move(set_id, id)

static func max_pp(set_id: String, id: String) -> int:
	return int(move(set_id, id).get("pp", 0))

static func _configured_moves(set_id: String, member: Dictionary, species: Dictionary) -> Array:
	var sets: Dictionary = Data.sets[set_id]["practice_sets"]
	var id := str(member["species"])
	var form_key := "%s:%s" % [id, member.get("form", "base")]
	var roster: Array = sets.get(form_key, sets.get(id, species.get("moves", [])))
	var recorded: Array = member.get("moves", [])
	var configured := recorded.filter(func(move_id): return max_pp(set_id, str(move_id)) > 0)
	if configured.is_empty():
		return roster.filter(func(move_id): return max_pp(set_id, str(move_id)) > 0)
	for move_id in member.get("practiceMoves", []):
		if configured.size() < 4 and not configured.has(move_id) and max_pp(set_id, str(move_id)) > 0:
			configured.append(move_id)
	return configured

static func _source(mon: Dictionary, category: String, id: String) -> String:
	var labels := {
		"Psychic Surge": "사이코메이커", "Electric Surge": "일렉트릭메이커", "Misty Surge": "미스트메이커",
		"Contrary": "심술꾸러기", "Competitive": "승기", "Weak Armor": "깨어진갑옷", "Weak Armour": "깨어진갑옷",
	}
	var entries: Dictionary = Data.sets[mon["set"]][category]
	var name := str(entries.get(id, {}).get("ko", labels.get(id, id)))
	var kind: String = { "abilities": "특성", "items": "도구" }[category]
	return "%s의 %s %s" % [Data.display_name(mon["set"], mon["id"], mon["form"]), kind, name]

static func _memory_type(mon: Dictionary) -> String:
	if mon.get("id") != "silvally" or mon.get("itemUsed", false):
		return ""
	return str(Data.sets[mon["set"]]["items"].get(mon["item"], {}).get("memoryType", ""))

static func _set_terrain(s: Dictionary, mon: Dictionary, value: String, ev: Array, source: String) -> void:
	var extended: bool = mon["item"] == "Terrain Extender" and not mon["itemUsed"]
	if extended:
		source += " · 그라운드코트로 8턴"
	_field(s, "terrain", value, ev, 8 if extended else 5, source)

static func _field(s: Dictionary, key: String, value: String, ev: Array, turns := 5, source := "") -> void:
	if s[key] == value and int(s[key + "Turns"]) > 0:
		return
	s[key] = value
	s[key + "Turns"] = turns
	s["effectSources"][key] = source
	ev.append({ "e": "field", "what": value, "source": source, "key": key, "value": value, "turns": turns })
	if key == "terrain":
		for seat in 2:
			_activate_seed(s, seat, ev)
	elif key == "weather" and value == "눈":
		for seat in 2:
			_restore_ice_face(s, seat, ev)

static func _activate_seed(s: Dictionary, seat: int, ev: Array) -> void:
	var mon := active(s, seat)
	if mon["itemUsed"]:
		return
	var defense_seed: String = {"그래스필드": "Grassy Seed", "일렉트릭필드": "Electric Seed"}.get(s["terrain"], "")
	if defense_seed != "" and mon["item"] == defense_seed:
		mon["itemUsed"] = true
		_stage(mon, seat, "def", 1, ev, _source(mon, "items", defense_seed))
	if mon["item"] == "Psychic Seed" and s["terrain"] == "사이코필드":
		mon["itemUsed"] = true
		_stage(mon, seat, "spd", 1, ev, _source(mon, "items", "Psychic Seed"))

static func _stage(mon: Dictionary, seat: int, stat: String, delta: int, ev: Array, source: String, opponent_effect := false) -> void:
	if int(mon["hp"]) <= 0 or (delta < 0 and opponent_effect and mon["ability"] == "Flower Veil" and "풀" in mon["types"]):
		return
	var before := int(mon[stat])
	var applied := -delta if mon["ability"] == "Contrary" else delta
	mon[stat] = clampi(before + applied, -6, 6)
	if int(mon[stat]) != before:
		var reason := source
		if mon["ability"] == "Contrary":
			reason += " · " + _source(mon, "abilities", "Contrary") + "로 반전"
		_record_stage(mon, seat, stat, before, reason, ev)
		if applied < 0 and opponent_effect and mon["ability"] in ["Defiant", "Competitive"]:
			_stage(mon, seat, "atk" if mon["ability"] == "Defiant" else "spa", 2, ev, _source(mon, "abilities", mon["ability"]))

static func _record_stage(mon: Dictionary, seat: int, stat: String, before: int, source: String, ev: Array) -> void:
	var event := { "e": "stage", "seat": seat, "stat": stat, "delta": int(mon[stat]) - before, "source": source }
	var history: Array = mon["stageHistory"]
	history.append(event)
	if history.size() > 24:
		history.pop_front()
	ev.append(event)

static func _enter(s: Dictionary, seat: int, ev: Array, switching := true) -> void:
	var mon := active(s, seat)
	var side: Dictionary = s["sides"][seat]
	_activate_seed(s, seat, ev)
	if switching:
		if mon["item"] != "Heavy-Duty Boots" or mon["itemUsed"]:
			if not _entry_hazards(s, seat, ev):
				return
		elif _grounded(mon) and "독" in mon["types"]:
			_clear_side(side, ["toxicSpikes"])
	if mon["ability"] == "Trace":
		var copied := str(active(s, 1 - seat)["ability"])
		if copied not in ["", "Trace", "Disguise", "Stance Change", "Multitype", "RKS System", "Schooling", "Shields Down", "Comatose", "Ice Face", "Gulp Missile", "Zero to Hero", "Commander", "Imposter", "Illusion", "Power Construct"]:
			mon["tracedAbility"] = true
			mon["ability"] = copied
			ev.append({"e": "status", "seat": seat, "what": "트레이스로 %s 복제" % Data.sets[mon["set"]]["abilities"].get(copied, {}).get("ko", copied)})
	match str(mon["ability"]):
		"Drought": _field(s, "weather", "쾌청", ev, 5, _source(mon, "abilities", "Drought"))
		"Drizzle": _field(s, "weather", "비", ev, 5, _source(mon, "abilities", "Drizzle"))
		"Sand Stream": _field(s, "weather", "모래바람", ev, 5, _source(mon, "abilities", "Sand Stream"))
		"Snow Warning": _field(s, "weather", "눈", ev, 5, _source(mon, "abilities", "Snow Warning"))
		"Grassy Surge": _set_terrain(s, mon, "그래스필드", ev, _source(mon, "abilities", mon["ability"]))
		"Psychic Surge": _set_terrain(s, mon, "사이코필드", ev, _source(mon, "abilities", mon["ability"]))
		"Electric Surge", "Hadron Engine": _set_terrain(s, mon, "일렉트릭필드", ev, _source(mon, "abilities", mon["ability"]))
		"Intrepid Sword":
			if not mon.get("intrepidUsed", false):
				mon["intrepidUsed"] = true
				_stage(mon, seat, "atk", 1, ev, _source(mon, "abilities", "Intrepid Sword"))
		"Dauntless Shield":
			if not mon.get("dauntlessUsed", false):
				mon["dauntlessUsed"] = true
				_stage(mon, seat, "def", 1, ev, _source(mon, "abilities", "Dauntless Shield"))
		"Misty Surge": _set_terrain(s, mon, "미스트필드", ev, _source(mon, "abilities", mon["ability"]))
		"Intimidate":
			var foe := active(s, 1 - seat)
			if foe["ability"] == "Mirror Armor":
				_stage(mon, seat, "atk", -1, ev, _source(mon, "abilities", "Intimidate") + " · " + _source(foe, "abilities", "Mirror Armor") + "로 반사", true)
			elif foe["ability"] not in ["Clear Body", "White Smoke", "Hyper Cutter", "Inner Focus", "Own Tempo", "Oblivious", "Scrappy"]:
				_stage(foe, 1 - seat, "atk", -1, ev, _source(mon, "abilities", "Intimidate"), true)
		"Hospitality": pass # 아군이 동시에 나와 있을 때만 발동한다.
	if s["weather"] == "눈":
		_restore_ice_face(s, seat, ev)

static func _entry_hazards(s: Dictionary, seat: int, ev: Array) -> bool:
	var mon := active(s, seat)
	var side: Dictionary = s["sides"][seat]
	if side.get("stealthRock", false) and mon["ability"] != "Magic Guard":
		var rock := float(effectiveness("바위", mon)[0])
		_chip_damage(mon, seat, maxi(1, floori(float(mon["max"]) * rock / 8.0)), ev, HAZARDS["stealthRock"])
		if mon["hp"] <= 0:
			return false
	if not _grounded(mon):
		return true
	var spikes := int(side.get("spikes", 0))
	if spikes > 0 and mon["ability"] != "Magic Guard":
		var fraction: float = [0.0, 0.125, 1.0 / 6.0, 0.25][spikes]
		_chip_damage(mon, seat, maxi(1, floori(float(mon["max"]) * fraction)), ev, HAZARDS["spikes"])
		if mon["hp"] <= 0:
			return false
	var toxic := int(side.get("toxicSpikes", 0))
	if toxic > 0:
		if "독" in mon["types"]:
			_clear_side(side, ["toxicSpikes"])
		else:
			_apply_status(mon, seat, "맹독" if toxic == 2 else "독", ev, s)
	if side.get("stickyWeb", false):
		_stage(mon, seat, "spe", -1, ev, str(side["effectSources"].get("stickyWeb", HAZARDS["stickyWeb"])), true)
	return true

static func _clear_side(side: Dictionary, keys: Array) -> void:
	for key in keys:
		side.erase(key)
		side["effectSources"].erase(key)

static func _gimmicks(s: Dictionary, seat: int) -> Array:
	var side: Dictionary = s["sides"][seat]
	if side["usedGimmick"] or side["need"] or s.get("pivotSeat", -1) >= 0 or active(s, seat)["hp"] <= 0:
		return []
	var mon := active(s, seat)
	var result := []
	if mon["mega"] != "" and mon["form"] != mon["mega"]:
		var next := Data.form(mon["set"], mon["id"], mon["mega"])
		if next.get("requiresItem", "") == mon["item"] and mon["item"] != "":
			result.append("mega")
	if s["allowGmax"] and (mon["gmax"] or mon["dynamax"]):
		result.append("gmax")
	if Data.TYPE_COLOR.has(str(mon.get("teraType", ""))):
		result.append("tera")
	return result

static func _transform(s: Dictionary, seat: int, kind: String, ev: Array) -> void:
	var mon := active(s, seat)
	s["sides"][seat]["usedGimmick"] = true
	if kind == "mega":
		_set_form(mon, mon["mega"])
		var detail := Data.form(mon["set"], mon["id"], mon["form"])
		var former: String = mon["ability"]
		mon["ability"] = detail.get("battleAbility", former)
		ev.append({ "e": "transform", "seat": seat, "mon": mon.duplicate(true), "what": "메가진화" })
		if mon["ability"] != former:
			_enter(s, seat, ev, false)
	elif kind == "tera":
		_apply_tera(mon)
		ev.append({"e": "transform", "seat": seat, "mon": mon.duplicate(true), "what": "테라스탈"})
	else:
		mon["previousForm"] = mon["form"]
		if mon["gmax"]:
			mon["form"] = "gmax"
		mon["gmaxTurns"] = 3
		mon["hp"] = int(mon["hp"]) * 2
		mon["max"] = int(mon["max"]) * 2
		ev.append({ "e": "transform", "seat": seat, "mon": mon.duplicate(true), "what": "거다이맥스" if mon["gmax"] else "다이맥스" })

static func _apply_tera(mon: Dictionary) -> void:
	mon["originalTypes"] = mon["types"].duplicate()
	mon["types"] = [str(mon["teraType"])]
	mon["terastallized"] = true

static func _set_form(mon: Dictionary, form: String) -> void:
	mon["form"] = form
	mon["types"] = [mon["teraType"]] if mon.get("terastallized", false) else Data.types(mon["set"], mon["id"], form)
	mon["stats"] = Data.battle_stats(Data.form(mon["set"], mon["id"], form)["baseStats"], mon["training"])

static func _change_face(mon: Dictionary, seat: int, form: String, effect: String, message: String, ev: Array) -> void:
	_set_form(mon, form)
	ev.append({"e": "transform", "seat": seat, "mon": mon.duplicate(true), "what": message, "effect": effect})

static func _restore_ice_face(s: Dictionary, seat: int, ev: Array) -> void:
	var mon := active(s, seat)
	if mon["id"] == "eiscue" and mon["ability"] == "Ice Face" and mon["form"] == "noice" and int(mon["hp"]) > 0:
		_change_face(mon, seat, "base", "ice_restore", "아이스페이스 복구", ev)

static func preview_combatant(mon: Dictionary, gimmick: String) -> Dictionary:
	if gimmick == "":
		return mon
	var preview := mon.duplicate()
	if gimmick == "gmax":
		if mon["gmax"]:
			preview["form"] = "gmax"
		preview["gmaxTurns"] = 3
	elif gimmick == "tera":
		_apply_tera(preview)
	elif gimmick == "mega":
		_set_form(preview, preview["mega"])
		preview["ability"] = Data.form(preview["set"], preview["id"], preview["form"]).get("battleAbility", preview["ability"])
	return preview

static func preview_move(s: Dictionary, mon: Dictionary, id: String, gimmick: String) -> Dictionary:
	return _effective_move(s, preview_combatant(mon, gimmick), id)

static func move_name(mv: Dictionary) -> String:
	return str(mv.get("en", ""))

static func _power_for_order(mv: Dictionary, attacks_first: bool) -> Dictionary:
	if not attacks_first or not mv.get("doublesBeforeTarget", false) or mv.get("maxMove", false):
		return mv
	var adjusted := mv.duplicate()
	adjusted["power"] = int(mv["power"]) * 2
	return adjusted

static func damage_range(att: Dictionary, foe: Dictionary, mv: Dictionary, field: Dictionary, attacks_first := false) -> Array[int]:
	var adjusted := _power_for_order(mv, attacks_first)
	return [damage(att, foe, adjusted, 85, field), damage(att, foe, adjusted, 100, field)]

static func _max_power(power: int, type: String) -> int:
	var reduced := type in ["격투", "독"]
	var thresholds := [150, 110, 75, 65, 55, 45]
	var powers := [100, 95, 90, 85, 80, 75] if reduced else [150, 140, 130, 120, 110, 100]
	for i in thresholds.size():
		if power >= thresholds[i]:
			return powers[i]
	return 70 if reduced else 90

static func _end_gmax(mon: Dictionary, seat: int, ev: Array) -> void:
	mon["form"] = mon["previousForm"]
	mon["gmaxTurns"] = 0
	mon["hp"] = ceili(float(mon["hp"]) / 2.0)
	mon["max"] = int(mon["stats"]["hp"])
	ev.append({ "e": "transform", "seat": seat, "mon": mon.duplicate(true), "what": "거다이맥스 종료" if mon["gmax"] else "다이맥스 종료" })

static func _grounded(mon: Dictionary) -> bool:
	return "비행" not in mon["types"] and mon["ability"] != "Levitate" and not (mon.get("item") == "Air Balloon" and not mon.get("itemUsed", false))

static func _speed(s: Dictionary, seat: int) -> int:
	var mon := active(s, seat)
	var speed := _stat(mon, "spe")
	if mon["item"] == "Choice Scarf" and not mon["itemUsed"] and mon["gmaxTurns"] == 0:
		speed = floori(speed * 1.5)
	if s["sides"][seat]["tailwind"] > 0:
		speed *= 2
	if (mon["ability"] == "Sand Rush" and s["weather"] == "모래바람") or (mon["ability"] == "Swift Swim" and s["weather"] == "비") or (mon["ability"] == "Chlorophyll" and s["weather"] == "쾌청") or (mon["ability"] == "Unburden" and mon["itemUsed"] and not mon.get("lostItemBeforeSwitch", false)):
		speed *= 2
	return speed

static func _stat(mon: Dictionary, key: String) -> int:
	var base := int(mon["stats"][key])
	var stage := int(mon[key])
	var value := floori(base * (2.0 + stage) / 2.0) if stage >= 0 else floori(base * 2.0 / (2 - stage))
	if key == "spe" and (int(mon["slow"]) > 0 or mon.get("status") == "마비"):
		value = floori(value / 2.0)
	return maxi(1, value)

static func effectiveness(move_type: String, defender: Dictionary, attacker := {}) -> Array:
	var balloon: bool = defender.get("item") == "Air Balloon" and not defender.get("itemUsed", false)
	var levitates: bool = move_type == "땅" and (balloon or (defender.get("ability") == "Levitate" and attacker.get("ability") != "Mold Breaker"))
	var electric_immunity: bool = move_type == "전기" and defender.get("ability") in ["Lightning Rod", "Volt Absorb"] and attacker.get("ability") != "Mold Breaker"
	var water_immunity: bool = move_type == "물" and defender.get("ability") == "Water Absorb" and attacker.get("ability") != "Mold Breaker"
	var multiplier := 0.0 if levitates or electric_immunity or water_immunity else TypeChart.mult(move_type, defender["types"])
	var label := "immune" if multiplier == 0.0 else ("strong" if multiplier > 1.0 else ("weak" if multiplier < 1.0 else ""))
	return [multiplier, label]

static func _move_effectiveness(mv: Dictionary, defender: Dictionary, attacker: Dictionary) -> Array:
	if mv.get("typeless", false):
		return [1.0, ""]
	if mv.get("freezeDry", false) and not mv.get("maxMove", false) and "물" in defender["types"]:
		var other_types: Array = defender["types"].filter(func(type): return type != "물")
		var multiplier := 2.0 * TypeChart.mult("얼음", other_types)
		return [multiplier, "strong" if multiplier > 1.0 else ""]
	return effectiveness(str(mv["type"]), defender, attacker)

static func _type_of(mon: Dictionary) -> String:
	return str(mon["types"][0])

## 싱글의 기본 피해, 난수, 자속, 상성. 수비 태세는 앱의 배율을 사용한다.
static func _damage_step(trace: Variant, label: String, factor: float) -> void:
	if trace != null:
		trace.append("%s ×%s" % [label, str(snappedf(factor, 0.01)).trim_suffix(".0")])

static func damage(att: Dictionary, defender: Dictionary, mv: Dictionary, roll: int, s := {}, critical := false, trace: Variant = null) -> int:
	if mv.get("power") == null or (mv.get("sound", false) and defender.get("ability") == "Soundproof" and att.get("ability") != "Mold Breaker"):
		return 0
	var multiplier := float(_move_effectiveness(mv, defender, att)[0])
	if multiplier == 0.0:
		_damage_step(trace, "타입·특성 무효", 0.0)
		return 0
	var special: bool = mv.get("damageClass") == "special"
	var attack_key := str(mv.get("attackStat", "spa" if special else "atk"))
	var defense_key := str(mv.get("defenseStat", "spd" if special else "def"))
	var attack_source := defender if move_name(mv) == "Foul Play" else att
	var attack := int(attack_source["stats"][attack_key]) if defender.get("ability") == "Unaware" else _stat(attack_source, attack_key)
	var defense := int(defender["stats"][defense_key]) if att.get("ability") == "Unaware" or mv.get("ignoreDefenseBoost", false) else _stat(defender, defense_key)
	if critical:
		if int(attack_source.get(attack_key, 0)) < 0:
			attack = int(attack_source["stats"][attack_key])
		if int(defender.get(defense_key, 0)) > 0:
			defense = int(defender["stats"][defense_key])
	if att.get("gmaxTurns", 0) == 0 and not att.get("itemUsed", false) and att.get("item") == ("Choice Specs" if special else "Choice Band"):
		_damage_step(trace, "구애안경" if special else "구애머리띠", 1.5)
		attack = floori(attack * 1.5)
	if not special and att.get("ability") == "Hustle":
		_damage_step(trace, "의욕", 1.5)
		attack = floori(attack * 1.5)
	if special and att.get("ability") == "Hadron Engine" and s.get("terrain") == "일렉트릭필드":
		_damage_step(trace, "하드론엔진", 4.0 / 3.0)
		attack = roundi(attack * (5461.0 / 4096.0))
	if special and att.get("ability") == "Solar Power" and s.get("weather") == "쾌청":
		_damage_step(trace, "선파워", 1.5)
		attack = floori(attack * 1.5)
	if defender.get("ability") == "Thick Fat" and att.get("ability") != "Mold Breaker" and mv["type"] in ["불꽃", "얼음"]:
		_damage_step(trace, "두꺼운지방", 0.5)
		attack = maxi(1, floori(attack * 0.5))
	if att.get("id") == "pikachu" and att.get("item") == "Light Ball" and not att.get("itemUsed", false):
		_damage_step(trace, "전기구슬", 2.0)
		attack *= 2
	if defender.get("canEvolve", false) and defender.get("item") == "Eviolite" and not defender.get("itemUsed", false):
		_damage_step(trace, "진화의휘석", 1.5)
		defense = floori(defense * 1.5)
	var power := int(mv["power"])
	if move_name(mv) == "Solar Beam" and not mv.get("maxMove", false) and s.get("weather", "") in ["비", "모래바람", "눈"]:
		_damage_step(trace, "날씨 · 솔라빔", 0.5)
		power = floori(power * 0.5)
	if mv.get("superEffectiveBoost", false) and multiplier > 1.0:
		_damage_step(trace, "효과가 굉장할 때 위력", 4.0 / 3.0)
		power = roundi(power * (5461.0 / 4096.0))
	if att.get("ability") == "Strong Jaw" and not mv.get("maxMove", false) and (mv.get("bite", false) or move_name(mv) == "Crunch"):
		_damage_step(trace, "옹골찬턱", 1.5)
		power = floori(power * 1.5)
	if att.get("ability") == "Sharpness" and mv.get("slicing", false) and not mv.get("maxMove", false):
		_damage_step(trace, "예리함", 1.5)
		power = floori(power * 1.5)
	if att.get("ability") == "Sand Force" and s.get("weather") == "모래바람" and mv["type"] in ["땅", "바위", "강철"]:
		_damage_step(trace, "모래의힘", 1.3)
		power = floori(power * 1.3)
	if att.get("ability") == "Supreme Overlord" and s.has("sides"):
		var fainted: int = s["sides"][int(att["seat"])]["faints"]
		_damage_step(trace, "총대장", 1.0 + mini(5, fainted) * 0.1)
		power = floori(power * (1.0 + mini(5, fainted) * 0.1))
	if att.get("ability") == "Mega Launcher" and move_name(mv) in ["Dark Pulse", "Aura Sphere", "Terrain Pulse", "Dragon Pulse", "Water Pulse"]:
		_damage_step(trace, "메가런처", 1.5)
		power = floori(power * 1.5)
	if att.get("ability") == "Iron Fist" and move_name(mv) in ["Ice Punch", "Drain Punch", "Bullet Punch", "Mach Punch"]:
		_damage_step(trace, "철주먹", 1.2)
		power = floori(power * 1.2)
	if att.get("ability") == "Technician" and power <= 60 and not mv.get("typeless", false):
		_damage_step(trace, "테크니션", 1.5)
		power = floori(power * 1.5)
	var booster: String = { "Charcoal": "불꽃", "Magnet": "전기", "Sharp Beak": "비행", "Fairy Feather": "페어리", "Mystic Water": "물", "Black Glasses": "악", "Miracle Seed": "풀" }.get(att.get("item", ""), "")
	if booster == mv["type"]:
		_damage_step(trace, "타입 강화 도구", 1.2)
		power = floori(power * 1.2)
	if att.get("ability") == "Tough Claws" and mv.get("contact", false) and not mv.get("maxMove", false):
		_damage_step(trace, "단단한발톱", 1.3)
		power = floori(power * 1.3)
	if mv["type"] == "페어리" and (att.get("ability") == "Fairy Aura" or defender.get("ability") == "Fairy Aura"):
		_damage_step(trace, "페어리오라", 4.0 / 3.0)
		power = floori(power * (4.0 / 3.0))
	var pinch_type: String = { "Blaze": "불꽃", "Overgrow": "풀", "Torrent": "물", "Swarm": "벌레" }.get(att.get("ability", ""), "")
	if pinch_type == mv["type"] and int(att["hp"]) * 3 <= int(att["max"]):
		_damage_step(trace, "위기 특성", 1.5)
		power = floori(power * 1.5)
	if move_name(mv) == "Earthquake" and s.get("terrain") == "그래스필드" and _grounded(defender):
		_damage_step(trace, "그래스필드 · 지진", 0.5)
		power = floori(power * 0.5)
	if _grounded(att) and { "풀": "그래스필드", "전기": "일렉트릭필드", "에스퍼": "사이코필드" }.get(mv["type"], "-") == s.get("terrain", ""):
		_damage_step(trace, str(s["terrain"]), 1.3)
		power = roundi(power * 1.3)
	if special and "바위" in defender["types"] and s.get("weather") == "모래바람":
		_damage_step(trace, "모래바람 · 특수방어", 1.5)
		defense = floori(defense * 1.5)
	if not special and "얼음" in defender["types"] and s.get("weather") == "눈":
		_damage_step(trace, "눈 · 방어", 1.5)
		defense = floori(defense * 1.5)
	var base := floori(floori(22.0 * power * attack / defense) / 50.0) + 2
	if trace != null:
		trace.push_front("위력 %d · %s %d / %s %d · 기본 피해 %d" % [power, "특수공격" if special else "공격", attack, "특수방어" if special else "방어", defense, base])
	var weather: String = s.get("weather", "")
	if (mv["type"] == "불꽃" and weather == "쾌청") or (mv["type"] == "물" and weather == "비"):
		_damage_step(trace, weather, 1.5)
		base = floori(base * 1.5)
	elif (mv["type"] == "불꽃" and weather == "비") or (mv["type"] == "물" and weather == "쾌청"):
		_damage_step(trace, weather, 0.5)
		base = floori(base * 0.5)
	if critical:
		_damage_step(trace, "급소", 1.5)
		base = floori(base * 1.5)
	var result := floori(base * roll / 100.0)
	_damage_step(trace, "난수", roll / 100.0)
	if not mv.get("typeless", false):
		var original: Array = att.get("originalTypes", att["types"])
		var old_stab: bool = mv["type"] in original
		var tera_stab: bool = att.get("terastallized", false) and mv["type"] == att["teraType"]
		if old_stab or tera_stab:
			var stab := 2.0 if old_stab and tera_stab else 1.5
			if att.get("ability") == "Adaptability" and (not att.get("terastallized", false) or tera_stab):
				stab = 2.25 if old_stab and tera_stab else 2.0
			_damage_step(trace, "자속·적응력" if att.get("ability") == "Adaptability" else "자속", stab)
			result = floori(result * stab)
	_damage_step(trace, "타입 상성", multiplier)
	result = floori(result * multiplier)
	if move_name(mv) == "Behemoth Blade" and defender.get("gmaxTurns", 0) > 0:
		_damage_step(trace, "거수참 · 다이맥스 상대", 2.0)
		result *= 2
	if not special and att.get("status") == "화상":
		_damage_step(trace, "화상", 0.5)
		result = floori(result * 0.5)
	if att.get("item") == "Life Orb" and not att.get("itemUsed", false):
		_damage_step(trace, "생명의구슬", 1.3)
		result = floori(result * 1.3)
	if defender.get("ability") == "Multiscale" and defender["hp"] == defender["max"] and att.get("ability") != "Mold Breaker":
		_damage_step(trace, "멀티스케일", 0.5)
		result = floori(result * 0.5)
	if critical and att.get("ability") == "Sniper":
		_damage_step(trace, "스나이퍼", 1.5)
		result = floori(result * 1.5)
	if s.get("terrain") == "미스트필드" and mv["type"] == "드래곤" and _grounded(defender):
		_damage_step(trace, "미스트필드", 0.5)
		result = floori(result * 0.5)
	if not critical and att.get("ability") != "Infiltrator" and s.has("sides"):
		var side: Dictionary = s["sides"][int(defender["seat"])]
		if int(side.get("auroraVeil", 0)) > 0 or int(side.get("lightScreen" if special else "reflect", 0)) > 0:
			_damage_step(trace, "오로라베일" if int(side.get("auroraVeil", 0)) > 0 else ("빛의장막" if special else "리플렉터"), 0.5)
			result = floori(result * 0.5)
	if defender["guard"] and not _is_feint(mv):
		var pierces := _pierces_guard(att, defender, mv)
		var max_chip: bool = mv.get("maxMove", false) and defender.get("guardMove") != "max"
		_damage_step(trace, "방어 관통" if pierces or max_chip else "방어", 0.25 if pierces or max_chip else 0.0)
		return maxi(1, floori(result * 0.25)) if pierces or max_chip else 0
	return maxi(1, result)

static func _critical(s: Dictionary, mon: Dictionary, foe: Dictionary, mv: Dictionary) -> bool:
	if move_name(mv) == "Super Fang" or (foe["ability"] in ["Battle Armor", "Shell Armor"] and mon["ability"] != "Mold Breaker"):
		return false
	var stage := int(mv.get("critRatio", 0)) + int(mon.get("focusEnergy", 0))
	stage += int(mon["ability"] == "Super Luck")
	stage += int(mon["item"] in ["Scope Lens", "Razor Claw"] and not mon["itemUsed"])
	var chance: float = [1.0 / 24.0, 1.0 / 8.0, 0.5, 1.0][clampi(stage, 0, 3)]
	return mv.get("alwaysCrit", false) or _rand(s) < chance

static func _hit_count(s: Dictionary, mon: Dictionary, mv: Dictionary) -> int:
	if mv.get("maxMove", false):
		return 1
	var hits = mv.get("hits", 1)
	if hits is int or hits is float:
		return int(hits)
	if mon["ability"] == "Skill Link":
		return 5
	if mon["item"] == "Loaded Dice" and not mon["itemUsed"]:
		return 4 + int(_rand(s) * 2.0)
	var roll := _rand(s)
	return 2 if roll < 0.35 else (3 if roll < 0.70 else (4 if roll < 0.85 else 5))

static func _pierces_guard(mon: Dictionary, foe: Dictionary, mv: Dictionary) -> bool:
	return mon["ability"] == "Piercing Drill" and mv.get("contact", false) and not mv.get("maxMove", false) and foe.get("guardMove") != "max"

static func _is_feint(mv: Dictionary) -> bool:
	return move_name(mv) == "Feint" and not mv.get("maxMove", false)

static func estimate(att: Dictionary, defender: Dictionary, mv: Dictionary, s := {}) -> float:
	return float(damage(att, defender, mv, 92, s) + damage(att, defender, mv, 93, s)) / 2.0

## 이 자리가 지금 할 수 있는 행동 [{k, id|to, ok, why}]
static func legal(s: Dictionary, seat: int) -> Array:
	var out := []
	if s["over"]:
		return out
	var side: Dictionary = s["sides"][seat]
	var pivot_seat := int(s.get("pivotSeat", -1))
	if pivot_seat >= 0 and seat != pivot_seat:
		return out
	var need_phase := pivot_seat >= 0 or bool(s["sides"][0]["need"]) or bool(s["sides"][1]["need"])
	if not need_phase:
		var mon := active(s, seat)
		if mon.get("recharge", false):
			return [{ "k": "move", "id": "practice_recharge", "ok": true, "why": "" }]
		for id in mon["moves"]:
			var mv := move(mon["set"], str(id))
			var why := ""
			if mv.get("singlesUnavailable", false) and mon["gmaxTurns"] == 0:
				why = "더블 배틀 전용"
			if mon.get("charge", "") != "" and mon["charge"] != id:
				why = "충전 중인 기술"
			if id == "Fake Out" and not mon["fresh"] and mon["gmaxTurns"] == 0:
				why = "등장한 첫 턴에만 가능"
			if mon["choiceMove"] != "" and mon["choiceMove"] != id and int(mon["gmaxTurns"]) == 0:
				why = "구애 도구로 기술 고정"
			if int(mon["pp"].get(id, 0)) == 0 and mon.get("charge") != id:
				why = "PP 소진"
			if mon.get("taunt", 0) > 0 and mv.get("power") == null:
				why = "도발 상태"
			if int(mon.get("disableTurns", 0)) > 0 and mon.get("disabledMove") == id and mon["gmaxTurns"] == 0:
				why = "저주받은바디로 봉쇄"
			if mon.get("encoreTurns", 0) > 0 and mon.get("encoreMove") != id:
				why = "앙코르로 기술 고정"
			if id == "Double Shock" and mon.get("lostElectric", false):
				why = "전기 타입 필요"
			if id == "Revival Blessing" and why == "":
				for target in side["mons"].size():
					if int(side["mons"][target]["hp"]) <= 0:
						out.append({ "k": "move", "id": str(id), "target": target, "ok": true, "why": "" })
				if out.any(func(action): return action["id"] == id):
					continue
				why = "기절한 아군 없음"
			out.append({ "k": "move", "id": str(id), "ok": why == "", "why": why })
		if not out.any(func(a): return a["ok"]):
			out.append({ "k": "move", "id": "practice_struggle", "ok": true, "why": "" })
	if (not need_phase and active(s, seat).get("charge", "") != "") or (need_phase and pivot_seat < 0 and not side["need"]):
		return out
	var mon := active(s, seat)
	var trapped: bool = "고스트" not in mon["types"] and (mon.get("trapped", false) or int(mon.get("bindTurns", 0)) > 0 or (active(s, 1 - seat)["ability"] == "Shadow Tag" and mon["ability"] != "Shadow Tag"))
	for i in side["mons"].size():
		if i != int(side["active"]) and int(side["mons"][i]["hp"]) > 0 and (need_phase or not trapped):
			out.append({ "k": "swap", "to": i, "ok": true, "why": "" })
	return out

static func waiting_for(s: Dictionary, seat: int) -> bool:
	if s["over"]:
		return false
	var pivot_seat := int(s.get("pivotSeat", -1))
	if pivot_seat >= 0:
		return seat == pivot_seat
	var side: Dictionary = s["sides"][seat]
	var need_phase := bool(s["sides"][0]["need"]) or bool(s["sides"][1]["need"])
	if need_phase:
		return bool(side["need"]) and side["choice"] == null
	return side["choice"] == null

## 행동을 받는다. 필요한 선택이 모두 모이면 처리하고 사건 목록을 돌려준다 (아니면 빈 배열).
static func submit(s: Dictionary, seat: int, action: Dictionary) -> Array:
	if not waiting_for(s, seat):
		return []
	var ok := false
	for a in legal(s, seat):
		if a["ok"] and a["k"] == action.get("k") and str(a.get("id", "")) == str(action.get("id", "")) and int(a.get("to", -1)) == int(action.get("to", -1)) and int(a.get("target", -1)) == int(action.get("target", -1)):
			ok = true
	if not ok:
		return []
	var gimmick := str(action.get("gimmick", ""))
	if gimmick != "" and (action["k"] != "move" or gimmick not in _gimmicks(s, seat)):
		return []
	if int(s.get("pivotSeat", -1)) == seat:
		var events := []
		s.erase("pivotSeat")
		var pending: Array = s["pendingMoves"]
		s["pendingMoves"] = pending.filter(func(entry): return int(entry["seat"]) != seat)
		_swap(s, seat, int(action["to"]), events)
		active(s, seat)["switchedThisTurn"] = true
		_faints(s, events)
		_continue_turn(s, events)
		return events
	s["sides"][seat]["choice"] = action
	if waiting_for(s, 0) or waiting_for(s, 1):
		return []
	var need_phase := bool(s["sides"][0]["need"]) or bool(s["sides"][1]["need"])
	return _resolve_need(s) if need_phase else _resolve_turn(s)

static func _swap(s: Dictionary, seat: int, to: int, ev: Array) -> void:
	var side: Dictionary = s["sides"][seat]
	var old: Dictionary = side["mons"][int(side["active"])]
	for k in Data.BATTLE_RANKS:
		old[k] = 0
	old.erase("substitute")
	old.erase("focusEnergy")
	old.erase("toxicStage")
	old["stageHistory"].clear()
	if int(old["gmaxTurns"]) > 0:
		_end_gmax(old, seat, ev)
	if old["ability"] == "Stance Change":
		_set_form(old, "base")
	old["slow"] = 0
	old["choiceMove"] = ""
	if old["itemUsed"]:
		old["lostItemBeforeSwitch"] = true
	for flag in ["trapped", "bindTurns", "leechSeed", "cursed", "recharge", "quickGuard", "destinyBond", "taunt", "encoreTurns", "encoreMove", "lastMove", "disableTurns", "disabledMove"]:
		old.erase(flag)
	if old.has("lostElectric"):
		old.erase("lostElectric")
		old["types"] = [old["teraType"]] if old.get("terastallized", false) else Data.types(old["set"], old["id"], old["form"])
	old.erase("charge")
	old.erase("lastDirectHit")
	old.erase("throatChop")
	old.erase("confusion")
	if old["ability"] == "Regenerator":
		old["hp"] = mini(int(old["max"]), int(old["hp"]) + floori(float(old["max"]) / 3.0))
	if old.get("tracedAbility", false):
		old.erase("tracedAbility")
		old["ability"] = "Trace"
	old["guard"] = false
	old["guardChain"] = 0
	old["acted"] = false
	old["flinch"] = false
	side["active"] = to
	side["mons"][to]["seen"] = true
	side["mons"][to]["fresh"] = true
	ev.append({ "e": "swap", "seat": seat, "to": to, "id": side["mons"][to]["id"] })
	_enter(s, seat, ev)

static func _resolve_need(s: Dictionary) -> Array:
	var ev := []
	for seat in 2:
		var side: Dictionary = s["sides"][seat]
		if side["need"]:
			_swap(s, seat, int(side["choice"]["to"]), ev)
			side["need"] = false
		side["choice"] = null
	_faints(s, ev)
	_check_over(s, ev)
	return ev

static func _resolve_turn(s: Dictionary) -> Array:
	var ev := [{ "e": "turn", "n": int(s["turn"]) }]
	# 순서: 교체(우선도 9) → 기술 우선도 → 스피드 → 무작위
	var order := []
	var switches := []
	for seat in 2:
		var selected: Dictionary = s["sides"][seat]["choice"]
		if selected["k"] == "swap":
			switches.append({ "seat": seat, "to": int(selected["to"]), "speed": _speed(s, seat), "tie": _rand(s) })
	switches.sort_custom(func(a, b): return a["speed"] > b["speed"] if a["speed"] != b["speed"] else a["tie"] > b["tie"])
	for entry in switches:
		_swap(s, int(entry["seat"]), int(entry["to"]), ev)
		active(s, int(entry["seat"]))["switchedThisTurn"] = true
	for seat in 2:
		var option: Dictionary = s["sides"][seat]["choice"]
		if not str(option.get("gimmick", "")).is_empty():
			_transform(s, seat, option["gimmick"], ev)
	for seat in 2:
		var c: Dictionary = s["sides"][seat]["choice"]
		if c["k"] != "move":
			continue
		var mon := active(s, seat)
		var mv := _effective_move(s, mon, str(c["id"]))
		var pri := _move_priority(mon, mv)
		var speed := _speed(s, seat)
		order.append({ "seat": seat, "pri": pri, "spd": -speed if s["trickRoom"] > 0 else speed, "tie": _rand(s),
			"name": Data.display_name(mon["set"], mon["id"], mon["form"]), "speed": speed, "basePriority": int(mv.get("priority", 0)) })
	order.sort_custom(func(a, b):
		if a["pri"] != b["pri"]: return a["pri"] > b["pri"]
		if a["spd"] != b["spd"]: return a["spd"] > b["spd"]
		return a["tie"] > b["tie"])
	if not order.is_empty():
		var reason := "교체 후 남은 기술" if not switches.is_empty() else "기술 선택"
		if order.size() == 2:
			if order[0]["pri"] != order[1]["pri"]:
				reason = "우선도가 높은 기술부터 행동"
			elif order[0]["speed"] == order[1]["speed"]:
				reason = "우선도와 스피드가 같아 무작위로 결정"
			else:
				reason = "트릭룸 · 느린 쪽이 먼저 행동" if s["trickRoom"] > 0 else "스피드가 빠른 쪽이 먼저 행동"
		var details: Array = order.map(func(action):
			var row: Dictionary = action.duplicate()
			row.erase("tie")
			row.erase("spd")
			return row)
		s["turnOrderLog"] = {"e": "order", "actions": details, "reason": reason, "room": s["trickRoom"]}
	s["pendingMoves"] = order
	_continue_turn(s, ev)
	return ev

static func _continue_turn(s: Dictionary, ev: Array) -> void:
	var pending: Array = s["pendingMoves"]
	while not pending.is_empty():
		var entry: Dictionary = pending.pop_front()
		var seat: int = entry["seat"]
		var mon := active(s, seat)
		var choice: Dictionary = s["sides"][seat]["choice"]
		if int(mon["hp"]) > 0:
			if mon.get("flinch", false):
				mon["lastFailed"] = true
				ev.append({"e": "status", "seat": seat, "what": "풀죽어서 움직이지 못했다"})
			else:
				_use(s, seat, str(choice["id"]), ev, int(choice.get("target", -1)), int(entry["pri"]))
		mon["acted"] = true
		var pivot_seat := int(s.get("pivotSeat", -1))
		if pivot_seat >= 0:
			var foe_mons: Array = s["sides"][1 - pivot_seat]["mons"]
			if int(active(s, pivot_seat)["hp"]) > 0 and foe_mons.any(func(foe): return int(foe["hp"]) > 0):
				ev.append({"e": "need", "seat": pivot_seat, "pivot": true})
				return
			s.erase("pivotSeat")
	s.erase("pendingMoves")
	if s.has("turnOrderLog"):
		ev.append(s["turnOrderLog"])
		s.erase("turnOrderLog")
	_finish_turn(s, ev)

static func _finish_turn(s: Dictionary, ev: Array) -> void:
	var r := rules()
	# 턴 끝: 그을음 피해와 지속 시간
	for seat in 2:
		var mon := active(s, seat)
		if int(mon["hp"]) > 0 and int(mon["dot"]) > 0:
			var d := maxi(1, int(float(mon["max"]) * float(r["dotPct"]) / 100.0))
			mon["hp"] = maxi(0, int(mon["hp"]) - d)
			ev.append({ "e": "dmg", "seat": seat, "amount": d, "hp": mon["hp"], "eff": "", "src": "dot" })
			mon["dot"] = int(mon["dot"]) - 1
		if int(mon["slow"]) > 0:
			mon["slow"] = int(mon["slow"]) - 1
	var residual_order := [0, 1] if _speed(s, 0) >= _speed(s, 1) else [1, 0]
	_end_turn_for(s, residual_order, ev)
	for seat in 2:
		var mon := active(s, seat)
		mon.erase("switchedThisTurn")
		for timer in ["taunt", "encoreTurns", "disableTurns"]:
			if int(mon.get(timer, 0)) > 0:
				mon[timer] -= 1
		mon["guardChain"] = int(mon["guardChain"]) + 1 if mon["guard"] else 0
		mon["guard"] = false
		var side: Dictionary = s["sides"][seat]
		side["choice"] = null
	for key in ["weather", "terrain"]:
		if int(s[key + "Turns"]) > 0:
			s[key + "Turns"] -= 1
			if s[key + "Turns"] == 0:
				s[key] = ""
	if int(s["trickRoom"]) > 0:
		s["trickRoom"] -= 1
		if int(s["trickRoom"]) == 0:
			s["effectSources"].erase("trickRoom")
			ev.append({"e": "field", "what": "트릭룸 종료", "key": "trickRoom", "turns": 0})
	_faints(s, ev)
	_check_over(s, ev)
	if not s["over"]:
		s["turn"] = int(s["turn"]) + 1
		if int(s["turn"]) > int(r["turnLimit"]):
			var ratio := [0.0, 0.0]
			for seat in 2:
				for m in s["sides"][seat]["mons"]:
					ratio[seat] += float(m["hp"]) / float(m["max"])
			s["over"] = true
			s["winner"] = -1 if is_equal_approx(ratio[0], ratio[1]) else (0 if ratio[0] > ratio[1] else 1)
			ev.append({ "e": "over", "winner": s["winner"], "why": "limit" })

static func _heal(mon: Dictionary, seat: int, amount: int, ev: Array) -> void:
	amount = mini(amount, int(mon["max"]) - int(mon["hp"]))
	if amount > 0 and mon["hp"] > 0:
		mon["hp"] += amount
		ev.append({ "e": "heal", "seat": seat, "hp": mon["hp"], "amount": amount })

static func _end_turn(s: Dictionary, seat: int, ev: Array) -> void:
	_end_turn_for(s, [seat], ev)

static func _end_turn_for(s: Dictionary, seats: Array, ev: Array) -> void:
	for phase in ["weather", "terrain", "items", "seed", "status", "abilities"]:
		for seat: int in seats:
			_residual(s, seat, ev, phase)
	for seat: int in seats:
		_tick_side(s, seat, ev)

static func _residual(s: Dictionary, seat: int, ev: Array, phase: String) -> void:
	var mon := active(s, seat)
	if int(mon["hp"]) <= 0:
		return
	var sixteenth := maxi(1, floori(float(mon["max"]) / 16.0))
	match phase:
		"weather":
			if mon["ability"] == "Solar Power" and s["weather"] == "쾌청":
				_chip_damage(mon, seat, maxi(1, floori(float(mon["max"]) / 8.0)), ev, "weather")
			if s["weather"] == "모래바람" and not mon["types"].any(func(t): return t in ["바위", "땅", "강철"]) and mon["ability"] not in ["Sand Rush", "Sand Force"]:
				_chip_damage(mon, seat, sixteenth, ev, "weather")
		"terrain":
			if s["terrain"] == "그래스필드" and _grounded(mon):
				_heal(mon, seat, sixteenth, ev)
		"items":
			if mon["item"] == "Leftovers" and not mon["itemUsed"]:
				_heal(mon, seat, sixteenth, ev)
		"seed":
			if mon.get("leechSeed", false):
				var amount := mini(int(mon["hp"]), maxi(1, floori(float(mon["max"]) / 8.0)))
				_chip_damage(mon, seat, amount, ev, "seed")
				_heal(active(s, 1 - seat), 1 - seat, amount, ev)
		"status":
			if int(mon.get("bindTurns", 0)) > 0:
				mon["bindTurns"] -= 1
				_chip_damage(mon, seat, maxi(1, floori(float(mon["stats"]["hp"]) / 8.0)), ev, "거다이백화")
			if mon.get("cursed", false):
				_chip_damage(mon, seat, maxi(1, floori(float(mon["max"]) / 4.0)), ev, "저주")
			if mon["status"] in ["화상", "독"]:
				_chip_damage(mon, seat, maxi(1, floori(float(mon["max"]) / (16.0 if mon["status"] == "화상" else 8.0))), ev, "status")
			if mon["status"] == "맹독":
				mon["toxicStage"] = mini(15, int(mon.get("toxicStage", 0)) + 1)
				_chip_damage(mon, seat, sixteenth * int(mon["toxicStage"]), ev, "맹독")
		"abilities":
			if mon["ability"] == "Speed Boost" and not mon.get("switchedThisTurn", false):
				_stage(mon, seat, "spe", 1, ev, _source(mon, "abilities", "Speed Boost"))
			if mon["ability"] == "Moody":
				var up: String = Data.RANK_STATS[int(_rand(s) * Data.RANK_STATS.size())]
				var down: Array = Data.RANK_STATS.filter(func(k): return k != up)
				var source := _source(mon, "abilities", "Moody")
				_stage(mon, seat, up, 2, ev, source)
				_stage(mon, seat, down[int(_rand(s) * down.size())], -1, ev, source)

static func _tick_side(s: Dictionary, seat: int, ev: Array) -> void:
	var mon := active(s, seat)
	var side: Dictionary = s["sides"][seat]
	for key in SCREENS:
		if int(side.get(key, 0)) > 0:
			side[key] -= 1
			if side[key] == 0:
				_clear_side(side, [key])
				ev.append({"e": "field", "seat": seat, "what": SCREENS[key] + " 종료"})
	side["tailwind"] = maxi(0, int(side["tailwind"]) - 1)
	if int(side["gmaxResidualTurns"]) > 0:
		if side["gmaxResidual"] not in mon["types"]:
			_chip_damage(mon, seat, maxi(1, floori(float(mon["max"]) / 6.0)), ev, "거다이맥스")
		side["gmaxResidualTurns"] -= 1
	if int(mon["gmaxTurns"]) > 0:
		mon["gmaxTurns"] -= 1
		if mon["gmaxTurns"] == 0:
			_end_gmax(mon, seat, ev)
	if mon.get("throatChop", 0) > 0:
		mon["throatChop"] -= 1
	if mon.get("acted", false):
		mon["fresh"] = false
	mon["acted"] = false
	mon["flinch"] = false
	mon["quickGuard"] = false

static func _chip_damage(mon: Dictionary, seat: int, amount: int, ev: Array, source: String) -> void:
	if mon["hp"] > 0:
		mon["hp"] = maxi(0, int(mon["hp"]) - amount)
		ev.append({ "e": "dmg", "seat": seat, "amount": amount, "hp": mon["hp"], "eff": "", "src": source })

static func _effective_move(s: Dictionary, mon: Dictionary, id: String) -> Dictionary:
	var mv := move(mon["set"], id).duplicate()
	if id == "Multi-Attack":
		var memory_type := _memory_type(mon)
		if memory_type != "":
			mv["type"] = memory_type
	if mon["ability"] in ["Pixilate", "Aerilate", "Refrigerate", "Dragonize"] and mv.get("power") != null and mv["type"] == "노말" and not mv.get("typeless", false):
		mv["type"] = { "Pixilate": "페어리", "Aerilate": "비행", "Refrigerate": "얼음", "Dragonize": "드래곤" }[mon["ability"]]
		mv["power"] = floori(int(mv["power"]) * 1.2)
	if id == "Last Respects":
		var side: Dictionary = s["sides"][int(mon["seat"])]
		mv["power"] = 50 + 50 * mini(100, int(side["faints"]))
	if id == "Stomping Tantrum" and mon.get("lastFailed", false):
		mv["power"] = 150
	if id == "Acrobatics" and (mon["item"] == "" or mon["itemUsed"]):
		mv["power"] = 110
	if id == "Expanding Force" and s.get("terrain") == "사이코필드" and _grounded(mon):
		mv["power"] = floori(int(mv["power"]) * 1.5)
	if id == "Terrain Pulse" and _grounded(mon):
		var terrain_type: String = {"그래스필드": "풀", "사이코필드": "에스퍼", "일렉트릭필드": "전기", "미스트필드": "페어리"}.get(s.get("terrain", ""), "")
		if terrain_type != "":
			mv["type"] = terrain_type
			mv["power"] = int(mv["power"]) * 2
	if id == "Weather Ball" and s.get("weather", "") != "":
		mv["power"] = 100
		mv["type"] = { "쾌청": "불꽃", "비": "물", "모래바람": "바위", "눈": "얼음" }.get(s["weather"], "노말")
	if id == "Tera Blast" and mon.get("terastallized", false):
		mv["type"] = mon["teraType"]
		mv["damageClass"] = "physical" if _stat(mon, "atk") > _stat(mon, "spa") else "special"
	if int(mon["gmaxTurns"]) > 0 and id in mon["moves"]:
		mv["maxMove"] = true
		for key in ["attackStat", "defenseStat", "critRatio", "superEffectiveBoost"]:
			mv.erase(key)
		mv["accuracy"] = 100
		if mv.get("power") == null:
			mv["ko"] = "다이월"
			mv["desc"] = "이번 턴 공격 기술과 다이맥스 기술을 막습니다."
			mv["priority"] = 4
			mv["effects"] = [{ "kind": "guard" }]
		else:
			mv["ko"] = "다이맥스 " + str(mv["type"])
			mv["priority"] = 0
			mv["contact"] = false
			mv["sound"] = false
			mv["ko"] = {"비행": "다이제트", "바위": "다이록", "땅": "다이어스"}.get(mv["type"], mv["ko"])
			var power := int(mv["power"])
			mv["power"] = _max_power(power, mv["type"])
			var weather: String = { "불꽃": "쾌청", "물": "비", "바위": "모래바람", "얼음": "눈" }.get(mv["type"], "")
			var terrain: String = { "풀": "그래스필드", "전기": "일렉트릭필드", "에스퍼": "사이코필드", "페어리": "미스트필드" }.get(mv["type"], "")
			var raised: String = { "격투": "atk", "강철": "def", "독": "spa", "땅": "spd", "비행": "spe" }.get(mv["type"], "")
			var lowered: String = { "드래곤": "atk", "고스트": "def", "벌레": "spa", "악": "spd", "노말": "spe" }.get(mv["type"], "")
			if weather != "":
				mv["effects"] = [{ "kind": "weather", "value": weather }]
			elif terrain != "":
				mv["effects"] = [{ "kind": "terrain", "value": terrain }]
			elif raised != "":
				mv["effects"] = [{ "kind": "buff", "stat": raised, "stages": 1 }]
			elif lowered != "":
				mv["effects"] = [{ "kind": "debuff", "stat": lowered, "stages": 1 }]
			else:
				mv["effects"] = []
			if [mon["id"], mv["type"]] in [["charizard", "불꽃"], ["venusaur", "풀"], ["gengar", "고스트"], ["rillaboom", "풀"]]:
				mv["ko"] = { "charizard": "거다이옥염", "venusaur": "거다이편달", "gengar": "거다이환영", "rillaboom": "거다이난타" }[mon["id"]]
				if mon["id"] in ["charizard", "venusaur"]:
					mv["effects"] = [{ "kind": "gmaxResidual", "type": mv["type"] }]
				if mon["id"] == "gengar":
					mv["effects"] = [{ "kind": "trap" }]
				if mon["id"] == "rillaboom":
					mv["power"] = 160
					mv["effects"] = []
			if mon["form"] == "gmax":
				if mon["id"] == "centiskorch" and mv["type"] == "불꽃":
					mv["ko"] = "거다이백화"
					mv["effects"] = [{"kind": "gmaxBind"}]
				elif mon["id"] == "duraludon" and mv["type"] == "드래곤":
					mv["ko"] = "거다이감쇠"
					mv["effects"] = [{"kind": "gmaxDepletion"}]
			if mon["id"] == "lapras" and mon["form"] == "gmax" and mv["type"] == "얼음":
				mv["ko"] = "거다이선율"
				mv["effects"] = [{"kind": "screen", "key": "auroraVeil", "ignoreWeather": true}]
			mv["desc"] = "변신 위력 %d." % int(mv["power"])
	return mv

static func _move_priority(mon: Dictionary, mv: Dictionary) -> int:
	var priority := int(mv.get("priority", 0))
	if mon["ability"] == "Prankster" and mv.get("power") == null and not mv.get("maxMove", false):
		priority += 1
	if mon["ability"] == "Gale Wings" and mv["type"] == "비행" and mon["hp"] == mon["max"]:
		priority += 1
	return priority

static func _use(s: Dictionary, seat: int, move_id: String, ev: Array, target := -1, queued_priority = null) -> void:
	var side: Dictionary = s["sides"][seat]
	var foe_seat := 1 - seat
	var foe_side: Dictionary = s["sides"][foe_seat]
	var mon := active(s, seat)
	var foe := active(s, foe_seat)
	var bonded: bool = mon.get("destinyBond", false)
	mon.erase("destinyBond")
	if mon.get("recharge", false):
		mon["recharge"] = false
		ev.append({ "e": "status", "seat": seat, "what": "반동으로 쉬었다" })
		return
	var mv := _effective_move(s, mon, move_id)
	mon["lastFailed"] = true
	if mon.get("throatChop", 0) > 0 and mv.get("sound", false):
		ev.append({ "e": "status", "seat": seat, "what": "소리 기술을 사용할 수 없다" })
		return
	if mon["ability"] == "Stance Change" and (move_id == "King's Shield" or mv.get("power") != null):
		var form := "base" if move_id == "King's Shield" else "blade"
		if form != mon["form"]:
			_set_form(mon, form)
			ev.append({ "e": "transform", "seat": seat, "mon": mon.duplicate(true), "what": "배틀스위치" })
	if mon["sleep"] > 0:
		mon["sleep"] -= 1
		if int(mon["sleep"]) > 0:
			ev.append({ "e": "status", "seat": seat, "what": "잠들어 있다" })
			return
		ev.append({ "e": "status", "seat": seat, "what": "잠에서 깼다" })
	if mon.get("confusion", 0) > 0:
		mon["confusion"] -= 1
		if _rand(s) < 1.0 / 3.0:
			_chip_damage(mon, seat, floori(22.0 * 40 * _stat(mon, "atk") / _stat(mon, "def") / 50.0) + 2, ev, "혼란")
			return
	if mon["status"] == "얼음":
		mon["freezeTurns"] = int(mon.get("freezeTurns", 0)) + 1
		if mon["freezeTurns"] < 3 and _rand(s) >= 0.25:
			ev.append({ "e": "status", "seat": seat, "what": "얼어서 움직이지 못했다" })
			return
		mon["status"] = ""
		mon.erase("freezeTurns")
	if mon["status"] == "마비" and _rand(s) < 0.125:
		ev.append({ "e": "status", "seat": seat, "what": "마비로 움직이지 못했다" })
		return
	if move_id in mon["moves"] and mon["item"] in ["Choice Scarf", "Choice Specs", "Choice Band"] and not mon["itemUsed"] and not mv.get("maxMove", false):
		mon["choiceMove"] = move_id
	if int(mon.get("disableTurns", 0)) > 0 and mon.get("disabledMove") == move_id and not mv.get("maxMove", false):
		ev.append({ "e": "status", "seat": seat, "what": "기술이 봉쇄되었다" })
		return
	mon["lastMove"] = move_id
	var charged: bool = mon.get("charge") == move_id
	if not charged and move_id in mon["pp"]:
		var pressure: bool = foe["ability"] == "Pressure" and mv.get("target", "") in ["normal", "any", "allAdjacentFoes", "allAdjacent", "foeSide", "all"]
		mon["pp"][move_id] = maxi(0, int(mon["pp"][move_id]) - (2 if pressure else 1))
	mon.erase("charge")
	ev.append({ "e": "use", "seat": seat, "move": move_id, "name": mv["ko"] })
	var move_source := "%s의 기술 %s" % [Data.display_name(mon["set"], mon["id"], mon["form"]), mv["ko"]]
	if mon.get("taunt", 0) > 0 and mv.get("power") == null and not mv.get("maxMove", false):
		ev.append({ "e": "status", "seat": seat, "what": "도발로 변화 기술을 쓸 수 없다" })
		return
	if not mv.get("maxMove", false) and not charged and move_id in ["Solar Beam", "Electro Shot", "Geomancy"]:
		if move_id == "Electro Shot":
			_stage(mon, seat, "spa", 1, ev, move_source)
		var weather_skip: bool = (move_id == "Solar Beam" and s["weather"] == "쾌청") or (move_id == "Electro Shot" and s["weather"] == "비")
		if not weather_skip:
			if mon["item"] == "Power Herb" and not mon["itemUsed"]:
				mon["itemUsed"] = true
				ev.append({"e": "status", "seat": seat, "what": "파워풀허브로 충전을 끝냈다"})
			else:
				mon["charge"] = move_id
				ev.append({ "e": "status", "seat": seat, "what": "힘을 모으고 있다" })
				return
	var accuracy := float(mv.get("accuracy", 100))
	if move_id in ["Thunder", "Hurricane"] and s["weather"] == "쾌청":
		accuracy = 50
	var aim := clampi(int(mon["accuracy"]) - (0 if mv.get("ignoreEvasion", false) else int(foe["evasion"])), -6, 6)
	if str(mv.get("target", "")) in ["normal", "any", "allAdjacentFoes", "allAdjacent"] and not mv.get("maxMove", false) and not mv.get("alwaysHit", false):
		accuracy *= float(3 + maxi(0, aim)) / float(3 - mini(0, aim))
	if mon["ability"] == "Compound Eyes":
		accuracy *= 1.3
	if mon["ability"] == "Hustle" and mv.get("damageClass") == "physical":
		accuracy *= 0.8
	if move_id in ["Thunder", "Hurricane"] and s["weather"] == "비":
		accuracy = 100
	if mon["ability"] != "No Guard" and foe["ability"] != "No Guard" and not mv.get("alwaysHit", false) and not mv.get("maxMove", false) and _rand(s) * 100.0 >= accuracy:
		ev.append({ "e": "status", "seat": seat, "what": "기술이 빗나갔다" })
		return
	var priority := _move_priority(mon, mv) if queued_priority == null else int(queued_priority)
	var targets_foe: bool = mv.get("target", "") in ["normal", "any", "allAdjacentFoes", "allAdjacent"]
	var armor_tail: bool = foe["ability"] == "Armor Tail" and mon["ability"] != "Mold Breaker"
	var feint := _is_feint(mv)
	var quick_guard: bool = foe.get("quickGuard", false) and not feint
	if priority > 0 and targets_foe and (armor_tail or quick_guard or (s["terrain"] == "사이코필드" and _grounded(foe))):
		ev.append({ "e": "status", "seat": foe_seat, "what": "우선도 기술을 막았다" })
		return
	if mv.get("power") == null and targets_foe and foe["ability"] == "Good as Gold" and mon["ability"] != "Mold Breaker":
		ev.append({ "e": "status", "seat": foe_seat, "what": "황금몸으로 변화 기술을 막았다" })
		return
	if move_id == "Thunder Wave" and foe["ability"] == "Magic Bounce":
		_apply_status(mon, seat, "마비", ev, s)
		return
	if feint:
		foe["quickGuard"] = false
		if foe.get("guardMove") != "max":
			foe["guard"] = false
	if move_id == "Sucker Punch" and not mv.get("maxMove", false):
		var option = foe_side["choice"]
		if option == null or option.get("k") != "move" or foe.get("acted", false) or foe.get("switchedThisTurn", false) or _effective_move(s, foe, str(option.get("id", ""))).get("power") == null:
			ev.append({ "e": "status", "seat": seat, "what": "기습이 실패했다" })
			return
	if move_id == "Poltergeist" and (foe["item"] == "" or foe["itemUsed"]):
		ev.append({ "e": "status", "seat": seat, "what": "상대가 지닌 도구가 없다" })
		return
	if mon["ability"] == "Prankster" and mv.get("power") == null and mv.get("target", "") == "normal" and "악" in foe["types"]:
		ev.append({ "e": "status", "seat": foe_seat, "what": "효과가 없다" })
		return
	if move_id in ["Sleep Powder", "Rage Powder"] and "풀" in foe["types"]:
		ev.append({ "e": "status", "seat": foe_seat, "what": "가루 기술이 통하지 않는다" })
		return
	if foe["guard"] and not feint and not _pierces_guard(mon, foe, mv) and not mv.get("maxMove", false) and (mv.get("power") != null or (mv.get("target", "") == "normal" and foe.get("guardMove") != "King's Shield" and move_id != "Curse")):
		if mv.get("contact", false) and foe.get("guardMove") == "King's Shield":
			_stage(mon, seat, "atk", -1, ev, "%s의 기술 킹실드" % Data.display_name(foe["set"], foe["id"], foe["form"]), true)
		if mv.get("contact", false) and foe.get("guardMove") == "Spiky Shield":
			_chip_damage(mon, seat, maxi(1, floori(float(mon["max"]) / 8.0)), ev, "반동")
		ev.append({ "e": "status", "seat": foe_seat, "what": "방어했다" })
		return
	if targets_foe and mon["ability"] != "Mold Breaker" and foe["hp"] > 0:
		if foe["ability"] == "Lightning Rod" and mv["type"] == "전기":
			_stage(foe, foe_seat, "spa", 1, ev, _source(foe, "abilities", "Lightning Rod"))
			return
		if (foe["ability"] == "Volt Absorb" and mv["type"] == "전기") or (foe["ability"] == "Water Absorb" and mv["type"] == "물"):
			ev.append({"e": "status", "seat": foe_seat, "what": _source(foe, "abilities", foe["ability"]) + "로 기술을 흡수했다"})
			_heal(foe, foe_seat, maxi(1, floori(float(foe["stats"]["hp"]) / 4.0)), ev)
			return
		if foe["ability"] == "Soundproof" and mv.get("sound", false):
			ev.append({ "e": "status", "seat": foe_seat, "what": "방음으로 소리 기술을 막았다" })
			return
	if move_id == "Thunder Wave" and float(effectiveness("전기", foe, mon)[0]) == 0.0:
		return
	var retaliate: bool = mv.get("retaliate", false) and not mv.get("maxMove", false)
	var reflected := 0
	if retaliate:
		var received: Dictionary = mon.get("lastDirectHit", {})
		if int(received.get("turn", -1)) == int(s["turn"]) and received.get("category") == mv["damageClass"]:
			reflected = 2 * int(received["damage"])
		if reflected <= 0:
			ev.append({"e": "status", "seat": seat, "what": "되돌려줄 피해가 없었다"})
			return
	if move_id == "Parting Shot" and not mv.get("maxMove", false):
		_parting_shot(s, seat, move_source, ev)
		return
	var dealt := 0
	var landed_on_foe := false
	var connected := false
	var decoy_blocks: bool = int(foe.get("substitute", 0)) > 0 and not mv.get("sound", false) and mon["ability"] != "Infiltrator"
	if decoy_blocks and targets_foe and mv.get("power") == null and move_id not in ["Defog", "Curse"]:
		ev.append({"e": "status", "seat": foe_seat, "what": "대타가 기술을 막았다"})
		return
	if mv.get("power") != null and int(foe["hp"]) > 0:
		var eff := _move_effectiveness(mv, foe, mon)
		if move_id in ["Brick Break", "Psychic Fangs"] and not mv.get("maxMove", false) and float(eff[0]) > 0.0:
			_clear_side(foe_side, SCREENS.keys())
		var initial_power := int(mv["power"])
		mv = _power_for_order(mv, not foe.get("acted", false) or foe.get("switchedThisTurn", false))
		var doubled := int(mv["power"]) != initial_power
		var weight := float(Data.form(foe["set"], foe["id"], foe["form"]).get("weightKg", 0))
		if move_id in ["Grass Knot", "Low Kick", "Heavy Slam"] and not mv.get("maxMove", false) and foe["gmaxTurns"] > 0:
			ev.append({ "e": "status", "seat": foe_seat, "what": "거다이맥스 상대에게 통하지 않는다" })
			return
		if move_id in ["Grass Knot", "Low Kick"] and not mv.get("maxMove", false):
			mv["power"] = 120 if weight >= 200 else (100 if weight >= 100 else (80 if weight >= 50 else (60 if weight >= 25 else (40 if weight >= 10 else 20))))
		if move_id == "Heavy Slam" and not mv.get("maxMove", false):
			var ratio := float(Data.form(mon["set"], mon["id"], mon["form"]).get("weightKg", 0)) / maxf(0.1, weight)
			mv["power"] = 120 if ratio >= 5 else (100 if ratio >= 4 else (80 if ratio >= 3 else (60 if ratio >= 2 else 40)))
		if move_id == "Knock Off" and foe["item"] != "" and not foe["itemUsed"] and foe["mega"] == "" and _memory_type(foe) == "" and not (foe["id"] == "zacian" and foe["item"] == "Rusted Sword"):
			mv["power"] = floori(int(mv["power"]) * 1.5)
		var hits := _hit_count(s, mon, mv)
		for hit_index in hits:
			if int(mon["hp"]) <= 0 or int(foe["hp"]) <= 0:
				break
			var critical := not retaliate and _critical(s, mon, foe, mv)
			var trace: Array = []
			if doubled:
				_damage_step(trace, "선공·교체 상대 위력", 2.0)
			var hit := 0
			if retaliate:
				hit = reflected if float(eff[0]) > 0.0 else 0
				trace.append("받은 피해 %d ×2%s" % [reflected / 2, " · 타입 무효" if hit == 0 else ""])
			else:
				hit = damage(mon, foe, mv, 85 + int(_rand(s) * 16.0), s, critical, trace)
			connected = connected or hit > 0
			if move_id == "Super Fang" and int(hit) > 0:
				hit = maxi(1, floori(float(foe["hp"]) / 2.0))
				trace = ["상대의 현재 HP %d ×0.5" % int(foe["hp"])]
			if hit > 0 and decoy_blocks and int(foe.get("substitute", 0)) > 0:
				var absorbed := mini(hit, int(foe["substitute"]))
				foe["substitute"] -= absorbed
				dealt += absorbed
				ev.append({"e": "substitute", "seat": foe_seat, "hp": foe["substitute"], "what": "파괴" if foe["substitute"] == 0 else "피격", "amount": absorbed, "trace": trace})
				continue
			if hit > 0 and foe["form"] == "base" and mon["ability"] != "Mold Breaker":
				if foe["id"] == "mimikyu" and foe["ability"] == "Disguise":
					_change_face(foe, foe_seat, "busted", "disguise_break", "탈이 벗겨졌다", ev)
					ev.append({"e": "damage_note", "seat": foe_seat, "what": "탈이 공격 피해를 막았습니다", "trace": trace})
					_chip_damage(foe, foe_seat, maxi(1, floori(float(foe["stats"]["hp"]) / 8.0)), ev, "탈")
					_check_sitrus(foe, foe_seat, mon, ev)
					continue
				if foe["id"] == "eiscue" and foe["ability"] == "Ice Face" and mv.get("damageClass") == "physical":
					_change_face(foe, foe_seat, "noice", "ice_break", "아이스페이스가 깨졌다", ev)
					ev.append({"e": "damage_note", "seat": foe_seat, "what": "아이스페이스가 공격 피해를 막았습니다", "trace": trace})
					continue
			var resist_berry: String = { "Chople Berry": "격투", "Passho Berry": "물", "Kasib Berry": "고스트", "Occa Berry": "불꽃", "Haban Berry": "드래곤" }.get(foe["item"], "")
			if hit > 0 and not retaliate and resist_berry == mv["type"] and float(eff[0]) > 1.0 and not foe["itemUsed"] and mon["ability"] != "Unnerve":
				foe["itemUsed"] = true
				_damage_step(trace, "반감 열매", 0.5)
				hit = maxi(1, floori(hit * 0.5))
			var sturdy: bool = foe["ability"] == "Sturdy" and mon["ability"] != "Mold Breaker"
			if hit >= int(foe["hp"]) and foe["hp"] == foe["max"] and (sturdy or (foe["item"] == "Focus Sash" and not foe["itemUsed"])):
				hit = int(foe["hp"]) - 1
				trace.append("HP 1로 버팀 · %s" % ("옹골참" if sturdy else "기합의띠"))
				if not sturdy:
					foe["itemUsed"] = true
				ev.append({ "e": "status", "seat": foe_seat, "what": "쓰러지지 않고 버텼다" })
			if hit > int(foe["hp"]):
				trace.append("계산 피해 %d · 남은 HP만 차감" % hit)
			hit = mini(hit, int(foe["hp"]))
			foe["hp"] = int(foe["hp"]) - hit
			ev.append({ "e": "dmg", "seat": foe_seat, "amount": hit, "hp": foe["hp"], "eff": eff[1], "guard": foe["guard"], "critical": critical, "trace": trace })
			if hit == 0:
				return
			dealt += hit
			landed_on_foe = true
			foe["lastDirectHit"] = {"turn": s["turn"], "category": mv.get("damageClass", "physical"), "damage": hit}
			if foe["hp"] > 0 and not foe["itemUsed"]:
				if foe["item"] == "Kee Berry" and mv.get("damageClass") == "physical" and foe["def"] < 6:
					foe["itemUsed"] = true
					_stage(foe, foe_seat, "def", 1, ev, _source(foe, "items", "Kee Berry"))
				elif foe["item"] == "Weakness Policy" and eff[1] == "strong" and (foe["atk"] < 6 or foe["spa"] < 6):
					foe["itemUsed"] = true
					_stage(foe, foe_seat, "atk", 2, ev, _source(foe, "items", "Weakness Policy"))
					_stage(foe, foe_seat, "spa", 2, ev, _source(foe, "items", "Weakness Policy"))
			if foe["item"] == "Air Balloon":
				foe["itemUsed"] = true
			if foe["hp"] <= 0 and foe.get("destinyBond", false) and mon["hp"] > 0:
				_chip_damage(mon, seat, int(mon["hp"]), ev, "길동무")
				ev.append({ "e": "status", "seat": seat, "what": "길동무로 함께 쓰러졌다" })
			if foe["ability"] == "Toxic Debris" and mv.get("damageClass") == "physical":
				side["toxicSpikes"] = mini(2, int(side.get("toxicSpikes", 0)) + 1)
				side["effectSources"]["toxicSpikes"] = _source(foe, "abilities", "Toxic Debris")
			if foe["ability"] == "Stamina" and mon["ability"] != "Mold Breaker":
				_stage(foe, foe_seat, "def", 1, ev, _source(foe, "abilities", "Stamina"))
			if (foe["ability"] == "Weak Armor" or foe["ability"] == "Weak Armour") and mv.get("damageClass") == "physical":
				var source := _source(foe, "abilities", foe["ability"])
				_stage(foe, foe_seat, "def", -1, ev, source)
				_stage(foe, foe_seat, "spe", 2, ev, source)
			if foe["ability"] == "Thermal Exchange" and mv["type"] == "불꽃" and mon["ability"] != "Mold Breaker":
				_stage(foe, foe_seat, "atk", 1, ev, _source(foe, "abilities", "Thermal Exchange"))
			if foe["ability"] == "Cursed Body" and mon["hp"] > 0 and int(mon.get("disableTurns", 0)) == 0 and int(mon["pp"].get(move_id, 0)) > 0 and _rand(s) < 0.3:
				mon["disabledMove"] = move_id
				mon["disableTurns"] = 4
				ev.append({ "e": "status", "seat": seat, "what": "저주받은바디로 %s 봉쇄" % mv["ko"] })
			if mv.get("contact", false) and not mv.get("maxMove", false):
				if foe["ability"] == "Spicy Spray" and mon["ability"] != "Mold Breaker":
					_apply_status(mon, seat, "화상", ev, s)
				if mon["ability"] == "Poison Touch" and _rand(s) < 0.3:
					_apply_status(foe, foe_seat, "독", ev, s)
				if foe["ability"] == "Flame Body" and _rand(s) < 0.3:
					_apply_status(mon, seat, "화상", ev, s)
				if foe["ability"] == "Rough Skin":
					_chip_damage(mon, seat, maxi(1, floori(float(mon["max"]) / 8.0)), ev, "반동")
				if foe["item"] == "Rocky Helmet":
					_chip_damage(mon, seat, maxi(1, floori(float(mon["max"]) / 6.0)), ev, "item")
			_check_sitrus(foe, foe_seat, mon, ev)
	mon["lastFailed"] = false
	for e in mv.get("effects", []):
		if (foe["ability"] == "Shield Dust" and e.has("chance") and e["kind"] != "recoil") or _rand(s) * 100.0 >= int(e.get("chance", 100)):
			continue
		if decoy_blocks and mv.get("power") != null and not landed_on_foe and e["kind"] in ["status", "randomStatus", "knockOff", "confuse", "bugBite", "trap", "leechSeed", "throatChop", "flinch", "debuff"]:
			continue
		match str(e["kind"]):
			"curse":
				if "고스트" not in mon["types"]:
					_stage(mon, seat, "spe", -1, ev, move_source)
					_stage(mon, seat, "atk", 1, ev, move_source)
					_stage(mon, seat, "def", 1, ev, move_source)
				elif not foe.get("cursed", false) and foe["hp"] > 0:
					foe["cursed"] = true
					ev.append({"e": "status", "seat": foe_seat, "what": "저주에 걸렸다"})
					_chip_damage(mon, seat, maxi(1, floori(float(mon["max"]) / 2.0)), ev, "저주")
			"substitute":
				var cost := maxi(1, floori(float(mon["max"]) / 4.0))
				var already_has_decoy := int(mon.get("substitute", 0)) > 0
				if already_has_decoy or int(mon["hp"]) <= cost:
					mon["lastFailed"] = true
					var reason := "이미 대타가 있다" if already_has_decoy else "대타출동에 필요한 HP가 부족하다"
					ev.append({"e": "status", "seat": seat, "what": reason})
				else:
					mon["hp"] -= cost
					mon["substitute"] = cost
					ev.append({"e": "substitute", "seat": seat, "hp": cost, "userHp": mon["hp"], "what": "발동"})
			"hazard":
				var key: String = e["key"]
				var cap := 3 if key == "spikes" else (2 if key == "toxicSpikes" else 1)
				if int(foe_side.get(key, 0)) < cap:
					foe_side[key] = int(foe_side.get(key, 0)) + 1
					foe_side["effectSources"][key] = move_source
					ev.append({"e": "field", "seat": foe_seat, "what": HAZARDS[key], "source": move_source})
			"screen":
				var key: String = e["key"]
				if int(side.get(key, 0)) > 0 or (key == "auroraVeil" and s["weather"] != "눈" and not e.get("ignoreWeather", false)):
					mon["lastFailed"] = true
					ev.append({"e": "status", "seat": seat, "what": SCREENS[key] + " 실패"})
				else:
					side[key] = 8 if mon["item"] == "Light Clay" and not mon["itemUsed"] else 5
					side["effectSources"][key] = move_source
					ev.append({"e": "field", "seat": seat, "what": SCREENS[key], "source": move_source})
			"defog":
				if not decoy_blocks:
					_stage(foe, foe_seat, "evasion", -1, ev, move_source, true)
				_clear_side(side, HAZARDS.keys())
				_clear_side(foe_side, HAZARDS.keys() + SCREENS.keys())
				if s["terrain"] != "":
					s["terrain"] = ""
					s["terrainTurns"] = 0
					s["effectSources"].erase("terrain")
					ev.append({"e": "field", "seat": seat, "what": "필드 제거", "key": "terrain", "value": "", "turns": 0, "source": move_source})
			"rapidSpin":
				if int(mon["hp"]) > 0 and dealt > 0:
					_clear_side(side, HAZARDS.keys())
					mon.erase("leechSeed")
					mon.erase("trapped")
					mon.erase("bindTurns")
					_stage(mon, seat, "spe", 1, ev, move_source)
			"invertStages":
				for stat in Data.BATTLE_RANKS:
					var previous := int(foe.get(stat, 0))
					if previous != 0:
						foe[stat] = -previous
						_record_stage(foe, foe_seat, stat, previous, move_source, ev)
			"focusEnergy":
				mon["focusEnergy"] = 2
			"randomStatus":
				_apply_status(foe, foe_seat, ["독", "마비", "잠듦"][int(_rand(s) * 3.0)], ev, s)
			"knockOff":
				if landed_on_foe and foe["mega"] == "" and foe["item"] != "" and not foe["itemUsed"] and _memory_type(foe) == "" and not (foe["id"] == "zacian" and foe["item"] == "Rusted Sword"):
					ev.append({"e": "status", "seat": foe_seat, "what": "%s 제거" % _source(foe, "items", foe["item"])})
					foe["item"] = ""
					foe["itemUsed"] = true
					foe["choiceMove"] = ""
			"confuse":
				if foe["hp"] > 0 and foe["ability"] != "Own Tempo" and foe.get("confusion", 0) == 0 and (s["terrain"] != "미스트필드" or not _grounded(foe)):
					foe["confusion"] = 2 + int(_rand(s) * 4)
					ev.append({ "e": "status", "seat": foe_seat, "what": "혼란" })
			"bugBite":
				if str(foe["item"]).ends_with(" Berry") and not foe["itemUsed"]:
					foe["itemUsed"] = true
					if foe["item"] == "Sitrus Berry":
						_heal(mon, seat, floori(float(mon["max"]) / 4.0), ev)
					ev.append({ "e": "status", "seat": seat, "what": "상대의 나무열매를 먹었다" })
			"gmaxResidual":
				foe_side["gmaxResidual"] = e["type"]
				foe_side["gmaxResidualTurns"] = 4
				foe_side["effectSources"]["gmaxResidual"] = move_source
			"gmaxBind":
				if connected and not foe["guard"] and int(foe.get("bindTurns", 0)) == 0:
					foe["bindTurns"] = 4 + int(_rand(s) * 2.0)
					ev.append({"e": "status", "seat": foe_seat, "what": "거다이백화에 붙잡혔다"})
			"gmaxDepletion":
				var last := str(foe.get("lastMove", ""))
				if landed_on_foe and not foe["guard"] and int(foe["pp"].get(last, 0)) > 0:
					foe["pp"][last] = maxi(0, int(foe["pp"][last]) - 2)
					ev.append({"e": "status", "seat": foe_seat, "what": "%s PP 감소" % move(foe["set"], last).get("ko", last)})
			"trap":
				if "고스트" not in foe["types"]:
					foe["trapped"] = true
			"leechSeed":
				foe["leechSeed"] = "풀" not in foe["types"]
			"recharge":
				mon["recharge"] = true
			"struggle":
				_chip_damage(mon, seat, maxi(1, floori(float(mon["max"]) / 4.0)), ev, "반동")
			"priorityGuard":
				mon["quickGuard"] = true
			"throatChop":
				foe["throatChop"] = 2
			"pivot":
				if connected and _can_pivot(side):
					s["pivotSeat"] = seat
			"tailwind":
				side["tailwind"] = 4
				side["effectSources"]["tailwind"] = move_source
				ev.append({ "e": "field", "what": "순풍", "source": move_source })
			"trickRoom":
				s["trickRoom"] = 0 if s["trickRoom"] > 0 else 5
				if s["trickRoom"] > 0:
					s["effectSources"]["trickRoom"] = move_source
				else:
					s["effectSources"].erase("trickRoom")
				ev.append({ "e": "field", "what": "트릭룸" if s["trickRoom"] > 0 else "트릭룸 해제", "source": move_source, "key": "trickRoom", "turns": s["trickRoom"] })
			"weather":
				_field(s, "weather", str(e["value"]), ev, 5, move_source)
			"terrain":
				_set_terrain(s, mon, str(e["value"]), ev, move_source)
			"status":
				_apply_status(foe, foe_seat, str(e["status"]), ev, s)
			"flinch":
				if foe["ability"] != "Inner Focus" and int(foe["gmaxTurns"]) == 0 and (not e.get("firstTurn", false) or mon["fresh"]):
					foe["flinch"] = true
			"destinyBond":
				if not bonded:
					mon["destinyBond"] = true
					ev.append({ "e": "status", "seat": seat, "what": "길동무를 노리고 있다" })
				else:
					ev.append({ "e": "status", "seat": seat, "what": "연속 길동무에 실패했다" })
			"revival":
				if target >= 0 and target < side["mons"].size():
					var ally: Dictionary = side["mons"][target]
					if int(ally["hp"]) == 0:
						ally.erase("down")
						ally["status"] = ""
						ally["sleep"] = 0
						ally["hp"] = maxi(1, floori(float(ally["max"]) / 2.0))
						ally.erase("freezeTurns")
						ev.append({ "e": "status", "seat": seat, "what": Data.display_name(ally["set"], ally["id"], ally["form"]) + " 부활" })
			"taunt":
				var affected := mon if foe["ability"] == "Magic Bounce" else foe
				affected["taunt"] = 3 if not affected.get("acted", false) else 4
			"encore":
				var affected := mon if foe["ability"] == "Magic Bounce" else foe
				var previous := str(affected.get("lastMove", ""))
				if previous not in ["Encore", "Revival Blessing"] and int(affected["pp"].get(previous, 0)) > 0:
					affected["encoreMove"] = previous
					affected["encoreTurns"] = 3 if not affected.get("acted", false) else 4
			"stealthRock":
				var affected := side if foe["ability"] == "Magic Bounce" else foe_side
				affected["stealthRock"] = true
				affected["effectSources"]["stealthRock"] = move_source + (" · " + _source(foe, "abilities", "Magic Bounce") + "로 반사" if affected == side and foe["ability"] == "Magic Bounce" else "")
			"weatherHeal":
				var fraction := 0.5 if s["weather"] == "" else (2.0 / 3.0 if s["weather"] == "쾌청" else 0.25)
				_heal(mon, seat, floori(float(mon["max"]) * fraction), ev)
			"loseElectric":
				mon["lostElectric"] = true
				mon["types"] = mon["types"].filter(func(t): return t != "전기")
			"selfStages":
				for stat in e["stats"]:
					_stage(mon, seat, str(stat), int(e["stats"][stat]), ev, move_source)
			"dot":
				if int(foe["hp"]) > 0:
					foe["dot"] = int(e["turns"])
					ev.append({ "e": "status", "seat": foe_seat, "what": "그을음" })
			"slow":
				if int(foe["hp"]) > 0:
					foe["slow"] = int(e["turns"])
					ev.append({ "e": "status", "seat": foe_seat, "what": "둔화" })
			"heal", "lifesteal":
				var amount_float := float(mon["max"] if e["kind"] == "heal" else dealt) * float(e["pct"]) / 100.0
				var amount := roundi(amount_float) if e.get("roundHalfUp", false) else floori(amount_float)
				amount = mini(amount, int(mon["max"]) - int(mon["hp"]))
				if amount > 0:
					mon["hp"] = int(mon["hp"]) + amount
					ev.append({ "e": "heal", "seat": seat, "amount": amount, "hp": mon["hp"] })
			"recoil":
				if mon["ability"] == "Rock Head":
					continue
				var rc := maxi(1, int(dealt * float(e["pct"]) / 100.0))
				mon["hp"] = maxi(0, int(mon["hp"]) - rc)
				ev.append({ "e": "dmg", "seat": seat, "amount": rc, "hp": mon["hp"], "eff": "", "src": "recoil" })
			"buff", "debuff":
				var targets_self: bool = e["kind"] == "buff"
				if not targets_self and foe["ability"] in ["Clear Body", "White Smoke"]:
					continue
				if not targets_self and foe["ability"] == "Mirror Armor":
					_stage(mon, seat, str(e["stat"]), -int(e["stages"]), ev, move_source + " · " + _source(foe, "abilities", "Mirror Armor") + "로 반사", true)
					continue
				var sign := 1 if targets_self else -1
				_stage(mon if targets_self else foe, seat if targets_self else foe_seat, str(e["stat"]), sign * int(e["stages"]), ev, move_source, not targets_self)
			"guard":
				if mon["guardChain"] > 0 and _rand(s) >= pow(1.0 / 3.0, int(mon["guardChain"])):
					mon["lastFailed"] = true
					ev.append({ "e": "status", "seat": seat, "what": "방어에 실패했다" })
					continue
				mon["guard"] = true
				mon["guardMove"] = "max" if mv.get("maxMove", false) else move_id
				ev.append({ "e": "status", "seat": seat, "what": "수비 태세" })
	_check_white_herb(mon, seat, ev)
	_check_white_herb(foe, foe_seat, ev)
	if mon["item"] == "Throat Spray" and not mon["itemUsed"] and mon["spa"] < 6 and not mon["lastFailed"] and mv.get("sound", false):
		mon["itemUsed"] = true
		_stage(mon, seat, "spa", 1, ev, _source(mon, "items", "Throat Spray"))
	if mon["item"] == "Life Orb" and not mon["itemUsed"] and dealt > 0:
		_chip_damage(mon, seat, maxi(1, floori(float(mon["stats"]["hp"]) / 10.0)), ev, "item")
	_check_sitrus(mon, seat, foe, ev)
	_check_sitrus(foe, foe_seat, mon, ev)
	_faints(s, ev)

static func _can_pivot(side: Dictionary) -> bool:
	var current := int(side["active"])
	if int(side["mons"][current]["hp"]) <= 0:
		return false
	for index in side["mons"].size():
		if index != current and int(side["mons"][index]["hp"]) > 0:
			return true
	return false

static func _parting_shot(s: Dictionary, seat: int, source: String, ev: Array) -> void:
	var user := active(s, seat)
	var foe := active(s, 1 - seat)
	if int(foe["hp"]) <= 0:
		return
	var reflected: bool = foe["ability"] == "Magic Bounce" and user["ability"] != "Mold Breaker"
	var pivot_seat := 1 - seat if reflected else seat
	var target_seat := 1 - pivot_seat
	var actor := active(s, pivot_seat)
	var target := active(s, target_seat)
	if reflected:
		source += " · " + _source(foe, "abilities", "Magic Bounce") + "로 반사"
	var ignores_ability: bool = actor["ability"] == "Mold Breaker"
	var blocked: bool = target["ability"] == "Full Metal Body" or (not ignores_ability and target["ability"] in ["Clear Body", "White Smoke", "Soundproof"])
	var applied: bool = not ignores_ability and target["ability"] == "Mirror Armor"
	if applied:
		for stat in ["atk", "spa"]:
			_stage(actor, pivot_seat, stat, -1, ev, source + " · " + _source(target, "abilities", "Mirror Armor") + "로 반사", true)
	elif not blocked:
		for stat in ["atk", "spa"]:
			if stat == "atk" and target["ability"] == "Hyper Cutter" and not ignores_ability:
				continue
			var previous := int(target[stat])
			_stage(target, target_seat, stat, -1, ev, source, true)
			applied = applied or int(target[stat]) != previous
	user["lastFailed"] = not applied
	if not applied:
		ev.append({"e": "status", "seat": seat, "what": "막말내뱉기가 통하지 않았다"})
	elif _can_pivot(s["sides"][pivot_seat]):
		s["pivotSeat"] = pivot_seat
	_check_white_herb(user, seat, ev)
	_check_white_herb(foe, 1 - seat, ev)
	_check_sitrus(user, seat, foe, ev)
	_check_sitrus(foe, 1 - seat, user, ev)

static func _check_white_herb(mon: Dictionary, seat: int, ev: Array) -> void:
	if mon["item"] != "White Herb" or mon["itemUsed"]:
		return
	if not Data.BATTLE_RANKS.any(func(key): return mon[key] < 0):
		return
	mon["itemUsed"] = true
	for key in Data.BATTLE_RANKS:
		if mon[key] < 0:
			var before := int(mon[key])
			mon[key] = 0
			_record_stage(mon, seat, key, before, _source(mon, "items", "White Herb"), ev)

static func _check_sitrus(mon: Dictionary, seat: int, foe: Dictionary, ev: Array) -> void:
	if mon["item"] == "Sitrus Berry" and not mon["itemUsed"] and foe["ability"] != "Unnerve" and mon["hp"] > 0 and int(mon["hp"]) * 2 <= int(mon["max"]):
		mon["itemUsed"] = true
		_heal(mon, seat, floori(float(mon["max"]) / 4.0), ev)
		if mon["ability"] == "Cheek Pouch":
			_heal(mon, seat, floori(float(mon["max"]) / 3.0), ev)

static func _apply_status(mon: Dictionary, seat: int, status: String, ev: Array, s := {}) -> void:
	if mon["ability"] == "Leaf Guard" and s.get("weather") == "쾌청":
		return
	var terrain := str(s.get("terrain", ""))
	if _grounded(mon) and (terrain == "미스트필드" or (terrain == "일렉트릭필드" and status == "잠듦")):
		return
	if mon["hp"] <= 0 or mon["status"] != "" or mon["sleep"] > 0:
		return
	if (status == "화상" and mon["ability"] == "Thermal Exchange") or (mon["ability"] == "Flower Veil" and "풀" in mon["types"]):
		return
	if (status == "얼음" and (mon["ability"] == "Magma Armor" or s.get("weather") == "쾌청")) or (status == "얼음" and "얼음" in mon["types"]) or (status == "화상" and "불꽃" in mon["types"]) or (status in ["독", "맹독"] and ("독" in mon["types"] or "강철" in mon["types"])) or (status == "마비" and "전기" in mon["types"]):
		return
	if status == "잠듦":
		if mon["ability"] in ["Insomnia", "Vital Spirit"]:
			return
		mon["sleep"] = 2 if s.is_empty() or _rand(s) < 1.0 / 3.0 else 3
	else:
		mon["status"] = status
	ev.append({ "e": "status", "seat": seat, "what": status })

## 쓰러진 몬스터를 기록하고 교체가 필요한 자리를 표시한다.
static func _faints(s: Dictionary, ev: Array) -> void:
	for seat in 2:
		var side: Dictionary = s["sides"][seat]
		var mon := active(s, seat)
		if int(mon["hp"]) > 0 or mon.get("down", false):
			continue
		mon["down"] = true
		side["faints"] += 1
		ev.append({ "e": "faint", "seat": seat })
		var alive := false
		for m in side["mons"]:
			if int(m["hp"]) > 0:
				alive = true
		if alive:
			side["need"] = true

static func _check_over(s: Dictionary, ev: Array) -> void:
	var dead := [true, true]
	for seat in 2:
		for m in s["sides"][seat]["mons"]:
			if int(m["hp"]) > 0:
				dead[seat] = false
	if dead[0] or dead[1]:
		s["over"] = true
		s["winner"] = -1 if dead[0] and dead[1] else (1 if dead[0] else 0)
		s["sides"][0]["need"] = false
		s["sides"][1]["need"] = false
		ev.append({ "e": "over", "winner": s["winner"], "why": "ko" })
	else:
		for seat in 2:
			if s["sides"][seat]["need"]:
				ev.append({ "e": "need", "seat": seat })

## 이 자리에 보여 줄 상태. 상대가 아직 내보내지 않은 몬스터는 가린다.
static func view(s: Dictionary, seat: int) -> Dictionary:
	var sides := []
	var pivot_seat := int(s.get("pivotSeat", -1))
	for i in 2:
		var side: Dictionary = s["sides"][i]
		var mons := []
		for m in side["mons"]:
			if i != seat and not m["seen"]:
				mons.append({ "hidden": true })
			else:
				var entry: Dictionary = m.duplicate(true)
				if i != seat and not entry.get("terastallized", false):
					entry.erase("teraType")
				mons.append(entry)
		var public_side := { "faints": side["faints"], "stealthRock": side.get("stealthRock", false), "toxicSpikes": side.get("toxicSpikes", 0), "effectSources": side["effectSources"].duplicate(), "tailwind": side["tailwind"], "gmaxResidual": side["gmaxResidual"], "gmaxResidualTurns": side["gmaxResidualTurns"], "active": side["active"], "mons": mons, "need": i == pivot_seat if pivot_seat >= 0 else side["need"], "chosen": i != pivot_seat if pivot_seat >= 0 else side["choice"] != null }
		for key in HAZARDS.keys() + SCREENS.keys():
			if side.has(key):
				public_side[key] = side[key]
		sides.append(public_side)
	return { "turn": s["turn"], "over": s["over"], "winner": s["winner"], "pivotSwitch": pivot_seat == seat, "sides": sides,
		"legal": legal(s, seat), "waiting": waiting_for(s, seat), "gimmicks": _gimmicks(s, seat), "effectSources": s["effectSources"].duplicate(), "weather": s["weather"], "weatherTurns": s["weatherTurns"], "terrain": s["terrain"], "terrainTurns": s["terrainTurns"], "trickRoom": s["trickRoom"] }
