import argparse
import colorsys
import json
import math
import mimetypes
import random
import struct
import sys
import time
import zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, unquote, urlparse

DEFAULT_PORT = 4533
API_VERSION = "1.16.1"
SAMPLE_RATE = 8000
SILENCE_SECONDS = 240
SILENT_BYTE = b"\x80"
BYTES_PER_SECOND = 16000
BITRATE_KBPS = 128
SEED = 7
COVER_SIZE_LIMIT = 400
STARRED_SONGS = 14
PLAY_HISTORY = 400
HISTORY_DAYS = 30
SECONDS_PER_DAY = 86400
DEFAULT_ALBUM_PAGE = 100

ARTISTS = [
    ("Neon Harbor", "Electronic"),
    ("Paper Lanterns", "Indie"),
    ("The Quiet Hours", "Ambient"),
    ("Velvet Static", "Electronic"),
    ("Marlow and Finch", "Jazz"),
    ("Glass Orchard", "Indie"),
    ("Low Tide Club", "Jazz"),
    ("Amber Signals", "Ambient"),
]
ALBUM_WORDS = [
    "Night Drive", "Small Hours", "Open Water", "Afterglow", "Signal Fire", "Slow Bloom", "Paper Moon",
    "City Lights", "Echo Park", "Daybreak", "Static Garden", "Blue Hour", "Tidal", "Lantern", "Wildflower",
    "Skyline", "Harbor Lights", "Quiet Machines",
]
SONG_FIRST = [
    "Golden", "Midnight", "Velvet", "Hollow", "Distant", "Electric", "Gentle", "Burning", "Silver", "Lost",
    "Neon", "Paper", "Wandering", "Faded", "Crystal", "Restless",
]
SONG_SECOND = [
    "Hours", "Rivers", "Signals", "Gardens", "Echoes", "Horizons", "Letters", "Tides", "Windows", "Dreams",
    "Streets", "Shadows", "Satellites", "Mornings", "Lanterns", "Harbors",
]
PLAYLISTS = [
    ("Morning commute", 12),
    ("Late night coding", 16),
    ("Road trip", 10),
]
SMART_PLAYLIST = ("Most played", 25)
SMART_RULES = {"all": [{"gt": {"playcount": 3}}, {"gt": {"year": 2018}}], "sort": "playcount", "order": "desc", "limit": 25}
RADIO_STATIONS = [
    ("Demo FM", "https://example.org/demo-fm"),
    ("Midnight Jazz Radio", "https://example.org/midnight-jazz"),
    ("Ambient Sleep", "https://example.org/ambient-sleep"),
]


def wav_silence(seconds):
    data = SILENT_BYTE * (SAMPLE_RATE * seconds)
    header = b"RIFF" + struct.pack("<I", 36 + len(data)) + b"WAVEfmt " + struct.pack(
        "<IHHIIHH", 16, 1, 1, SAMPLE_RATE, SAMPLE_RATE, 1, 8) + b"data" + struct.pack("<I", len(data))
    return header + data


def png_bytes(width, height, rows):
    raw = b"".join(b"\x00" + bytes(row) for row in rows)

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


def mix(first, second, amount):
    return tuple(a + (b - a) * amount for a, b in zip(first, second))


def cover_png(key, size):
    seed = zlib.crc32(key.encode())
    hue = (seed % 360) / 360
    top = colorsys.hsv_to_rgb(hue, 0.55, 0.95)
    bottom = colorsys.hsv_to_rgb((hue + 0.12) % 1, 0.8, 0.5)
    light = colorsys.hsv_to_rgb((hue + 0.5) % 1, 0.25, 1.0)
    center_x = size * (0.35 + (seed >> 8) % 30 / 100)
    center_y = size * (0.3 + (seed >> 16) % 30 / 100)
    radius = size * (0.2 + (seed >> 24) % 10 / 100)
    rows = []
    for y in range(size):
        base = mix(top, bottom, y / size)
        row = bytearray()
        for x in range(size):
            distance = math.hypot(x - center_x, y - center_y)
            color = mix(base, light, 0.85) if distance < radius else base
            if distance < radius * 1.12 and distance >= radius:
                color = mix(base, light, 0.35)
            row.extend(int(max(0, min(1, channel)) * 255) for channel in color)
        rows.append(row)
    return png_bytes(size, size, rows)


