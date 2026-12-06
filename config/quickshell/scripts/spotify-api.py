#!/usr/bin/env python3
"""Spotify Web API helper for SpotifyCard / SpotifyBrowser.

Runs once per request and exits, so nothing stays resident. Prints one JSON
object on stdout: {"ok": true, ...} or {"ok": false, "error": "..."}.

Setup (once):
  1. https://developer.spotify.com/dashboard -> Create app
     Redirect URI: http://127.0.0.1:8898/callback   API: Web API
  2. spotify-api.py login <CLIENT_ID>    (opens the browser, PKCE, no secret)

Token lives in $XDG_STATE_HOME/quickshell/spotify.json, mode 600.
"""
import json, os, sys, time
import urllib.error, urllib.parse, urllib.request

STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "quickshell")
TOKEN = os.path.join(STATE, "spotify.json")
REDIRECT = "http://127.0.0.1:8898/callback"
SCOPES = ("user-read-playback-state user-modify-playback-state user-read-currently-playing "
          "playlist-read-private playlist-read-collaborative user-library-read user-library-modify "
          "user-read-recently-played user-top-read user-follow-read playlist-modify-private playlist-modify-public")
API = "https://api.spotify.com/v1"


def out(obj):
    print(json.dumps(obj, separators=(",", ":")))
    sys.exit(0)


def fail(msg):
    out({"ok": False, "error": msg})


def load():
    try:
        with open(TOKEN) as f:
            return json.load(f)
    except Exception:
        return None


