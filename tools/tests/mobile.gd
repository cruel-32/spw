extends SceneTree
func _initialize():
    create_timer(8.0).timeout.connect(func(): quit(1))
    run.call_deferred()
func run():
    for layer in [false,true]:
        var holder = CanvasLayer.new() if layer else Control.new()
        root.add_child(holder)
        var field = LineEdit.new()
        holder.add_child(field)
        field.position = Vector2(22,600)
        field.size = Vector2(320,60)
        var pan = preload("res://scripts/ui/keyboard_pan.gd").new()
        field.add_child(pan)
        field.grab_focus()
        for h in [360,360,420,0,300]:
            var scale_y = root.get_stretch_transform().y.length()
            pan.adjust(roundi(h*scale_y),roundi(720*scale_y))
            print("pan ",layer," ",h," ",root.global_canvas_transform.origin.y)
            assert(absf(root.global_canvas_transform.origin.y-minf(0,720-h-676)) < 2)
        field.release_focus()
        assert(root.global_canvas_transform.origin.y == 0)
        holder.free()
    for mode in ["ok","cancel","unauthorized","browser","switch"]:
        var auth = load("res://tools/tests/mock_login.gd").new()
        root.add_child(auth)
        auth.mode = mode
        await auth.start_login("google",mode=="browser")
        print("auth ",mode," ",auth.is_logged_in()," ",auth.browser_attempts)
        assert(not auth.native_pending())
        assert(auth.is_logged_in()==(mode=="ok"))
        assert(auth.browser_attempts==int(mode in ["unauthorized","browser","switch"]))
        auth.free()
    for scenario in ["default", "restart", "expired", "cancel_browser"]:
        var auth = load("res://tools/tests/mock_login.gd").new()
        root.add_child(auth)
        auth.mode = "default"
        if scenario in ["default", "cancel_browser"]:
            await auth.start_login("google")
            assert(auth.opened and auth.is_waiting())
            if scenario == "cancel_browser":
                auth.cancel_login()
            auth.poll_now()
            await create_timer(0.25).timeout
        else:
            var cfg := ConfigFile.new()
            cfg.set_value("pending","id","test")
            cfg.set_value("pending","started",Time.get_unix_time_from_system() - (601 if scenario=="expired" else 15))
            auth._resume_pending(cfg)
            await create_timer(0.1).timeout
        assert(not auth.is_waiting())
        assert(auth.is_logged_in() == (scenario in ["default", "restart"]))
        print("browser ",scenario," ok")
        auth.free()
    print("PASS")
    quit()
