extends SceneTree

func _initialize() -> void:
    create_timer(15).timeout.connect(func(): quit(1))
    run.call_deferred()

func run() -> void:
    var chart = load("res://games/drum_echo/chart.gd")
    var total := [0, 0, 0]
    for id in chart.SONGS:
        var turns: Array = chart.build_turns(0, id)
        assert(turns.size() == chart.Accents.BY_SONG[id].size())
        for tr in turns:
            for d in 3:
                var notes: Array = chart.notes_for(tr, tr.notes, d)
                total[d] += notes.size()
                if d == 1:
                    assert(notes == tr.notes)
                if d == 2:
                    assert(notes.size() == tr.notes.size() + tr.accents.size())
                var taken := {}
                for i in notes.size():
                    var n: Array = notes[i]
                    assert(tr.notes.has(n) or (d == 2 and tr.accents.has(n)))
                    if i > 0:
                        assert(notes[i-1][0] <= n[0])
                    if chart.is_roll(n):
                        continue
                    var result: Array = chart.judge_response(tr, notes, taken, n[1], chart.note_time(tr, n))
                    assert(result[0] == i and result[1] == "perfect")
                    taken[i] = result[1]
    var popup = load("res://scripts/ui/options_popup.gd").new()
    root.add_child(popup)
    popup._show_tab(popup._tab_names().find("소리 · 화면"))
    await process_frame
    var game = load("res://games/drum_echo/drum_game.gd").new()
    game.t0 = 1.0
    game._mix_clock = 5.0
    game._lat = 0.08
    var sliders = popup._body.find_children("*", "HSlider", true, false)
    assert(sliders.size() == 2)
    for value in [-250, 0, 95, 250]:
        sliders[1].value = value
        assert(is_equal_approx(game.heard_time(), 4.92 - value / 1000.0))
    game._show_judge("good", -0.062)
    assert(game.last_timing == "빠름 62ms")
    game._show_judge("bad", 0.114)
    assert(game.last_timing == "늦음 114ms")
    popup._cancel()
    game.free()
    print("Rhythm PASS ", chart.SONGS.size(), " songs ", total)
    quit()
