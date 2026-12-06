class_name AiModelDownloader
extends RefCounted
## Model acquisition + backend management for the model picker.
##   * detect_backends(): which of ollama / llama-server / mlx are installed and running
##   * ollama_pull(tag): POST /api/pull with streaming progress
##   * download_gguf(entry): resumable HTTP download from Hugging Face to user://models/
##   * spawn_llama_server(gguf_path): start llama-server on a free port, wait for /health
##   * ensure(entry, backend): do whatever is needed and return a controller config
## All network calls are non-blocking coroutines (see AiHttp).

signal progress(id: String, done_bytes: int, total_bytes: int, status: String)
signal finished(id: String, ok: bool, error: String)

const _Http = preload("res://ai/net/ai_http.gd")
const _Catalog = preload("res://ai/model_catalog.gd")

const HF_BASE := "https://huggingface.co"
const SEARCH_PATHS := ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "~/.local/bin"]

var catalog = _Catalog.new()
var ollama_url := "http://127.0.0.1:11434"
var cancelled := false
var spawned_pids: Array = []


func cancel() -> void:
	cancelled = true


# ---------------------------------------------------------------------------
# Detection
# ---------------------------------------------------------------------------

static func find_executable(names: Array) -> String:
	var dirs: Array = []
	for d in OS.get_environment("PATH").split(":" if OS.get_name() != "Windows" else ";", false):
		dirs.append(d)
	for d in SEARCH_PATHS:
		dirs.append(String(d).replace("~", OS.get_environment("HOME")))
	for d in dirs:
		for n in names:
			var p := "%s/%s" % [d, n]
			if FileAccess.file_exists(p):
				return p
			if OS.get_name() == "Windows" and FileAccess.file_exists(p + ".exe"):
				return p + ".exe"
	return ""


## Returns {"ollama": {installed, running, version, models[]}, "llama_server": {installed, path, running, url},
##          "mlx": {installed, path, running, url}}
func detect_backends(llama_url: String = "http://127.0.0.1:8080", mlx_url: String = "http://127.0.0.1:8081") -> Dictionary:
	var out := {}
	var ol := {"installed": find_executable(["ollama"]) != "", "running": false, "version": "", "models": [], "url": ollama_url}
	var v: Dictionary = await _Http.get_json(_Http.join_url(ollama_url, "/api/version"), 1500)
	if v.ok and typeof(v.json) == TYPE_DICTIONARY:
		ol.running = true
		ol.version = String(v.json.get("version", ""))
		var tags: Dictionary = await _Http.get_json(_Http.join_url(ollama_url, "/api/tags"), 3000)
		if tags.ok and typeof(tags.json) == TYPE_DICTIONARY:
			for m in tags.json.get("models", []):
				ol.models.append(String(m.get("name", "")))
	out["ollama"] = ol
	var lp := find_executable(["llama-server"])
	var lh: Dictionary = await _Http.get_json(_Http.join_url(llama_url, "/health"), 1500)
	out["llama_server"] = {"installed": lp != "", "path": lp, "running": lh.ok, "url": llama_url}
	var mp := find_executable(["mlx_lm.server"])
	var mh: Dictionary = await _Http.get_json(_Http.join_url(mlx_url, "/v1/models"), 1500)
	out["mlx"] = {"installed": mp != "", "path": mp, "running": mh.ok, "url": mlx_url}
	return out


# ---------------------------------------------------------------------------
# Ollama
# ---------------------------------------------------------------------------

func ollama_has(tag: String) -> bool:
	var tags: Dictionary = await _Http.get_json(_Http.join_url(ollama_url, "/api/tags"), 3000)
	if not tags.ok or typeof(tags.json) != TYPE_DICTIONARY:
		return false
	for m in tags.json.get("models", []):
		var n := String(m.get("name", ""))
		if n == tag or n == tag + ":latest":
			return true
	return false