class Library:
    def __init__(self):
        rng = random.Random(SEED)
        self.artists = []
        self.albums = []
        self.songs = []
        used_albums = set()
        used_songs = set()
        for artist_index, (name, genre) in enumerate(ARTISTS, 1):
            artist = {"id": f"ar-{artist_index}", "name": name, "genre": genre, "albums": []}
            for _ in range(2):
                title = rng.choice(ALBUM_WORDS)
                while title in used_albums:
                    title = rng.choice(ALBUM_WORDS)
                used_albums.add(title)
                album = {"id": f"al-{len(self.albums) + 1}", "name": title, "artist": artist, "year": rng.randint(2016, 2025),
                         "genre": genre, "songs": []}
                for track in range(1, rng.randint(7, 10) + 1):
                    song_title = f"{rng.choice(SONG_FIRST)} {rng.choice(SONG_SECOND)}"
                    while song_title in used_songs:
                        song_title = f"{rng.choice(SONG_FIRST)} {rng.choice(SONG_SECOND)}"
                    used_songs.add(song_title)
                    song = {"id": f"s-{len(self.songs) + 1}", "title": song_title, "album": album, "artist": artist,
                            "track": track, "duration": rng.randint(150, 260), "plays": rng.randint(0, 60), "starred": False,
                            "added": len(self.songs)}
                    album["songs"].append(song)
                    self.songs.append(song)
                artist["albums"].append(album)
                self.albums.append(album)
            self.artists.append(artist)
        for song in rng.sample(self.songs, STARRED_SONGS):
            song["starred"] = True
        self.playlists = []
        for index, (name, count) in enumerate(PLAYLISTS, 1):
            self.playlists.append({"id": f"pl-{index}", "name": name, "smart": False, "songs": rng.sample(self.songs, count)})
        smart_name, smart_count = SMART_PLAYLIST
        top = sorted(self.songs, key=lambda song: -song["plays"])[:smart_count]
        self.playlists.append({"id": f"pl-{len(PLAYLISTS) + 1}", "name": smart_name, "smart": True, "songs": top})
        self.plays = []
        now = int(time.time())
        weights = [song["plays"] + 1 for song in self.songs]
        for song in rng.choices(self.songs, weights=weights, k=PLAY_HISTORY):
            self.plays.append({"mediaFileId": song["id"], "submissionTime": now - rng.randint(0, HISTORY_DAYS * SECONDS_PER_DAY)})

    def add_playlist(self, name):
        playlist = {"id": f"pl-{len(self.playlists) + 1}", "name": name, "smart": False,
                    "songs": random.sample(self.songs, PLAYLISTS[0][1])}
        self.playlists.append(playlist)
        return playlist

    def song(self, song_id):
        return next((song for song in self.songs if song["id"] == song_id), None)

    def album(self, album_id):
        return next((album for album in self.albums if album["id"] == album_id), None)

    def artist(self, artist_id):
        return next((artist for artist in self.artists if artist["id"] == artist_id), None)

    def playlist(self, playlist_id):
        return next((playlist for playlist in self.playlists if playlist["id"] == playlist_id), None)

    def cover_key(self, art_id):
        if art_id.startswith("mf-"):
            song = self.song(art_id[3:])
            return song["album"]["id"] if song else art_id
        if art_id.startswith("ar-"):
            artist = self.artist(art_id)
            return artist["albums"][0]["id"] if artist else art_id
        if art_id.startswith("pl-"):
            playlist = self.playlist(art_id)
            return playlist["songs"][0]["album"]["id"] if playlist and playlist["songs"] else art_id
        return art_id

    def genres(self):
        counts = {}
        for song in self.songs:
            entry = counts.setdefault(song["album"]["genre"], {"songs": 0, "albums": set()})
            entry["songs"] += 1
            entry["albums"].add(song["album"]["id"])
        return [{"value": name, "songCount": entry["songs"], "albumCount": len(entry["albums"])} for name, entry in counts.items()]


