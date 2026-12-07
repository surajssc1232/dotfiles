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
          "user-read-recently-played user-top-read user-follow-read playlist-modify-private playlist-modify-public "
          "streaming user-read-email user-read-private")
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


PLAYER_PORT = 8899
IDLE_MIN = 10
# Spotify's official Web Playback SDK, alone on a blank page: a playback-only
# Connect device without the whole web player app around it.
PLAYER_PAGE = """<!doctype html><meta charset="utf-8"><title>Quickshell player</title><body><script>
const log = m => fetch("/log?m=" + encodeURIComponent(m));
window.onerror = (m, src, line) => log("js error: " + m + " @" + src + ":" + line);
window.onunhandledrejection = e => log("rejected: " + (e.reason && e.reason.message || e.reason));
log("page loaded, EME " + !!navigator.requestMediaKeySystemAccess);
let active = Date.now();
window.onSpotifyWebPlaybackSDKReady = () => {
  log("sdk ready");
  const p = new Spotify.Player({ name: "Quickshell", volume: 1,
    getOAuthToken: cb => log("token asked") && fetch("/token").then(r => r.json()).then(j => cb(j.token)) });
  for (const e of ["initialization_error", "authentication_error", "account_error", "playback_error"])
    p.addListener(e, x => log(e + ": " + x.message));
  p.addListener("ready", () => log("ready"));
  // Publish the song over MPRIS (via the Media Session API) so the card and
  // media keys see the real track, and let MPRIS controls drive the SDK.
  const ms = navigator.mediaSession;
  let lastId = "";
  // Chromium reads MPRIS details from the frame that owns a media element;
  // the SDK's audio lives in its own frame, so keep a silent one in this page.
  const wav = new Uint8Array(44 + 8000).fill(128);
  const hdr = "RIFF____WAVEfmt ____\\x01\\x00\\x01\\x00@\\x1f\\x00\\x00@\\x1f\\x00\\x00\\x01\\x00\\x08\\x00data____";
  for (let i = 0; i < 44; i++) wav[i] = hdr.charCodeAt(i);
  const dv = new DataView(wav.buffer);
  dv.setUint32(4, 36 + 8000, true); dv.setUint32(16, 16, true); dv.setUint32(40, 8000, true);
  const quiet = new Audio(URL.createObjectURL(new Blob([wav], { type: "audio/wav" })));
  quiet.loop = true;
  document.body.appendChild(quiet);
  p.addListener("player_state_changed", s => {
    if (!s) { ms.playbackState = "none"; return; }
    if (!s.paused) active = Date.now();
    const t = s.track_window.current_track;
    if (t && t.id !== lastId) {
      lastId = t.id;
      ms.metadata = new MediaMetadata({ title: t.name, artist: t.artists.map(a => a.name).join(", "),
        album: t.album.name, artwork: t.album.images.map(i => ({ src: i.url, sizes: (i.width || 300) + "x" + (i.height || 300) })) });
    }
    ms.playbackState = s.paused ? "paused" : "playing";
    if (s.paused) quiet.pause(); else quiet.play().catch(e => log("quiet: " + e.message));
    try { ms.setPositionState({ duration: s.duration / 1000, position: Math.min(s.position, s.duration) / 1000, playbackRate: 1 }); } catch (e) {}
  });
  ms.setActionHandler("play", () => p.resume());
  ms.setActionHandler("pause", () => p.pause());
  ms.setActionHandler("nexttrack", () => p.nextTrack());
  ms.setActionHandler("previoustrack", () => p.previousTrack());
  ms.setActionHandler("seekto", d => p.seek(Math.round(d.seekTime * 1000)));
  p.connect().then(ok => log("connect " + ok));
  // Quit after a while without playing here, so it only costs RAM while in use.
  setInterval(async () => {
    const s = await p.getCurrentState();
    if (s && !s.paused) active = Date.now();
    else if (Date.now() - active > %d * 60000) fetch("/quit");
  }, 30000);
};
</script><script src="https://sdk.scdn.co/spotify-player.js" onerror="log('sdk script failed')" onload="log('sdk script loaded')"></script>""" % IDLE_MIN