## Streams /api/pull progress. Returns {"ok", "error"}.
func ollama_pull(tag: String, timeout_ms: int = 3600000) -> Dictionary:
	cancelled = false
	var st := {"error": "", "success": false}
	var on_line := func(line: String) -> void:
		var ev: Variant = _Http.parse_json(line)
		if typeof(ev) != TYPE_DICTIONARY:
			return
		if ev.has("error"):
			st.error = String(ev.error)
			return
		var status := String(ev.get("status", ""))
		progress.emit(tag, int(ev.get("completed", 0)), int(ev.get("total", 0)), status)
		if status == "success":
			st.success = true
	var r: Dictionary = await _Http.post_json(_Http.join_url(ollama_url, "/api/pull"), {"model": tag, "stream": true},
		timeout_ms, PackedStringArray(), {"on_line": on_line, "should_abort": func() -> bool: return cancelled})
	var ok: bool = r.ok and st.success
	var err: String = st.error if st.error != "" else ("" if ok else String(r.error))
	finished.emit(tag, ok, err)
	return {"ok": ok, "error": err}


# ---------------------------------------------------------------------------
# GGUF download (resumable)
# ---------------------------------------------------------------------------

## Downloads every file of entry.hf into user://models/<repo>/ . Partial files are
## kept as *.part and resumed with an HTTP Range request.
func download_gguf(entry: Dictionary, timeout_ms: int = 6 * 3600000) -> Dictionary:
	cancelled = false
	if not entry.has("hf"):
		return {"ok": false, "error": "no_hf_source"}
	if entry.get("placeholder", false):
		var e0 := "placeholder model (repo %s not published yet)" % entry.hf.repo
		finished.emit(entry.id, false, e0)
		return {"ok": false, "error": e0}
	var files: Array = entry.hf.get("files", [entry.hf.file])
	var dir := "%s/%s" % [_Catalog.MODELS_DIR, _Catalog._slug(entry.hf.repo)]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var grand_total := int(entry.hf.get("size_bytes", 0))
	var done_before := 0
	for f in files:
		var url := "%s/%s/resolve/main/%s" % [HF_BASE, entry.hf.repo, String(f).uri_encode().replace("%2F", "/")]
		var r := await download_file(url, "%s/%s" % [dir, f], entry.id, done_before, grand_total, timeout_ms)
		if not r.ok:
			finished.emit(entry.id, false, r.error)
			return r
		done_before += int(r.bytes)
	finished.emit(entry.id, true, "")
	return {"ok": true, "path": "%s/%s" % [dir, files[0]], "error": ""}


func download_file(url: String, dest: String, id: String = "", offset_done: int = 0, grand_total: int = 0,
		timeout_ms: int = 6 * 3600000) -> Dictionary:
	if FileAccess.file_exists(dest):
		var f0 := FileAccess.open(dest, FileAccess.READ)
		var n0 := f0.get_length()
		f0.close()
		return {"ok": true, "bytes": n0, "error": ""}
	var part := dest + ".part"
	var have := 0
	if FileAccess.file_exists(part):
		var fp := FileAccess.open(part, FileAccess.READ)
		have = fp.get_length()
		fp.close()
	var headers := PackedStringArray(["User-Agent: neon-brass-game"])
	if have > 0:
		headers.append("Range: bytes=%d-" % have)
	var token := OS.get_environment("HF_TOKEN")
	if token != "":
		headers.append("Authorization: Bearer " + token)
	var st := {"file": null, "written": have, "total": 0, "last_emit": 0, "error": ""}
	var on_headers := func(status: int, hd: Dictionary) -> void:
		if status == 206:
			st.file = FileAccess.open(part, FileAccess.READ_WRITE)
			st.file.seek_end()
			var cr := String(hd.get("content-range", ""))
			st.total = int(cr.get_slice("/", 1)) if cr.contains("/") else have + int(hd.get("content-length", "0"))
		elif status == 200:
			# Server ignored Range (or fresh download): start over.
			st.file = FileAccess.open(part, FileAccess.WRITE)
			st.written = 0
			st.total = int(hd.get("content-length", "0"))
		elif status == 416:
			st.total = have  # already complete
	var on_chunk := func(chunk: PackedByteArray) -> void:
		if st.file == null:
			return
		st.file.store_buffer(chunk)
		st.written += chunk.size()
		var now := Time.get_ticks_msec()
		if now - int(st.last_emit) > 250:
			st.last_emit = now
			var tot: int = grand_total if grand_total > 0 else int(st.total)
			progress.emit(id, offset_done + int(st.written), tot, "downloading")
	var r: Dictionary = await _Http.request(HTTPClient.METHOD_GET, url, headers, "",
		{"timeout_ms": timeout_ms, "on_headers": on_headers, "on_chunk": on_chunk,
		"should_abort": func() -> bool: return cancelled, "read_chunk_size": 1 << 20})
	if st.file != null:
		st.file.flush()
		st.file.close()
	if r.status == 416 or (r.ok and (int(st.total) == 0 or int(st.written) >= int(st.total))):
		DirAccess.rename_absolute(ProjectSettings.globalize_path(part), ProjectSettings.globalize_path(dest))
		return {"ok": true, "bytes": int(st.written), "error": ""}
	var err := String(r.error)
	if r.ok:
		err = "incomplete (%d/%d bytes); call again to resume" % [st.written, st.total]
	return {"ok": false, "bytes": int(st.written), "error": err}


