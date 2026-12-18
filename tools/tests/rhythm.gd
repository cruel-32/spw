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
    print("Rhythm PASS ", chart.SONGS.size(), " songs ", total)
    quit()