def serve():
    import http.server, subprocess
    logf = os.path.join(STATE, "spotify-player.log")
    host = "127.0.0.1:%d" % PLAYER_PORT

    class H(http.server.BaseHTTPRequestHandler):
        def send(self, body, ctype):
            self.send_response(200)
            self.send_header("Content-Type", ctype)
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body.encode())

        def do_GET(self):
            # Only the page this server hands out may ask for the token.
            if self.headers.get("Host") != host:
                self.send_error(403)
                return
            path, _, q = self.path.partition("?")
            if path == "/":
                self.send(PLAYER_PAGE, "text/html")
            elif path == "/token":
                try:
                    self.send(json.dumps({"token": token()}), "application/json")
                except SystemExit:
                    self.send_error(500)
            elif path == "/log":
                with open(logf, "a") as f:
                    f.write(time.strftime("%H:%M:%S ") + urllib.parse.parse_qs(q).get("m", [""])[0][:300] + "\n")
                self.send("", "text/plain")
            elif path == "/quit":
                self.send("", "text/plain")
                subprocess.Popen(["bash", PLAYER, "stop"])
            else:
                self.send_error(404)

        def log_message(self, *a):
            pass

    srv = http.server.HTTPServer(("127.0.0.1", PLAYER_PORT), H)
    with open(os.path.join(STATE, "spotify-player.pid"), "w") as f:
        f.write(str(os.getpid()))
    srv.serve_forever()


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


MIXES = os.path.join(STATE, "spotify-mixes.json")


def mixes_load():
    try:
        with open(MIXES) as f:
            return json.load(f)
    except Exception:
        return {}


def remember_mixes(uris):
    """Note every Spotify-made mix or station among these context URIs.
    Names and covers come from the public embed card, fetched once each."""
    mem = mixes_load()
    changed = False
    now = time.time()
    for i, uri in enumerate(uris):
        if not uri or not uri.startswith("spotify:playlist:37i9dQZ"):
            continue
        cid = uri.split(":")[-1]
        e = mem.get(cid)
        if not e:
            try:
                with urllib.request.urlopen("https://open.spotify.com/oembed?url=" + uri, timeout=8) as r:
                    o = json.load(r)
            except Exception:
                continue
            if not o.get("title"):
                continue
            e = mem[cid] = {"name": o["title"], "img": o.get("thumbnail_url", "")}
        # Earlier in the list = played more recently.
        seen = now - i
        if e.get("last", 0) < seen:
            e["last"] = seen
            changed = True
    if changed:
        os.makedirs(STATE, exist_ok=True)
        with open(MIXES, "w") as f:
            json.dump(mem, f)
    return mem


def helium_mixes():
    """Spotify mix / station links from Helium's history, newest first.
    Only rows for open.spotify.com/playlist/37i9dQZ… are read. The database
    is locked while Helium runs, so a private copy is read and removed."""
    import glob, re, shutil, sqlite3, tempfile
    found = []
    for h in glob.glob(os.path.expanduser("~/.config/net.imput.helium/*/History")):
        fd, tmp = tempfile.mkstemp(suffix=".db")
        os.close(fd)
        try:
            shutil.copyfile(h, tmp)
            c = sqlite3.connect(tmp)
            rows = c.execute("select url from urls where url like 'https://open.spotify.com/playlist/37i9dQZ%' "
                             "order by last_visit_time desc limit 200").fetchall()
            c.close()
        except Exception:
            rows = []
        finally:
            os.remove(tmp)
        for (url,) in rows:
            m = re.search(r"playlist/(37i9dQZ\w+)", url)
            if m and "spotify:playlist:" + m.group(1) not in found:
                found.append("spotify:playlist:" + m.group(1))
    return found


def mix_items(mem, stations):
    out_ = []
    for cid, e in sorted(mem.items(), key=lambda kv: -kv[1].get("last", 0)):
        is_station = "radio" in e["name"].lower()
        if is_station != stations:
            continue
        out_.append({"kind": "playlist", "name": e["name"], "sub": "Station" if stations else "Made for you",
                     "extra": "", "img": e.get("img", ""), "uri": "spotify:playlist:" + cid, "id": cid,
                     "url": "https://open.spotify.com/playlist/" + cid})
    return out_


