extends RefCounted
## 웹(사파리·아이폰/아이패드의 모든 브라우저 = WebKit, 카카오톡 등 앱 안 브라우저)에서 글자 입력 대신 쓰는 HTML 입력 창
##   Godot 웹의 글자 입력(LineEdit)은 WebKit 에서 키 입력·한글 조합이 들어오지 않는 경우가 있어서,
##   입력칸을 누르면 브라우저의 진짜 <input> 을 화면 가운데 띄워 받고, 확인하면 LineEdit 에 넣는다.
##   안드로이드 브라우저도 키보드에 가리지 않도록 같은 입력 창을 사용한다.
##   사용: UI.line_edit 가 저절로 붙임 (attach). 개발용: 환경과 상관없이 쓰려면 force = true

static var force := false
static var _inited := false
static var _cb: JavaScriptObject          # JS → Godot 콜백 (참조를 들고 있어야 살아 있음)
static var _target: LineEdit


## 이 기기에서 HTML 입력 창을 써야 하나 (웹 + WebKit, 또는 앱 안 브라우저)
static func needed() -> bool:
    if not OS.has_feature("web"):
        return false
    if force:
        return true
    var ua := str(JavaScriptBridge.eval("navigator.userAgent || ''", true))
    var plat := str(JavaScriptBridge.eval("navigator.platform || ''", true))
    var touch := int(JavaScriptBridge.eval("navigator.maxTouchPoints || 0", true))
    return needed_for(ua, plat, touch)


## 판정만 따로 (테스트용)
##   아이폰·아이패드(모든 브라우저가 WebKit) · 맥 사파리
##   + 앱 안 브라우저(카카오톡·네이버·인스타그램·페이스북·라인·다음 등, 안드로이드 WebView "; wv)")
##     — 안드로이드 WebView 도 Godot 입력칸에 키보드·한글 조합이 들어오지 않아서 같은 입력 창을 씀
static func needed_for(ua: String, plat: String, touch: int) -> bool:
    var ios := ua.contains("iPhone") or ua.contains("iPad") or ua.contains("iPod") or (plat == "MacIntel" and touch > 1)
    var safari := ua.contains("Safari") and not ua.contains("Chrome") and not ua.contains("Chromium") \
            and not ua.contains("CriOS") and not ua.contains("Android") and not ua.contains("Edg") and not ua.contains("Firefox")
    var u := ua.to_lower()
    var inapp := false
    for k in ["kakaotalk", "kakaostory", "naver(inapp", "instagram", "fban", "fbav", "fb_iab", "line/", "daumapps", "everytimeapp", "band/", "; wv)"]:
        if u.contains(k):
            inapp = true
            break
    return ios or safari or inapp or ua.contains("Android")


## LineEdit 에 붙이기: 누르면 HTML 입력 창이 뜨고, LineEdit 에는 직접 입력하지 않음
static func attach(e: LineEdit) -> void:
    if not needed():
        return
    e.virtual_keyboard_enabled = false
    e.gui_input.connect(func(ev: InputEvent):
        var pressed: bool = (ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT) \
                or (ev is InputEventScreenTouch and ev.pressed)
        if pressed and e.editable:
            e.accept_event()
            e.release_focus()
            open(e))


## HTML 입력 창 띄우기 (target 의 글자·최대 길이·안내 글을 그대로)
static func open(target: LineEdit) -> void:
    if not OS.has_feature("web"):
        return
    _setup()
    _target = target
    var title := target.placeholder_text if target.placeholder_text != "" else "입력"
    JavaScriptBridge.eval("window.spwTextOpen(%s, %s, %d)" % [JSON.stringify(target.text), JSON.stringify(title), target.max_length])