# ---------------------------------------------------------------------------
# llama-server process
# ---------------------------------------------------------------------------

static func free_port(start: int = 8080, end: int = 8199) -> int:
	for p in range(start, end + 1):
		var s := TCPServer.new()
		if s.listen(p, "127.0.0.1") == OK:
			s.stop()
			return p
	return -1


## Starts llama-server for a GGUF (user:// or absolute path). Waits until /health is OK.
## Returns {"ok", "pid", "port", "base_url", "error"}.
func spawn_llama_server(gguf_path: String, port: int = 0, ctx_size: int = 8192, extra_args: Array = [],
		wait_ms: int = 180000) -> Dictionary:
	var bin := find_executable(["llama-server"])
	if bin == "":
		return {"ok": false, "error": "llama-server not found in PATH"}
	if port <= 0:
		port = free_port()
	var abs_path := ProjectSettings.globalize_path(gguf_path) if gguf_path.begins_with("user://") or gguf_path.begins_with("res://") else gguf_path
	# --log-disable keeps the server's logs off our stdout (the runner prints a JSON summary there).
	var args := ["-m", abs_path, "--host", "127.0.0.1", "--port", str(port), "-c", str(ctx_size), "--jinja", "--log-disable"]
	args.append_array(extra_args)
	var pid := OS.create_process(bin, args)
	if pid <= 0:
		return {"ok": false, "error": "create_process failed"}
	spawned_pids.append(pid)
	var url := "http://127.0.0.1:%d" % port
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < wait_ms:
		if not OS.is_process_running(pid):
			return {"ok": false, "pid": pid, "error": "llama-server exited (bad model path or port in use?)"}
		var h: Dictionary = await _Http.get_json(url + "/health", 1000)
		if h.ok:
			return {"ok": true, "pid": pid, "port": port, "base_url": url, "error": ""}
		var tree := Engine.get_main_loop() as SceneTree
		if tree:
			await tree.create_timer(0.5).timeout
	return {"ok": false, "pid": pid, "error": "llama-server did not become healthy in time"}


func stop_spawned() -> void:
	for pid in spawned_pids:
		if OS.is_process_running(pid):
			OS.kill(pid)
	spawned_pids.clear()


## High level: make `entry` usable on `backend`; returns a §6 controller config or {"error"}.
func ensure(entry: Dictionary, backend: String = "ollama") -> Dictionary:
	match backend:
		"ollama":
			var tag := String(entry.get("ollama", ""))
			if tag == "":
				return {"error": "no ollama tag for " + entry.id}
			if not await ollama_has(tag):
				var r := await ollama_pull(tag)
				if not r.ok:
					return {"error": r.error}
			return catalog.controller_config(entry.id, "ollama", ollama_url)
		"llama_server":
			var d := await download_gguf(entry)
			if not d.ok:
				return {"error": d.error}
			var s := await spawn_llama_server(d.path)
			if not s.ok:
				return {"error": s.error}
			var cfg: Dictionary = catalog.controller_config(entry.id, "llama_server", s.base_url)
			cfg["server_pid"] = s.pid
			return cfg
	return {"error": "unsupported backend " + backend}