def radio(seed_id):
    """About 30 songs to follow a single track: the artist's best, their
    collaborators', a few of your own favourites by related artists, and the
    genre. Spotify's recommendation API is closed to apps, so this is ours."""
    import random
    from concurrent.futures import ThreadPoolExecutor
    seed = call("GET", "/tracks/" + seed_id)
    main = (seed.get("artists") or [{}])[0]
    tok = token()

    def get(path):
        try:
            req = urllib.request.Request(API + path, headers={"Authorization": "Bearer " + tok})
            with urllib.request.urlopen(req, timeout=10) as r:
                return json.load(r)
        except Exception:
            return {}

    main_top = get("/artists/%s/top-tracks" % main["id"]).get("tracks", [])
    # Artists who appear alongside this one, from the seed and their hits.
    collab = []
    for t in [seed] + main_top:
        for a_ in t.get("artists", []):
            if a_["id"] != main["id"] and a_["id"] not in collab:
                collab.append(a_["id"])
    info = get("/artists/" + main["id"])
    genres = info.get("genres", [])
    with ThreadPoolExecutor(8) as ex:
        collab_tops = list(ex.map(lambda i: get("/artists/%s/top-tracks" % i).get("tracks", [])[:5], collab[:8]))
        genre_hits = list(ex.map(lambda g: (get("/search?" + urllib.parse.urlencode(
            {"q": 'genre:"%s"' % g, "type": "track", "limit": 20})).get("tracks") or {}).get("items", []), genres[:2]))
        mine = get("/me/top/tracks?limit=50&time_range=short_term").get("items", [])
    # Your own favourites from the same genres or the same artists.
    gset = set(genres)
    fav = [t for t in mine if any(a_["id"] == main["id"] or a_["id"] in collab for a_ in t.get("artists", []))]
    pool = {"main": [t for t in main_top][:8], "collab": [t for l in collab_tops for t in l],
            "genre": [t for l in genre_hits for t in l if t], "fav": fav}
    for k in pool:
        random.shuffle(pool[k])
    picked, seen = [], {seed_id}
    # Mostly the artist and the people they work with; the genre search is
    # broad (and leans to your country's charts), so it only seasons the mix.
    order = ["main", "collab", "collab", "main", "fav", "collab", "genre"]
    while len(picked) < 30 and any(pool.values()):
        for k in order:
            while pool[k]:
                t = pool[k].pop()
                if t and t.get("id") and t["id"] not in seen and t.get("is_playable", True) is not False:
                    seen.add(t["id"]); picked.append(t["uri"]); break
            if len(picked) >= 30:
                break
    # If genre data was thin, fill with more of the main artist's catalogue.
    if len(picked) < 15:
        for al in get("/artists/%s/albums?include_groups=album,single&limit=10" % main["id"]).get("items", []):
            for t in get("/albums/%s/tracks?limit=10" % al["id"]).get("items", []):
                if t["id"] not in seen:
                    seen.add(t["id"]); picked.append(t["uri"])
            if len(picked) >= 30:
                break
    return picked


def followed_releases(limit_artists=60):
    """Latest album or single from each artist you follow, newest first."""
    from concurrent.futures import ThreadPoolExecutor
    arts, url, params = [], "/me/following", {"type": "artist", "limit": 50}
    while url and len(arts) < limit_artists:
        r = call("GET", url, params).get("artists") or {}
        arts += [a for a in r.get("items", []) if a]
        url, params = r.get("next"), None
    tok = token()

    def latest(ar):
        try:
            req = urllib.request.Request(API + "/artists/%s/albums?include_groups=album,single&limit=10" % ar["id"],
                                         headers={"Authorization": "Bearer " + tok})
            with urllib.request.urlopen(req, timeout=10) as r:
                al = json.load(r).get("items", [])
        except Exception:
            return None
        al = [x for x in al if x]
        al.sort(key=lambda x: x.get("release_date") or "", reverse=True)
        if not al:
            return None
        a = album(al[0])
        a["sub"] = ar["name"] + " · " + (al[0].get("album_type") or "").capitalize()
        a["extra"] = al[0].get("release_date") or ""
        a["date"] = a["extra"]
        return a

    with ThreadPoolExecutor(8) as ex:
        news = [r for r in ex.map(latest, arts[:limit_artists]) if r]
    news.sort(key=lambda x: x["date"], reverse=True)
    return news