def song_json(song):
    album = song["album"]
    artist = song["artist"]
    result = {
        "id": song["id"], "title": song["title"], "artist": artist["name"], "artistId": artist["id"],
        "album": album["name"], "albumId": album["id"], "coverArt": album["id"], "duration": song["duration"],
        "track": song["track"], "year": album["year"], "suffix": "wav", "size": song["duration"] * BYTES_PER_SECOND,
        "bitRate": BITRATE_KBPS, "genre": album["genre"], "isDir": False, "type": "music",
    }
    if song["starred"]:
        result["starred"] = "2026-01-01T00:00:00Z"
    return result


def native_song_json(song):
    album = song["album"]
    artist = song["artist"]
    return {
        "id": song["id"], "title": song["title"], "artist": artist["name"], "artistId": artist["id"],
        "album": album["name"], "albumId": album["id"], "duration": song["duration"], "trackNumber": song["track"],
        "year": album["year"], "suffix": "wav", "size": song["duration"] * BYTES_PER_SECOND,
        "bitRate": BITRATE_KBPS, "starred": song["starred"], "genre": album["genre"],
    }


def album_json(album):
    return {
        "id": album["id"], "name": album["name"], "title": album["name"], "artist": album["artist"]["name"],
        "artistId": album["artist"]["id"], "coverArt": album["id"], "songCount": len(album["songs"]),
        "year": album["year"], "genre": album["genre"], "duration": sum(song["duration"] for song in album["songs"]),
    }


def artist_json(artist):
    return {"id": artist["id"], "name": artist["name"], "albumCount": len(artist["albums"]), "coverArt": artist["id"]}


def playlist_json(playlist):
    result = {
        "id": playlist["id"], "name": playlist["name"], "songCount": len(playlist["songs"]),
        "duration": sum(song["duration"] for song in playlist["songs"]), "owner": "demo", "public": False,
        "coverArt": playlist["id"],
    }
    if playlist["smart"]:
        result["validUntil"] = "2099-01-01T00:00:00Z"
    return result


