extends Node
## Procedural audio synthesizer and sound effect manager for PeakShot.
## Generates clean 16-bit PCM sounds at startup so the game has zero external
## sound dependencies while providing immediate, punchy feedback for all actions.

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _player_idx := 0
const MAX_PLAYERS := 40   # rifles fire 10 shots/s with 1.5 s tails
const SAMPLE_RATE := 22050


func _ready() -> void:
	for i in MAX_PLAYERS:
		var p := AudioStreamPlayer.new()
		p.bus = &"Master"
		add_child(p)
		_players.append(p)
	_build_sounds()


func play(sound_name: String, pitch_range: float = 0.04, volume_db: float = 0.0) -> void:
	if not _streams.has(sound_name):
		return
	var stream: AudioStream = _streams[sound_name]
	var p := _players[_player_idx]
	_player_idx = (_player_idx + 1) % MAX_PLAYERS
	p.stream = stream
	p.pitch_scale = randf_range(1.0 - pitch_range, 1.0 + pitch_range)
	p.volume_db = volume_db
	p.play()


## Plays a sound that comes from somewhere in the world: quieter (and slightly
## duller) the further it is from the active camera, silent beyond ~60 m.
## World sounds are real 3D sources: you hear WHERE steps and shots come from
## (left / right / behind), and they fade with distance like in CS.
const MAX_3D := 32
var _players3d: Array[AudioStreamPlayer3D] = []
var _p3_idx := 0


func play_at(sound_name: String, world_pos: Vector3, pitch_range: float = 0.04, volume_db: float = 0.0) -> void:
	if not _streams.has(sound_name):
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		play(sound_name, pitch_range, volume_db)
		return
	if cam.global_position.distance_to(world_pos) > 75.0:
		return
	if _players3d.is_empty():
		for i in MAX_3D:
			var p3 := AudioStreamPlayer3D.new()
			p3.bus = &"Master"
			p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
			p3.unit_size = 9.0
			p3.max_distance = 75.0
			p3.panning_strength = 1.4
			add_child(p3)
			_players3d.append(p3)
	var p := _players3d[_p3_idx]
	_p3_idx = (_p3_idx + 1) % MAX_3D
	p.stream = _streams[sound_name]
	p.global_position = world_pos
	p.pitch_scale = randf_range(1.0 - pitch_range, 1.0 + pitch_range)
	p.volume_db = volume_db + 4.0
	p.play()


func _build_sounds() -> void:
	_streams["bomb_beep"] = _synth_beep(1650.0, 0.07)
	_streams["plant"] = _synth_beep(1200.0, 0.22)
	_streams["defuse"] = _synth_fanfare(true)
	_streams["explosion"] = _synth_explosion()
	_streams["nade_bounce"] = _synth_tink()
	_streams["helmet"] = _synth_helmet()
	_streams["flashbang"] = _synth_flashbang()
	_streams["smoke_hiss"] = _synth_hiss()
	_streams["awm"] = _synth_awm()
	_streams["scout"] = _synth_scout()
	_streams["deagle"] = _synth_deagle()
	_streams["glock"] = _synth_glock()
	_streams["smg"] = _synth_smg()
	_streams["ak"] = _synth_rifle(150.0, 0.24, 1.0)
	_streams["m4"] = _synth_rifle(210.0, 0.2, 0.8)
	_streams["shotgun"] = _synth_shotgun()
	_streams["knife"] = _synth_knife()
	_streams["headshot"] = _synth_headshot()
	_streams["hit"] = _synth_hit()
	_streams["footstep"] = _synth_footstep()
	_streams["reload"] = _synth_reload()
	_streams["beep_low"] = _synth_beep(440.0, 0.08)
	_streams["beep_high"] = _synth_beep(880.0, 0.16)
	# Real gunshots (The Free Firearm Sound Library, CC0) replace the synthesised ones.
	for gun: String in ["ak", "m4", "glock", "deagle", "smg", "shotgun", "awm", "scout"]:
		var path := "res://assets/sounds/%s.wav" % gun
		if ResourceLoader.exists(path):
			var st := load(path) as AudioStream
			if st != null:
				_streams[gun] = st
	_streams["win"] = _synth_fanfare(true)
	_streams["loss"] = _synth_fanfare(false)