static func _setup() -> void:
    if _inited:
        return
    _inited = true
    _cb = JavaScriptBridge.create_callback(_on_result)
    JavaScriptBridge.get_interface("window").spwTextResult = _cb
    JavaScriptBridge.eval("""
window.spwTextOpen = function (text, title, maxLen) {
  var old = document.getElementById('spw-text'); if (old) old.cleanup();
  var wrap = document.createElement('div'); wrap.id = 'spw-text';
  wrap.style.cssText = 'position:fixed;inset:0;z-index:99999;background:rgba(29,53,87,.55);display:flex;align-items:center;justify-content:center;font-family:system-ui,sans-serif';
  var box = document.createElement('div');
  box.style.cssText = 'background:#fff7e8;border:3px solid #1d3557;border-radius:18px;padding:18px;width:min(92vw,460px);box-sizing:border-box';
  var t = document.createElement('div'); t.textContent = title;
  t.style.cssText = 'font-size:18px;font-weight:700;color:#1d3557;margin:0 0 10px';
  var inp = document.createElement('input'); inp.type = 'text'; inp.value = text;
  if (maxLen > 0) inp.maxLength = maxLen;
  inp.autocomplete = 'off'; inp.setAttribute('autocapitalize', 'off'); inp.setAttribute('autocorrect', 'off'); inp.spellcheck = false;
  inp.style.cssText = 'width:100%;box-sizing:border-box;font-size:20px;padding:10px 12px;border:2px solid #1d3557;border-radius:12px;outline:none';
  var row = document.createElement('div'); row.style.cssText = 'display:flex;gap:10px;justify-content:flex-end;margin-top:12px';
  function btn(label, bg) { var b = document.createElement('button'); b.textContent = label;
    b.style.cssText = 'font-size:17px;font-weight:700;padding:9px 18px;border-radius:999px;border:2px solid #1d3557;color:#fff;background:' + bg; return b; }
  var cancel = btn('취소', '#457b9d'), ok = btn('확인', '#2a9d8f');
  var done = false;
  var vv = window.visualViewport;
  function fit() {
    var h = vv ? vv.height : window.innerHeight;
    wrap.style.top = (vv ? vv.offsetTop : 0) + 'px';
    wrap.style.height = h + 'px';
    wrap.style.bottom = 'auto';
    t.style.display = h < 200 ? 'none' : '';
    box.style.padding = h < 200 ? '6px' : '18px';
    box.style.maxHeight = h + 'px';
    box.style.overflowY = 'auto';
  }
  fit();
  window.addEventListener('resize', fit);
  if (vv) { vv.addEventListener('resize', fit); vv.addEventListener('scroll', fit); }
  wrap.cleanup = function () {
    window.removeEventListener('resize', fit);
    if (vv) { vv.removeEventListener('resize', fit); vv.removeEventListener('scroll', fit); }
    wrap.remove();
  };
  function finish(val, enter) { if (done) return; done = true; wrap.cleanup();
    try { var c = document.getElementById('canvas'); if (c) c.focus(); } catch (e) {}
    window.spwTextResult(val === null ? '' : val, val === null ? 0 : 1, enter ? 1 : 0); }
  var composing = false;
  inp.addEventListener('compositionstart', function () { composing = true; });
  inp.addEventListener('compositionend', function () { composing = false; });
  inp.addEventListener('keydown', function (e) {
    e.stopPropagation();
    if (e.key === 'Enter' && !composing && !e.isComposing) { e.preventDefault(); finish(inp.value, true); }
    else if (e.key === 'Escape') { e.preventDefault(); finish(null, false); }
  });
  inp.addEventListener('keyup', function (e) { e.stopPropagation(); });
  ok.onclick = function () { finish(inp.value, true); };
  cancel.onclick = function () { finish(null, false); };
  wrap.addEventListener('mousedown', function (e) { if (e.target === wrap) finish(null, false); });
  row.appendChild(cancel); row.appendChild(ok);
  box.appendChild(t); box.appendChild(inp); box.appendChild(row); wrap.appendChild(box);
  document.body.appendChild(wrap);
  inp.focus();
  setTimeout(function () { if (!wrap.isConnected) return; inp.focus(); try { inp.setSelectionRange(inp.value.length, inp.value.length); } catch (e) {} }, 30);
};
""", true)


## JS 결과: [글자, 확인(1)/취소(0), 엔터(1)]
static func _on_result(args: Array) -> void:
    var e := _target
    _target = null
    if e == null or not is_instance_valid(e) or args.size() < 3 or int(args[1]) == 0:
        return
    var t := str(args[0])
    if e.max_length > 0 and t.length() > e.max_length:
        t = t.substr(0, e.max_length)
    e.text = t
    e.caret_column = t.length()
    e.text_changed.emit(t)
    if int(args[2]) == 1:
        e.text_submitted.emit(t)