def save(tok):
    os.makedirs(STATE, exist_ok=True)
    fd = os.open(TOKEN, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        json.dump(tok, f)


def post_token(data):
    req = urllib.request.Request("https://accounts.spotify.com/api/token",
                                 data=urllib.parse.urlencode(data).encode(),
                                 headers={"Content-Type": "application/x-www-form-urlencoded"})
    with urllib.request.urlopen(req, timeout=15) as r:
        return json.load(r)


def login(client_id):
    import base64, hashlib, http.server, secrets, subprocess
    verifier = secrets.token_urlsafe(64)
    challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
    state = secrets.token_urlsafe(16)
    url = "https://accounts.spotify.com/authorize?" + urllib.parse.urlencode({
        "client_id": client_id, "response_type": "code", "redirect_uri": REDIRECT,
        "code_challenge_method": "S256", "code_challenge": challenge, "scope": SCOPES, "state": state})
    got = {}

    class H(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            q = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
            if q.get("state", [""])[0] == state:
                got.update({k: v[0] for k, v in q.items()})
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.end_headers()
            self.wfile.write(b"<h2>Spotify connected. You can close this tab.</h2>")

        def log_message(self, *a):
            pass

    srv = http.server.HTTPServer(("127.0.0.1", 8898), H)
    srv.timeout = 180
    subprocess.Popen(["xdg-open", url], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    deadline = time.time() + 180
    while "code" not in got and "error" not in got and time.time() < deadline:
        srv.handle_request()
    srv.server_close()
    if "code" not in got:
        fail(got.get("error", "login timed out"))
    tok = post_token({"grant_type": "authorization_code", "code": got["code"], "redirect_uri": REDIRECT,
                      "client_id": client_id, "code_verifier": verifier})
    tok["client_id"] = client_id
    tok["expires_at"] = time.time() + tok.get("expires_in", 3600) - 60
    save(tok)
    out({"ok": True})


def token():
    tok = load()
    if not tok:
        fail("not-logged-in")
    if time.time() > tok.get("expires_at", 0):
        new = post_token({"grant_type": "refresh_token", "refresh_token": tok["refresh_token"],
                          "client_id": tok["client_id"]})
        tok["access_token"] = new["access_token"]
        tok["refresh_token"] = new.get("refresh_token", tok["refresh_token"])
        tok["expires_at"] = time.time() + new.get("expires_in", 3600) - 60
        save(tok)
    return tok["access_token"]


def call(method, path, params=None, body=None):
    url = path if path.startswith("http") else API + path
    if params:
        url += "?" + urllib.parse.urlencode(params)
    data = json.dumps(body).encode() if body is not None else (b"" if method in ("PUT", "POST") else None)
    req = urllib.request.Request(url, data=data, method=method,
                                 headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        try:
            msg = json.load(e)["error"]["message"]
        except Exception:
            msg = "HTTP %d" % e.code
        fail(msg)
    except Exception as e:
        fail(str(e))


# ---- trimming: keep only what the widget draws ----

def img(images):
    if not images:
        return ""
    images = sorted(images, key=lambda i: i.get("width") or 0)
    for i in images:
        if (i.get("width") or 0) >= 60:
            return i["url"]
    return images[-1]["url"]


def names(arr):
    return ", ".join(a["name"] for a in arr or [])


def track(t, ctx=""):
    if not t or t.get("type") not in (None, "track"):
        return None
    return {"kind": "track", "name": t["name"], "sub": names(t.get("artists")),
            "extra": (t.get("album") or {}).get("name", ""), "img": img((t.get("album") or {}).get("images")),
            "uri": t["uri"], "id": t.get("id"), "ms": t.get("duration_ms", 0), "ctx": ctx,
            "album_id": (t.get("album") or {}).get("id", ""),
            "artist_id": ((t.get("artists") or [{}])[0]).get("id", ""),
            "url": (t.get("external_urls") or {}).get("spotify", ""),
            "explicit": t.get("explicit", False)}


def playlist(p):
    if not p:
        return None
    return {"kind": "playlist", "name": p["name"], "sub": "by " + (p.get("owner") or {}).get("display_name", ""),
            "extra": "%d tracks" % ((p.get("tracks") or p.get("items") or {}).get("total", 0)),
            "img": img(p.get("images")), "uri": p["uri"], "id": p["id"],
            "owner": (p.get("owner") or {}).get("id", ""), "url": (p.get("external_urls") or {}).get("spotify", "")}


def album(a):
    return {"kind": "album", "name": a["name"], "sub": names(a.get("artists")),
            "extra": (a.get("release_date") or "")[:4], "img": img(a.get("images")), "uri": a["uri"], "id": a["id"],
            "artist_id": ((a.get("artists") or [{}])[0]).get("id", ""), "url": (a.get("external_urls") or {}).get("spotify", "")}


def artist(a):
    f = (a.get("followers") or {}).get("total")
    return {"kind": "artist", "name": a["name"], "sub": ", ".join((a.get("genres") or [])[:2]),
            "extra": ("{:,} followers".format(f) if f else ""), "img": img(a.get("images")),
            "uri": a["uri"], "id": a["id"], "url": (a.get("external_urls") or {}).get("spotify", "")}


def clean(items):
    return [i for i in items if i]


def device():
    devs = call("GET", "/me/player/devices").get("devices", [])
    # A browser tab first, then the browserless player, then whatever is active.
    for d in devs:
        if "web player" in d["name"].lower() or "helium" in d["name"].lower():
            return d["id"]
    for d in devs:
        if d["name"] == "Quickshell":
            return d["id"]
    for d in devs:
        if d.get("is_active"):
            return d["id"]
    return devs[0]["id"] if devs else None


def main():
    a = sys.argv[1:]
    if not a:
        fail("no command")
    cmd = a[0]

    if cmd == "login":
        if len(a) < 2:
            fail("usage: login CLIENT_ID")
        login(a[1])
    if cmd == "status":
        tok = load()
        if not tok:
            out({"ok": True, "logged": False})
        me = call("GET", "/me")
        out({"ok": True, "logged": True, "name": me.get("display_name", ""), "product": me.get("product", ""),
             "img": img(me.get("images"))})
    if cmd == "logout":
        try:
            os.remove(TOKEN)
        except FileNotFoundError:
            pass
        out({"ok": True})

    if cmd == "search":
        r = call("GET", "/search", {"q": a[1], "type": "track,artist,album,playlist", "limit": 10})
        items = []
        items += [artist(x) for x in (r.get("artists") or {}).get("items", [])[:3] if x]
        items += clean(track(x) for x in (r.get("tracks") or {}).get("items", []))
        items += [album(x) for x in (r.get("albums") or {}).get("items", [])[:5] if x]
        items += clean(playlist(x) for x in (r.get("playlists") or {}).get("items", [])[:5])
        out({"ok": True, "items": items})

    if cmd == "playlists":
        items = []
        url = "/me/playlists"
        params = {"limit": 50}
        while url and len(items) < 200:
            r = call("GET", url, params)
            items += clean(playlist(p) for p in r.get("items", []))
            url, params = r.get("next"), None
        out({"ok": True, "items": items})

    if cmd == "playlist":
        meta = call("GET", "/playlists/" + a[1], {"fields": "name,uri,images,owner(display_name),description,followers(total)"})
        # Every track (up to 1000), newest added first.
        raw, url, params = [], "/playlists/%s/tracks" % a[1], {"limit": 100}
        while url and len(raw) < 1000:
            r = call("GET", url, params)
            raw += r.get("items", [])
            url, params = r.get("next"), None
        raw.sort(key=lambda x: x.get("added_at") or "", reverse=True)
        items = clean(track(x.get("track") or x.get("item"), meta["uri"]) for x in raw)
        out({"ok": True, "title": meta["name"], "sub": (meta.get("owner") or {}).get("display_name", ""),
             "desc": meta.get("description", ""), "img": img(meta.get("images")), "uri": meta["uri"], "items": items})

    if cmd == "album":
        r = call("GET", "/albums/" + a[1])
        items = []
        for t in r["tracks"]["items"]:
            t["album"] = {"name": r["name"], "images": r["images"]}
            items.append(track(t, r["uri"]))
        out({"ok": True, "title": r["name"], "sub": names(r["artists"]), "desc": r.get("release_date", ""),
             "img": img(r["images"]), "uri": r["uri"], "items": clean(items)})

    if cmd == "artist":
        ar = call("GET", "/artists/" + a[1])
        top = call("GET", "/artists/%s/top-tracks" % a[1]).get("tracks", [])
        albs = call("GET", "/artists/%s/albums" % a[1], {"include_groups": "album,single", "limit": 20}).get("items", [])
        out({"ok": True, "title": ar["name"], "sub": ", ".join(ar.get("genres", [])[:3]), "desc": artist(ar)["extra"],
             "img": img(ar.get("images")), "uri": ar["uri"],
             "items": clean(track(t) for t in top) + [album(x) for x in albs]})

    if cmd == "liked":
        r = call("GET", "/me/tracks", {"limit": 50, "offset": int(a[1]) if len(a) > 1 else 0})
        out({"ok": True, "total": r.get("total", 0), "items": clean(track(x["track"]) for x in r.get("items", []))})

    if cmd == "recent":
        r = call("GET", "/me/player/recently-played", {"limit": 50})
        out({"ok": True, "items": clean(track(x["track"]) for x in r.get("items", []))})

    if cmd == "top":
        kind, rng = a[1], a[2] if len(a) > 2 else "short_term"
        r = call("GET", "/me/top/" + kind, {"limit": 50, "time_range": rng})
        f = artist if kind == "artists" else track
        out({"ok": True, "items": clean(f(x) for x in r.get("items", []))})

    if cmd == "albums":
        r = call("GET", "/me/albums", {"limit": 50})
        out({"ok": True, "items": [album(x["album"]) for x in r.get("items", [])]})

    if cmd == "artists":
        r = call("GET", "/me/following", {"type": "artist", "limit": 50})
        out({"ok": True, "items": [artist(x) for x in (r.get("artists") or {}).get("items", [])]})

    if cmd == "queue":
        r = call("GET", "/me/player/queue")
        items = clean(track(x) for x in r.get("queue", [])[:30])
        for n, it in enumerate(items, 1):
            it["qpos"] = n
        cur = track(r.get("currently_playing"))
        out({"ok": True, "items": ([dict(cur, now=True)] if cur else []) + items})

    if cmd == "play":
        # play URI [CONTEXT]: a track inside a context, a context, or a lone track
        uri, ctx = a[1], (a[2] if len(a) > 2 else "")
        if uri.startswith("spotify:track:"):
            body = {"context_uri": ctx, "offset": {"uri": uri}} if ctx else {"uris": [uri]}
        else:
            body = {"context_uri": uri}
        dev = device()
        call("PUT", "/me/player/play", {"device_id": dev} if dev else None, body)
        out({"ok": True})

    if cmd == "enqueue":
        dev = device()
        p = {"uri": a[1]}
        if dev:
            p["device_id"] = dev
        call("POST", "/me/player/queue", p)
        out({"ok": True})

    if cmd == "save":
        call("PUT", "/me/tracks", {"ids": a[1]})
        out({"ok": True})

    if cmd == "unsave":
        call("DELETE", "/me/tracks", {"ids": a[1]})
        out({"ok": True})

    if cmd == "addto":
        call("POST", "/playlists/%s/tracks" % a[1], None, {"uris": [a[2]]})
        out({"ok": True})

    if cmd == "mine":
        me = call("GET", "/me")["id"]
        items, url, params = [], "/me/playlists", {"limit": 50}
        while url and len(items) < 200:
            r = call("GET", url, params)
            items += [playlist(p) for p in r.get("items", []) if p and (p.get("owner") or {}).get("id") == me]
            url, params = r.get("next"), None
        out({"ok": True, "items": items})

    if cmd == "saved":
        out({"ok": True, "saved": bool(call("GET", "/me/tracks/contains", {"ids": a[1]})[0])})

    if cmd == "now":
        r = call("GET", "/me/player")
        if not r:
            out({"ok": True, "playing": False})
        it = r.get("item") or {}
        ctx = (r.get("context") or {}).get("uri") or ""
        kind, _, cid = ctx.partition(":")[2].partition(":")
        name = ""
        if kind == "playlist":
            name = call("GET", "/playlists/" + cid, {"fields": "name"}).get("name", "")
        elif kind == "album":
            name = (it.get("album") or {}).get("name", "")
        elif kind == "artist":
            name = call("GET", "/artists/" + cid).get("name", "")
        elif kind == "collection":
            kind, name = "liked", "Liked Songs"
        out({"artist_id": ((it.get("artists") or [{}])[0]).get("id", ""),
             "album_id": (it.get("album") or {}).get("id", ""),
             "ctx_kind": kind, "ctx_id": cid, "ctx_name": name,"ok": True, "shuffle": r.get("shuffle_state", False), "repeat": r.get("repeat_state", "off"),
             "device": (r.get("device") or {}).get("name", ""), "id": it.get("id", ""),
             "uri": it.get("uri", ""), "popularity": it.get("popularity", 0),
             "context": ((r.get("context") or {}).get("uri") or "")})

    if cmd == "skip":
        dev = device()
        for _ in range(int(a[1])):
            call("POST", "/me/player/next", {"device_id": dev} if dev else None)
        out({"ok": True})

    if cmd == "devices":
        out({"ok": True, "items": [{"id": d["id"], "name": d["name"], "active": d.get("is_active", False),
                                    "type": d.get("type", "")} for d in call("GET", "/me/player/devices").get("devices", [])]})

    if cmd == "transfer":
        call("PUT", "/me/player", None, {"device_ids": [a[1]], "play": True})
        out({"ok": True})

    if cmd == "shuffle":
        call("PUT", "/me/player/shuffle", {"state": a[1]})
        out({"ok": True})

    if cmd == "repeat":
        call("PUT", "/me/player/repeat", {"state": a[1]})
        out({"ok": True})

    fail("unknown command " + cmd)


if __name__ == "__main__":
    try:
        main()
    except SystemExit:
        raise
    except Exception as e:
        fail(str(e))