func _make_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		var s := clampf(samples[i], -1.0, 1.0)
		var val := int(s * 32760.0)
		bytes.encode_s16(i * 2, val)
	wav.data = bytes
	return wav


## AWM: Deep bass kick + explosive noise transient + long atmospheric decay
func _synth_awm() -> AudioStreamWAV:
	var duration := 0.65
	var count := int(SAMPLE_RATE * duration)
	var arr := PackedFloat32Array()
	arr.resize(count)
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		var env := exp(-t * 9.0)
		var punch := sin(2.0 * PI * maxf(160.0 - t * 380.0, 35.0) * t) * exp(-t * 18.0)
		var crack := (randf() * 2.0 - 1.0) * exp(-t * 24.0)
		var boom := sin(2.0 * PI * 58.0 * t) * exp(-t * 7.0)
		arr[i] = (punch * 0.75 + crack * 0.65 + boom * 0.5) * env
	return _make_wav(arr)


## Scout: Snappy, sharp medium rifle shot with crisp snap
func _synth_scout() -> AudioStreamWAV:
	var duration := 0.42
	var count := int(SAMPLE_RATE * duration)
	var arr := PackedFloat32Array()
	arr.resize(count)
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		var env := exp(-t * 14.0)
		var crack := (randf() * 2.0 - 1.0) * exp(-t * 32.0)
		var pop := sin(2.0 * PI * (220.0 - t * 400.0) * t) * exp(-t * 22.0)
		arr[i] = (crack * 0.7 + pop * 0.55) * env
	return _make_wav(arr)


## Deagle: Heavy metallic punch + sudden sharp bark
func _synth_deagle() -> AudioStreamWAV:
	var duration := 0.48
	var count := int(SAMPLE_RATE * duration)
	var arr := PackedFloat32Array()
	arr.resize(count)
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		var env := exp(-t * 12.0)
		var noise := (randf() * 2.0 - 1.0) * exp(-t * 26.0)
		var thump := sin(2.0 * PI * maxf(180.0 - t * 320.0, 42.0) * t) * exp(-t * 16.0)
		var ring := sin(2.0 * PI * 850.0 * t) * exp(-t * 28.0)
		arr[i] = (noise * 0.65 + thump * 0.6 + ring * 0.25) * env
	return _make_wav(arr)


## Glock: Fast, light semi-automatic pistol pop
func _synth_glock() -> AudioStreamWAV:
	var duration := 0.22
	var count := int(SAMPLE_RATE * duration)
	var arr := PackedFloat32Array()
	arr.resize(count)
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		var env := exp(-t * 24.0)
		var noise := (randf() * 2.0 - 1.0) * exp(-t * 40.0)
		var click := sin(2.0 * PI * 260.0 * t) * exp(-t * 30.0)
		arr[i] = (noise * 0.6 + click * 0.5) * env
	return _make_wav(arr)


## SMG: Crisp high-RPM rattle
func _synth_smg() -> AudioStreamWAV:
	var duration := 0.16
	var count := int(SAMPLE_RATE * duration)
	var arr := PackedFloat32Array()
	arr.resize(count)
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		var env := exp(-t * 30.0)
		var noise := (randf() * 2.0 - 1.0) * exp(-t * 50.0)
		var mech := sin(2.0 * PI * 340.0 * t) * exp(-t * 35.0)
		arr[i] = (noise * 0.65 + mech * 0.45) * env
	return _make_wav(arr)


## Rifle: sharp crack, low body thump and a short room tail. AK = deeper and harder.
func _synth_rifle(body_hz: float, duration: float, weight: float) -> AudioStreamWAV:
	var count := int(SAMPLE_RATE * duration)
	var arr := PackedFloat32Array()
	arr.resize(count)
	var lp := 0.0
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		var crack := (randf() * 2.0 - 1.0) * exp(-t * 90.0)
		lp = lerpf(lp, randf() * 2.0 - 1.0, 0.18)
		var tail := lp * exp(-t * 14.0) * 0.8
		var thump := sin(2.0 * PI * body_hz * t * (1.0 - t * 1.5)) * exp(-t * 28.0) * weight
		arr[i] = clampf(crack * 0.7 + tail + thump * 0.6, -1.0, 1.0) * 0.9
	return _make_wav(arr)


