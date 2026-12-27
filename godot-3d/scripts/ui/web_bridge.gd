class_name WebBridge
extends RefCounted

# Everything that talks to the page around the canvas. On desktop each call
# falls back to something harmless.

# Not the key of the 2D client: one tab can visit both.
const _SESSION_KEY: String = "mcm.godot.session"
const _SESSION_FIELDS: PackedStringArray = ["roomCode", "playerId", "rejoinToken"]


static func active() -> bool:
	return OS.has_feature("web")


static func origin() -> String:
	return str(JavaScriptBridge.eval("window.location.origin", true)) if active() else ""


static func query_param(name: String) -> String:
	if not active():
		return ""
	var js: String = "new URLSearchParams(window.location.search).get(%s) || ''" % JSON.stringify(name)
	return str(JavaScriptBridge.eval(js, true))


static func invite_link(http_base: String, code: String) -> String:
	var base: String = origin() if active() else http_base
	return "%s/godot/?room=%s" % [base, code.uri_encode()]


# Keeps the room in the address bar, so a reload or a shared tab finds back.
static func remember_room(code: String) -> void:
	if not active():
		return
	var query: String = "?room=%s" % code.uri_encode() if code != "" else ""
	JavaScriptBridge.eval(
		"window.history.replaceState(null, '', window.location.pathname + %s)" % JSON.stringify(query), true
	)


# The seat of this tab: survives a reload, not the tab, and no other tab sees
# it. Nothing of this happens outside the browser.
static func keep_session(session: Dictionary) -> void:
	if not active():
		return
	var js: String = "sessionStorage.removeItem('%s')" % _SESSION_KEY
	if not session.is_empty():
		var seat: Dictionary = {}
		for key: String in _SESSION_FIELDS:
			seat[key] = str(session.get(key, ""))
		js = "sessionStorage.setItem('%s', %s)" % [_SESSION_KEY, JSON.stringify(JSON.stringify(seat))]
	JavaScriptBridge.eval("try { %s } catch (e) {}" % js, true)


static func kept_session() -> Dictionary:
	if not active():
		return {}
	var raw: Variant = JavaScriptBridge.eval(
		"(function () { try { return sessionStorage.getItem('%s') || ''; } catch (e) { return ''; } })()" % _SESSION_KEY, true
	)
	return parse_session(str(raw), query_param("room"))


# Only a complete seat counts, and an invitation into another room beats it.
static func parse_session(raw: String, invited_to: String) -> Dictionary:
	var parser: JSON = JSON.new()
	if raw == "" or parser.parse(raw) != OK or typeof(parser.data) != TYPE_DICTIONARY:
		return {}
	var seat: Dictionary = {}
	for key: String in _SESSION_FIELDS:
		seat[key] = str((parser.data as Dictionary).get(key, ""))
		if seat[key] == "":
			return {}
	if invited_to != "" and invited_to.to_upper() != str(seat["roomCode"]).to_upper():
		return {}
	return seat


# Shaders the page still compiles, see glQueue in web/shell.html. Whatever needs
# them is left out of the picture until then.
static func shaders_pending() -> int:
	if not active():
		return 0
	return int(JavaScriptBridge.eval("typeof glQueue === 'object' ? glQueue.pending() : 0", true))


# Upper limit for the pixels of the canvas, see mcmScreen in web/shell.html.
static func limit_pixels(count: int) -> void:
	if active():
		JavaScriptBridge.eval("if (typeof mcmScreen === 'object') mcmScreen.pixels = %d" % count, true)


# Graphics that share memory and power with the processor, as in most laptops.
static func weak_graphics() -> bool:
	return active() and bool(JavaScriptBridge.eval("typeof mcmScreen === 'object' && mcmScreen.weak", true))


static func copy(content: String) -> void:
	if not active():
		DisplayServer.clipboard_set(content)
		return
	JavaScriptBridge.eval("""
		(function (t) {
			function old() {
				var a = document.createElement('textarea');
				a.value = t; a.style.position = 'fixed'; a.style.opacity = '0';
				document.body.appendChild(a); a.select();
				try { document.execCommand('copy'); } catch (e) {}
				a.remove();
				var c = document.getElementById('canvas'); if (c) c.focus();
			}
			if (navigator.clipboard && window.isSecureContext) navigator.clipboard.writeText(t).catch(old); else old();
		})(%s)""" % JSON.stringify(content), true)


static func touch_device() -> bool:
	if OS.has_feature("web_android") or OS.has_feature("web_ios") or OS.has_feature("mobile"):
		return true
	return false
