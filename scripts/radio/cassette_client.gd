extends Node
## Cassette radio API client (docs/radio-contract.md §1–2).
##
## Every call is a coroutine returning `{"code": int, "body": Variant, "raw": PackedByteArray}`
## (`code` 0 = network error). Uses one short-lived HTTPRequest per call, so it runs the same in
## the browser (fetch; CORS handled by Cassette), on desktop and in the headless relay.
##
## Pairing on the web: the "Accendi Radio" click must open the Cassette tab itself or the popup
## blocker eats it, and a backgrounded game tab stops running GDScript (no requestAnimationFrame),
## so `web_begin_pair()` does window.open + the pair POST entirely in JavaScript within the click;
## GDScript then picks the result up with `web_pair_result()`.

const DEFAULT_URL := "https://cassette.davideghiotto.it"
const TIMEOUT := 15.0

var base_url := DEFAULT_URL


func _init(url := "") -> void:
	if not url.is_empty():
		base_url = url.strip_edges().trim_suffix("/")


# --- API ----------------------------------------------------------------------

func pair() -> Dictionary:
	return await _json("POST", "/api/radio/pair", "", {"app": "ciamioncino", "label": "Ciamioncino"})


func claim(poll_token: String) -> Dictionary:
	return await _json("POST", "/api/radio/pair/claim", "", {"pollToken": poll_token})


func station(token: String) -> Dictionary:
	return await _json("GET", "/api/radio/station", token)


func play(token: String, track_id: String) -> Dictionary:
	return await _json("GET", "/api/radio/tracks/%s/play" % track_id.uri_encode(), token)


## Raw GET of an absolute URL (artwork). body = null, raw = bytes.
func fetch_bytes(url: String, limit := 4 * 1024 * 1024) -> Dictionary:
	return await _request("GET", url, PackedStringArray(), "", limit)


# --- browser helpers ------------------------------------------------------------

## Web only, call from the click handler: opens a tab (placeholder until the code arrives)
## and POSTs /pair from JS. Returns false when not on the web.
func web_begin_pair() -> bool:
	if not OS.has_feature("web"):
		return false
	var js := """
(function(base){
  const st = window.ciamPair = {state: 'pending', popup: false, data: null, err: ''};
  let w = null;
  try { w = window.open('', '_blank'); } catch (e) { w = null; }
  if (w) {
    st.popup = true;
    try {
      w.document.title = 'Cassette';
      w.document.body.style.cssText = 'font-family:system-ui;background:#f7eedc;color:#4a3426;display:grid;place-items:center;height:90vh;margin:0';
      w.document.body.textContent = 'Apro Cassette…';
    } catch (e) {}
  }
  fetch(base + '/api/radio/pair', {method: 'POST', headers: {'Content-Type': 'application/json'},
      body: JSON.stringify({app: 'ciamioncino', label: 'Ciamioncino'})})
    .then(r => r.ok ? r.json() : Promise.reject(new Error('HTTP ' + r.status)))
    .then(j => {
      st.data = JSON.stringify(j); st.state = 'ok';
      if (w && !w.closed) { try { w.opener = null; } catch (e) {} w.location.href = j.approveUrl; }
    })
    .catch(e => { st.state = 'error'; st.err = String(e); if (w && !w.closed) w.close(); });
})(%s);
""" % JSON.stringify(base_url)
	JavaScriptBridge.eval(js, true)
	return true


## {"state": "pending"|"ok"|"error"|"none", "popup": bool, "data": Dictionary, "err": String}
func web_pair_result() -> Dictionary:
	var s: Variant = JavaScriptBridge.eval("window.ciamPair ? JSON.stringify(window.ciamPair) : ''", true)
	if typeof(s) != TYPE_STRING or str(s).is_empty():
		return {"state": "none"}
	var d: Variant = JSON.parse_string(str(s))
	if typeof(d) != TYPE_DICTIONARY:
		return {"state": "none"}
	var out: Dictionary = d
	var data: Variant = JSON.parse_string(str(out.get("data", ""))) if out.get("data") != null else null
	out["data"] = data if typeof(data) == TYPE_DICTIONARY else {}
	return out


## Opens a URL in a new tab (web: must run inside a click/key handler) or the system browser.
static func open_url(url: String) -> void:
	if not (url.begins_with("https://") or url.begins_with("http://")):
		return
	if OS.has_feature("web"):
		JavaScriptBridge.eval("(function(u){const w=window.open(u,'_blank');if(w){try{w.opener=null}catch(e){}}})(%s)" % JSON.stringify(url), true)
	else:
		OS.shell_open(url)


# --- plumbing -------------------------------------------------------------------

func _json(method: String, path: String, token: String, body: Variant = null) -> Dictionary:
	var headers := PackedStringArray(["Accept: application/json"])
	if not token.is_empty():
		headers.append("Authorization: Bearer " + token)
	var data := ""
	if body != null:
		headers.append("Content-Type: application/json")
		data = JSON.stringify(body)
	var r := await _request(method, base_url + path, headers, data, 2 * 1024 * 1024)
	var raw: PackedByteArray = r.raw
	if raw.size() > 0:
		r.body = JSON.parse_string(raw.get_string_from_utf8())
	return r


func _request(method: String, url: String, headers: PackedStringArray, data: String, limit: int) -> Dictionary:
	var out := {"code": 0, "body": null, "raw": PackedByteArray(), "error": ""}
	if not is_inside_tree():
		out.error = "not in tree"
		return out
	var req := HTTPRequest.new()
	req.timeout = TIMEOUT
	req.body_size_limit = limit
	add_child(req)
	var m := HTTPClient.METHOD_POST if method == "POST" else HTTPClient.METHOD_GET
	var err := req.request(url, headers, m, data)
	if err != OK:
		req.queue_free()
		out.error = error_string(err)
		return out
	var res: Array = await req.request_completed
	req.queue_free()
	if res[0] != HTTPRequest.RESULT_SUCCESS:
		out.error = "result %d" % res[0]
		return out
	out.code = res[1]
	out.raw = res[3]
	return out