## Bullet on a helmet: bright metallic ding with a short ring.
func _synth_helmet() -> AudioStreamWAV:
	var count := int(SAMPLE_RATE * 0.35)
	var arr := PackedFloat32Array()
	arr.resize(count)
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		var ring := sin(2.0 * PI * 1850.0 * t) * 0.5 + sin(2.0 * PI * 2960.0 * t) * 0.3 + sin(2.0 * PI * 4400.0 * t) * 0.15
		var click := (randf() * 2.0 - 1.0) * exp(-t * 300.0)
		arr[i] = clampf(ring * exp(-t * 11.0) + click * 0.6, -1.0, 1.0) * 0.85
	return _make_wav(arr)


## Grenade hitting a wall: short metallic tink.
func _synth_tink() -> AudioStreamWAV:
	var count := int(SAMPLE_RATE * 0.12)
	var arr := PackedFloat32Array()
	arr.resize(count)
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		arr[i] = (sin(2.0 * PI * 2300.0 * t) * 0.5 + sin(2.0 * PI * 3700.0 * t) * 0.3) * exp(-t * 45.0)
	return _make_wav(arr)


## Flashbang: hard crack and a ringing whine.
func _synth_flashbang() -> AudioStreamWAV:
	var count := int(SAMPLE_RATE * 1.2)
	var arr := PackedFloat32Array()
	arr.resize(count)
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		var crack := (randf() * 2.0 - 1.0) * exp(-t * 25.0)
		var ring := sin(2.0 * PI * 3200.0 * t) * exp(-t * 2.2) * 0.18
		arr[i] = clampf(crack * 0.95 + ring, -1.0, 1.0)
	return _make_wav(arr)


## Smoke grenade: soft pop, then a long hiss.
func _synth_hiss() -> AudioStreamWAV:
	var count := int(SAMPLE_RATE * 1.8)
	var arr := PackedFloat32Array()
	arr.resize(count)
	var lp := 0.0
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		lp = lerpf(lp, randf() * 2.0 - 1.0, 0.5)
		var env := minf(t * 8.0, 1.0) * exp(-t * 1.1)
		var pop := sin(2.0 * PI * 140.0 * t) * exp(-t * 30.0)
		arr[i] = clampf(lp * env * 0.45 + pop * 0.5, -1.0, 1.0)
	return _make_wav(arr)


## Shotgun: Multi-layered booming blast
func _synth_shotgun() -> AudioStreamWAV:
	var duration := 0.55
	var count := int(SAMPLE_RATE * duration)
	var arr := PackedFloat32Array()
	arr.resize(count)
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		var env := exp(-t * 10.0)
		var blast := (randf() * 2.0 - 1.0) * exp(-t * 20.0)
		var low := sin(2.0 * PI * 75.0 * t) * exp(-t * 12.0)
		var mid := sin(2.0 * PI * 180.0 * t) * exp(-t * 16.0)
		arr[i] = (blast * 0.75 + low * 0.5 + mid * 0.35) * env
	return _make_wav(arr)


## Knife: Swift blade slash / air slice
func _synth_knife() -> AudioStreamWAV:
	var duration := 0.18
	var count := int(SAMPLE_RATE * duration)
	var arr := PackedFloat32Array()
	arr.resize(count)
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		var freq := 800.0 + sin(t * 40.0) * 350.0
		var swish := (randf() * 2.0 - 1.0) * sin(t / duration * PI) * 0.5
		var whistle := sin(2.0 * PI * freq * t) * sin(t / duration * PI) * 0.4
		arr[i] = (swish + whistle) * 0.8
	return _make_wav(arr)


