extends "res://scripts/core/account.gd"
signal sign_in_done(id_token: String)
signal sign_in_failed(code: String, msg: String)
var mode := ""
var browser_attempts := 0
var opened := false
var tab_attempts := 0
func openLoginTab(_url: String) -> bool:
    tab_attempts += 1
    return mode == "tab"
func _external_login_url(_url: String) -> Error:
    opened = true
    return OK
func _save_pending(_id: String) -> void:
    pass
func _ready():
    pass
func _native_signin() -> Object:
    return self
func has_java_method(method: String) -> bool:
    return method in ["signInSheet", "signingSha1", "javaOnly", "openLoginTab"] or (method == "signIn" and mode != "missing")
func signingSha1() -> String:
    return "AB:".repeat(19) + "CD"
var sheet_attempts := 0
func signInSheet(_id, _nonce):
    sheet_attempts += 1
    sign_in_done.emit("mock")
func signIn(_id, _nonce):
    if mode == "cancel16":
        sign_in_failed.emit("cancel", "button/16")
        return
    if mode == "switch":
        switch_to_browser.call_deferred()
    elif mode == "cancel":
        sign_in_failed.emit("cancel", "button/10")
    elif mode == "nested":
        sign_in_failed.emit("cancel", "button/16/28444")
    elif mode == "private":
        sign_in_failed.emit("private@example.org", "button/16/secret-token")
    else:
        sign_in_done.emit("mock")
func _request(_method: int, path: String, _body: Variant = null, _timeout := 10.0) -> Dictionary:
    await get_tree().process_frame
    if mode == "offline":
        return {"code":0,"data":{}}
    if path.ends_with("/native/start"):
        return {"code":200,"data":{"id":"1","nonce":"2","client_id":"3"}}
    if path.ends_with("/native/finish") and mode == "ok":
        return {"code":200,"data":{"token":"verified","account":{"id":1}}}
    if path == "/api/auth/start":
        browser_attempts += 1
        if mode in ["default", "tab"]:
            return {"code":200,"data":{"id":"test","url":"https://example.invalid"}}
    if path == "/api/auth/poll?id=test":
        return {"code":200,"data":{"status":"done","token":"verified","account":{"id":1}}}
    return {"code":401,"data":{}}
func _set_token(t: String):
    token=t
    changed.emit()