PLAYER = os.path.join(os.path.dirname(os.path.abspath(__file__)), "spotify-player.sh")


def device():
    devs = call("GET", "/me/player/devices").get("devices", [])
    if not devs:
        # Nothing to play on: start the hidden web player and wait for it to
        # show up as a device (about 5-10 s on a cold start).
        import subprocess
        subprocess.run(["bash", PLAYER, "start"], capture_output=True, timeout=10)
        for _ in range(30):
            time.sleep(1)
            devs = call("GET", "/me/player/devices").get("devices", [])
            if devs:
                time.sleep(1)  # let the player finish setting up
                break
        else:
            fail("player_failed")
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
    if cmd == "serve":
        serve()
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
        items += clean(playlist(x) for x in (r.get("playlists") or {}).get("items", [])
                       if x and (x.get("owner") or {}).get("id") != "spotify")[:5]
        out({"ok": True, "items": items})

    if cmd == "home":
        from concurrent.futures import ThreadPoolExecutor
        recent = call("GET", "/me/player/recently-played", {"limit": 50}).get("items", [])
        ctxs = []
        for x in recent:
            c = (x.get("context") or {}).get("uri")
            if c and c not in ctxs and c.split(":")[1] in ("playlist", "album", "artist"):
                ctxs.append(c)

        def oembed(uri):
            # Spotify-made mixes are closed to apps, but their public embed
            # card still names them and has a cover.
            try:
                with urllib.request.urlopen("https://open.spotify.com/oembed?url=" + uri, timeout=8) as r:
                    return json.load(r)
            except Exception:
                return {}

        def resolve(uri):
            kind, cid = uri.split(":")[1:3]
            made = kind == "playlist" and cid.startswith("37i9dQZ")
            if made:
                o = oembed(uri)
                if not o.get("title"):
                    return None
                return {"kind": "playlist", "name": o["title"], "sub": "Made for you", "extra": "",
                        "img": o.get("thumbnail_url", ""), "uri": uri, "id": cid, "made": True,
                        "url": "https://open.spotify.com/playlist/" + cid}
            try:
                tok = token()
                path = {"playlist": "/playlists/%s?fields=name,uri,id,images,owner,tracks(total),external_urls",
                        "album": "/albums/%s", "artist": "/artists/%s"}[kind] % cid
                req = urllib.request.Request(API + path, headers={"Authorization": "Bearer " + tok})
                with urllib.request.urlopen(req, timeout=10) as r:
                    d = json.load(r)
                return {"playlist": playlist, "album": album, "artist": artist}[kind](d)
            except Exception:
                return None

        # Recent history first, then everything opened in Helium.
        remember_mixes(helium_mixes())
        mem = remember_mixes(ctxs)
        top = call("GET", "/me/top/artists", {"limit": 12, "time_range": "short_term"}).get("items", [])
        with ThreadPoolExecutor(8) as ex:
            resolved = [r for r in ex.map(resolve, ctxs[:20]) if r]
            pass
        news = followed_releases()[:20]
        seen, tracks = set(), []
        for x in recent:
            t = track(x["track"])
            if t and t["id"] not in seen:
                seen.add(t["id"]); tracks.append(t)
        sections = [
            {"title": "Jump back in", "style": "grid", "items": resolved[:8]},
            {"title": "Your mixes", "style": "row", "items": mix_items(mem, False)},
            {"title": "Stations", "style": "row", "items": mix_items(mem, True)},
            {"title": "New from artists you follow", "style": "row", "items": news},
            {"title": "Your top artists", "style": "row", "items": [artist(x) for x in top]},
            {"title": "Recently played", "style": "row", "items": tracks[:15]},
            {"title": "Your playlists", "style": "row", "items": clean(playlist(p) for p in
                call("GET", "/me/playlists", {"limit": 15}).get("items", []))},
        ]
        out({"ok": True, "sections": [x for x in sections if x["items"]]})

    if cmd == "explore":
        # Your genres, ranked by how many of your top artists carry them.
        count = {}
        for ar in call("GET", "/me/top/artists", {"limit": 50, "time_range": "medium_term"}).get("items", []):
            for g in ar.get("genres", []):
                count[g] = count.get(g, 0) + 1
        mine = sorted(count, key=lambda g: -count[g])[:12]
        out({"ok": True, "genres": mine, "items": followed_releases()})

    if cmd == "genre":
        g = a[1]
        r = call("GET", "/search", {"q": 'genre:"%s"' % g, "type": "track,artist", "limit": 20})
        p = call("GET", "/search", {"q": g, "type": "playlist", "limit": 20})
        if not (r.get("tracks") or {}).get("items") and not (r.get("artists") or {}).get("items"):
            r = call("GET", "/search", {"q": g, "type": "track,artist", "limit": 20})
        items = clean(track(x) for x in (r.get("tracks") or {}).get("items", []))[:15]
        items += [artist(x) for x in (r.get("artists") or {}).get("items", []) if x][:10]
        # Spotify's own playlists cannot be opened by apps any more; leave them out.
        items += clean(playlist(x) for x in (p.get("playlists") or {}).get("items", [])
                       if x and (x.get("owner") or {}).get("id") != "spotify")[:12]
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

    if cmd == "playlist" and a[1].startswith("37i9dQZ"):
        # Spotify-made mix: closed to the API, but its public embed page
        # carries the track list. Covers come from one batched track lookup.
        import re
        req = urllib.request.Request("https://open.spotify.com/embed/playlist/" + a[1],
                                     headers={"User-Agent": "Mozilla/5.0"})
        try:
            with urllib.request.urlopen(req, timeout=15) as r:
                html = r.read().decode("utf-8", "replace")
            m = re.search(r'<script id="__NEXT_DATA__" type="application/json">(.*?)</script>', html, re.S)
            e = json.loads(m.group(1))["props"]["pageProps"]["state"]["data"]["entity"]
        except Exception as ex:
            fail("could not read this mix: %s" % ex)
        uri = "spotify:playlist:" + a[1]
        ids = [t["uri"].split(":")[-1] for t in e.get("trackList", []) if t.get("uri", "").startswith("spotify:track:")]
        full = {}
        for i in range(0, len(ids), 50):
            for t in call("GET", "/tracks", {"ids": ",".join(ids[i:i + 50])}).get("tracks", []):
                if t:
                    full[t["id"]] = t
        items = []
        for t in e.get("trackList", []):
            tid = t.get("uri", "").split(":")[-1]
            if tid in full:
                items.append(track(full[tid], uri))
            elif t.get("uri"):
                items.append({"kind": "track", "name": t.get("title", ""), "sub": (t.get("subtitle") or "").replace("\u00a0", " "),
                              "extra": "", "img": "", "uri": t["uri"], "id": tid, "ms": t.get("duration", 0), "ctx": uri})
        cover = ""
        try:
            cover = e["coverArt"]["sources"][0]["url"]
        except Exception:
            pass
        out({"ok": True, "title": e.get("name", ""), "sub": "Made for you", "desc": e.get("subtitle", ""),
             "img": cover, "uri": uri, "items": items})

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
        if uri.startswith("spotify:track:") and not ctx:
            # A lone song: start it with a radio-style queue behind it.
            try:
                follow = radio(uri.split(":")[-1])
            except SystemExit:
                raise
            except Exception:
                follow = []
            body = {"uris": [uri] + follow}
        elif uri.startswith("spotify:track:"):
            body = {"context_uri": ctx, "offset": {"uri": uri}}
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
        if ctx.startswith("spotify:playlist:37i9dQZ"):
            mem = remember_mixes([ctx])
        name = ""
        if kind == "playlist" and cid.startswith("37i9dQZ"):
            name = mixes_load().get(cid, {}).get("name", "a Spotify mix")
        elif kind == "playlist":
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