## Iconic CS Headshot "Dink": High metallic ring + ping
func _synth_headshot() -> AudioStreamWAV:
	var duration := 0.38
	var count := int(SAMPLE_RATE * duration)
	var arr := PackedFloat32Array()
	arr.resize(count)
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		var ring1 := sin(2.0 * PI * 2450.0 * t) * exp(-t * 16.0)
		var ring2 := sin(2.0 * PI * 3820.0 * t) * exp(-t * 22.0)
		var ping := sin(2.0 * PI * 5100.0 * t) * exp(-t * 35.0)
		var click := (randf() * 2.0 - 1.0) * exp(-t * 70.0) * 0.4
		arr[i] = (ring1 * 0.55 + ring2 * 0.45 + ping * 0.3 + click) * 0.85
	return _make_wav(arr)


## Body hit marker: Thud / impact
func _synth_hit() -> AudioStreamWAV:
	var duration := 0.12
	var count := int(SAMPLE_RATE * duration)
	var arr := PackedFloat32Array()
	arr.resize(count)
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		var thud := sin(2.0 * PI * 140.0 * t) * exp(-t * 45.0)
		var snap := (randf() * 2.0 - 1.0) * exp(-t * 60.0) * 0.35
		arr[i] = (thud * 0.7 + snap) * 0.75
	return _make_wav(arr)


## Footstep: Subtle low-mid step on metal floor
func _synth_footstep() -> AudioStreamWAV:
	var duration := 0.08
	var count := int(SAMPLE_RATE * duration)
	var arr := PackedFloat32Array()
	arr.resize(count)
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		var thud := sin(2.0 * PI * 95.0 * t) * exp(-t * 55.0)
		var tap := (randf() * 2.0 - 1.0) * exp(-t * 70.0) * 0.25
		arr[i] = (thud * 0.6 + tap) * 0.35
	return _make_wav(arr)


## Reload: Mechanical slide pull + click-clack
func _synth_reload() -> AudioStreamWAV:
	var duration := 0.28
	var count := int(SAMPLE_RATE * duration)
	var arr := PackedFloat32Array()
	arr.resize(count)
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		var click1 := (randf() * 2.0 - 1.0) * exp(-absf(t - 0.04) * 120.0)
		var slide := sin(2.0 * PI * (400.0 + t * 600.0) * t) * exp(-absf(t - 0.12) * 50.0) * 0.4
		var click2 := (randf() * 2.0 - 1.0) * exp(-absf(t - 0.22) * 110.0)
		arr[i] = (click1 * 0.5 + slide + click2 * 0.6) * 0.65
	return _make_wav(arr)


func _synth_beep(freq: float, duration: float) -> AudioStreamWAV:
	var count := int(SAMPLE_RATE * duration)
	var arr := PackedFloat32Array()
	arr.resize(count)
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		var env := sin(t / duration * PI)
		arr[i] = sin(2.0 * PI * freq * t) * env * 0.4
	return _make_wav(arr)


## Bomb: long low rumble with a noisy blast on top.
func _synth_explosion() -> AudioStreamWAV:
	var duration := 1.6
	var count := int(SAMPLE_RATE * duration)
	var arr := PackedFloat32Array()
	arr.resize(count)
	var lp := 0.0
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		lp = lerpf(lp, randf() * 2.0 - 1.0, 0.08)
		var blast := (randf() * 2.0 - 1.0) * exp(-t * 9.0)
		var rumble := lp * 3.0 * exp(-t * 2.2)
		var boom := sin(2.0 * PI * maxf(70.0 - t * 40.0, 28.0) * t) * exp(-t * 3.0)
		arr[i] = clampf(blast * 0.6 + rumble * 0.7 + boom * 0.7, -1.0, 1.0)
	return _make_wav(arr)


func _synth_fanfare(victory: bool) -> AudioStreamWAV:
	var duration := 0.6
	var count := int(SAMPLE_RATE * duration)
	var arr := PackedFloat32Array()
	arr.resize(count)
	var notes := [440.0, 554.37, 659.25, 880.0] if victory else [330.0, 311.13, 293.66, 261.63]
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		var note_idx := clampi(int(t / (duration / float(notes.size()))), 0, notes.size() - 1)
		var f: float = notes[note_idx]
		var sub_t := fmod(t, duration / float(notes.size()))
		var env := exp(-sub_t * 8.0)
		arr[i] = (sin(2.0 * PI * f * t) + 0.3 * sin(4.0 * PI * f * t)) * env * 0.35
	return _make_wav(arr)
