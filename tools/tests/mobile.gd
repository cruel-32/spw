extends SceneTree
class StubApp extends Node:
    func load_setting(_key, fallback):
        return fallback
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
    for mode in ["ok","cancel","unauthorized","browser","switch","private","offline","missing","nested"]:
        var auth = load("res://tools/tests/mock_login.gd").new()
        root.add_child(auth)
        auth.mode = mode
        assert(not auth.has_method("javaOnly") and auth._plugin_method(auth, "javaOnly"))
        if mode == "browser":
            await auth.start_login("google")
        else:
            await auth.start_login("google", auth.LoginRoute.NATIVE)
        if mode in ["cancel", "unauthorized", "private", "offline", "missing", "nested"]:
            var expected = {"nested":"Google cancel button/16/28444", "missing":"plugin signIn", "cancel":"Google cancel button/10", "unauthorized":"finish HTTP 401", "private":"Google error", "offline":"start HTTP 0"}
            assert(auth.login_diagnostic.contains(expected[mode]))
            assert(auth.login_diagnostic.contains(auth.signingSha1()))
            assert(not auth.login_diagnostic.contains("@") and not auth.login_diagnostic.contains("secret-token"))
        print("auth ",mode," ",auth.is_logged_in()," ",auth.browser_attempts)
        assert(not auth.native_pending())
        assert(auth.is_logged_in()==(mode=="ok"))
        assert(auth.browser_attempts==int(mode in ["browser","switch"]))
        auth.free()
    var retry = load("res://tools/tests/mock_login.gd").new()
    root.add_child(retry)
    retry.mode = "cancel16"
    await retry.start_login("google", retry.LoginRoute.NATIVE)
    assert(retry.login_diagnostic.contains("button/16") and retry.sheet_attempts == 0)
    retry.mode = "ok"
    await retry.start_login("google", retry.LoginRoute.NATIVE)
    assert(retry.sheet_attempts == 1 and retry.is_logged_in() and retry.browser_attempts == 0)
    retry.free()
    var recovery = load("res://tools/tests/mock_login.gd").new()
    root.add_child(recovery)
    recovery.mode = "cancel"
    await recovery.start_login("google", recovery.LoginRoute.NATIVE)
    assert(not recovery.login_diagnostic.is_empty() and recovery.tab_attempts == 0)
    recovery.mode = "browser"
    await recovery.start_login("google")
    assert(recovery.login_diagnostic.ends_with("Browser start HTTP 401"))
    assert(not recovery.login_diagnostic.contains("button/"))
    recovery.mode = "tab"
    await recovery.start_login("google")
    assert(recovery.login_diagnostic.is_empty())
    assert(recovery.tab_attempts == 1 and not recovery.opened and recovery.is_waiting())
    recovery.poll_now()
    await create_timer(0.25).timeout
    assert(recovery.is_logged_in())
    recovery.free()
    for provider in ["google", "apple"]:
        for external in [false, true]:
            var client = load("res://tools/tests/mock_login.gd").new()
            root.add_child(client)
            client.mode = "tab"
            if external:
                await client.start_login(provider, client.LoginRoute.EXTERNAL)
            else:
                await client.start_login(provider)
            assert(client.tab_attempts == int(not external) and client.opened == external)
            client.poll_now()
            await create_timer(0.25).timeout
            assert(client.is_logged_in())
            client.free()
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
    var screen = load("res://scripts/ui/title_screen.gd").new()
    var account = root.get_node("Account")
    account.login_diagnostic = "Google cancel button/10"
    screen.app = StubApp.new()
    screen.add_child(screen.app)
    root.add_child(screen)
    for enabled in [false, true]:
        account.providers = [{"id":"google"}]
        if enabled:
            account.providers.append({"id":"apple"})
        screen._refresh_account()
        await process_frame
        var apple_visible := false
        for label in screen._login_box.find_children("*", "Label", true, false):
            if label.text.begins_with("Apple"):
                apple_visible = true
        assert(apple_visible == enabled)
    screen._choose_external_provider()
    var picker = screen.find_children("*", "ConfirmationDialog", false, false)[0]
    assert(picker.ok_button_text == "Google")
    picker.hide()
    await process_frame
    screen._show_login_diagnostic()
    var dialogs = screen.find_children("*", "AcceptDialog", false, false)
    assert(dialogs.size() == 1 and dialogs[0].dialog_text.contains("button/10"))
    dialogs[0].hide()
    screen.queue_free()
    await process_frame
    print("PASS")
    quit()