class Handler(BaseHTTPRequestHandler):
    library = None
    silences = {}
    web_root = None
    covers = {}

    def log_message(self, format, *args):
        pass

    def send_bytes(self, status, body, content_type, extra=None):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Headers", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE, OPTIONS")
        for name, value in (extra or {}).items():
            self.send_header(name, value)
        self.end_headers()
        self.wfile.write(body)

    def send_media(self, body):
        header = self.headers.get("Range")
        if header and header.startswith("bytes="):
            start_text, _, end_text = header[len("bytes="):].partition("-")
            start = int(start_text or 0)
            end = int(end_text) if end_text else len(body) - 1
            chunk = body[start:end + 1]
            return self.send_bytes(206, chunk, "audio/wav",
                                   {"Content-Range": f"bytes {start}-{start + len(chunk) - 1}/{len(body)}", "Accept-Ranges": "bytes"})
        self.send_bytes(200, body, "audio/wav", {"Accept-Ranges": "bytes"})

    def send_json(self, payload, status=200):
        self.send_bytes(status, json.dumps(payload).encode(), "application/json")

    def do_OPTIONS(self):
        self.send_bytes(204, b"", "text/plain")

    def do_GET(self):
        self.route("GET")

    def do_POST(self):
        self.route("POST")

    def do_PUT(self):
        self.route("PUT")

    def do_DELETE(self):
        self.route("DELETE")

    def route(self, method):
        parsed = urlparse(self.path)
        path = unquote(parsed.path)
        query = parse_qs(parsed.query, keep_blank_values=True)
        length = int(self.headers.get("Content-Length") or 0)
        if length:
            self.rfile.read(length)
        if path == "/auth/login":
            return self.send_json({"token": "demo-token", "subsonicSalt": "demosalt", "subsonicToken": "demotoken"})
        if path.startswith("/rest/"):
            return self.rest(path[len("/rest/"):].removesuffix(".view"), query)
        if path.startswith("/api/"):
            return self.native(method, path[len("/api/"):], query)
        if path == "/demo/playlist":
            return self.send_json(self.library.add_playlist(query.get("name", ["New playlist"])[0])["id"])
        if path == "/radio/stream":
            return self.send_media(wav_silence(SILENCE_SECONDS))
        if path == "/aux":
            return self.send_bytes(301, b"", "text/plain", {"Location": "/aux/"})
        if path.startswith("/aux/") and self.web_root:
            return self.static(path[len("/aux/"):] or "index.html")
        self.send_json({"error": "not found"}, 404)

    def static(self, relative):
        target = (self.web_root / relative).resolve()
        if self.web_root.resolve() not in target.parents and target != self.web_root.resolve() or not target.is_file():
            return self.send_json({"error": "not found"}, 404)
        content_type = mimetypes.guess_type(target.name)[0] or "application/octet-stream"
        if target.suffix == ".wasm":
            content_type = "application/wasm"
        self.send_bytes(200, target.read_bytes(), content_type)

    def reply(self, payload=None):
        body = {"status": "ok", "version": API_VERSION, "type": "demo", "openSubsonic": True}
        body.update(payload or {})
        self.send_json({"subsonic-response": body})

    def rest(self, method, query):
        library = self.library

        def first(name, default=None):
            return query[name][0] if name in query else default

        def number(name, default):
            return int(first(name, default))

        if method == "getCoverArt":
            size = min(number("size", 300), COVER_SIZE_LIMIT)
            key = library.cover_key(first("id", ""))
            if (key, size) not in self.covers:
                self.covers[(key, size)] = cover_png(key, size)
            return self.send_bytes(200, self.covers[(key, size)], "image/png")
        if method in ("stream", "download"):
            song = library.song(first("id", ""))
            seconds = song["duration"] if song else SILENCE_SECONDS
            if seconds not in self.silences:
                self.silences[seconds] = wav_silence(seconds)
            return self.send_media(self.silences[seconds])
        if method == "getArtists":
            groups = {}
            for artist in sorted(library.artists, key=lambda item: item["name"].lower()):
                groups.setdefault(artist["name"][0].upper(), []).append(artist_json(artist))
            return self.reply({"artists": {"index": [{"name": letter, "artist": items} for letter, items in groups.items()]}})
        if method == "getArtist":
            artist = library.artist(first("id"))
            if not artist:
                return self.reply({"status": "failed", "error": {"code": 70, "message": "Artist not found"}})
            return self.reply({"artist": {**artist_json(artist), "album": [album_json(album) for album in artist["albums"]]}})
        if method == "getAlbum":
            album = library.album(first("id"))
            if not album:
                return self.reply({"status": "failed", "error": {"code": 70, "message": "Album not found"}})
            return self.reply({"album": {**album_json(album), "song": [song_json(song) for song in album["songs"]]}})
        if method == "getAlbumList2":
            return self.reply({"albumList2": {"album": [album_json(album) for album in self.album_list(query)]}})
        if method == "search3":
            needle = first("query", "").lower()
            return self.reply({"searchResult3": {
                "artist": [artist_json(artist) for artist in library.artists if needle in artist["name"].lower()],
                "album": [album_json(album) for album in library.albums if needle in album["name"].lower()],
                "song": [song_json(song) for song in library.songs if needle in song["title"].lower()][:number("songCount", 40)],
            }})
        if method == "getStarred2":
            return self.reply({"starred2": {"artist": [], "album": [], "song": [song_json(song) for song in library.songs if song["starred"]]}})
        if method == "getGenres":
            return self.reply({"genres": {"genre": library.genres()}})
        if method == "getRandomSongs":
            pool = [song for song in library.songs if not first("genre") or song["album"]["genre"] == first("genre")]
            random.shuffle(pool)
            return self.reply({"randomSongs": {"song": [song_json(song) for song in pool[:number("size", 50)]]}})
        if method == "getSimilarSongs2":
            pool = list(library.songs)
            random.shuffle(pool)
            return self.reply({"similarSongs2": {"song": [song_json(song) for song in pool[:number("count", 30)]]}})
        if method == "getPlaylists":
            return self.reply({"playlists": {"playlist": [playlist_json(playlist) for playlist in library.playlists]}})
        if method == "getPlaylist":
            playlist = library.playlist(first("id"))
            if not playlist:
                return self.reply({"status": "failed", "error": {"code": 70, "message": "Playlist not found"}})
            return self.reply({"playlist": {**playlist_json(playlist), "entry": [song_json(song) for song in playlist["songs"]]}})
        if method == "getInternetRadioStations":
            stations = [{"id": f"rd-{index}", "name": name, "streamUrl": f"http://{self.headers.get('Host')}/radio/stream",
                         "homePageUrl": home} for index, (name, home) in enumerate(RADIO_STATIONS, 1)]
            return self.reply({"internetRadioStations": {"internetRadioStation": stations}})
        self.reply()

    def album_list(self, query):
        library = self.library
        kind = query.get("type", ["alphabeticalByName"])[0]
        size = int(query.get("size", [DEFAULT_ALBUM_PAGE])[0])
        offset = int(query.get("offset", [0])[0])
        albums = list(library.albums)
        if kind == "alphabeticalByName":
            albums.sort(key=lambda album: album["name"].lower())
        elif kind == "newest":
            albums.sort(key=lambda album: -int(album["id"][3:]))
        elif kind == "frequent":
            albums.sort(key=lambda album: -sum(song["plays"] for song in album["songs"]))
        elif kind == "random":
            random.shuffle(albums)
        elif kind == "byGenre":
            genre = query.get("genre", [""])[0]
            albums = [album for album in albums if album["genre"] == genre]
        elif kind == "starred":
            albums = []
        return albums[offset:offset + size]

    def native(self, method, path, query):
        library = self.library
        if path == "song":
            songs = list(library.songs)
            if query.get("id"):
                wanted = set(query["id"])
                songs = [song for song in songs if song["id"] in wanted]
            if query.get("starred", [""])[0] == "true":
                songs = [song for song in songs if song["starred"]]
            sort = query.get("_sort", [""])[0]
            keys = {"play_count": lambda song: song["plays"], "created_at": lambda song: song["added"],
                    "play_date": lambda song: song["plays"]}
            if sort in keys:
                songs.sort(key=keys[sort], reverse=query.get("_order", ["DESC"])[0].upper() == "DESC")
            start = int(query.get("_start", [0])[0])
            end = int(query.get("_end", [len(songs)])[0])
            return self.send_json([native_song_json(song) for song in songs[start:end]])
        if path == "scrobble":
            return self.send_json(self.library.plays[:int(query.get("_end", [len(library.plays)])[0])])
        if path.startswith("playlist"):
            playlist = library.playlist(path.split("/")[-1])
            if method == "GET" and playlist:
                return self.send_json({"id": playlist["id"], "name": playlist["name"],
                                       "rules": SMART_RULES if playlist["smart"] else None})
            return self.send_json({"id": "pl-new"})
        self.send_json([])


def main():
    parser = argparse.ArgumentParser(description="Fake Subsonic and Navidrome server with an invented library, for trying Aux.")
    parser.add_argument("--port", type=int, default=DEFAULT_PORT)
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--web", type=Path, help="folder with a Flutter web build, served at /aux/")
    args = parser.parse_args()
    Handler.library = Library()
    Handler.web_root = args.web
    server = ThreadingHTTPServer((args.host, args.port), Handler)
    print(f"Demo server on http://{args.host}:{args.port}  (any username and password)")
    if args.web:
        print(f"Web build at http://{args.host}:{args.port}/aux/")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
