#!/usr/bin/env python3
"""A tiny fake Synology DiskStation for exercising the iOS app's network layer.

It implements only the Audio Station endpoints used by the app:
  * SYNO.API.Info
  * SYNO.API.Auth (login/logout)
  * SYNO.AudioStation.Info / Song / Playlist / Lyrics / Cover / Stream

Run:
  python3 Scripts/mock_nas.py --port 18080
Then:
  swift run --package-path Packages/SynoMusicCore SynoMusicProbe \
      http://127.0.0.1:18080 tester secret
"""
from __future__ import annotations

import argparse
import io
import json
import math
import struct
import wave
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

SID = "MOCK-SID-123"
TOKEN = "MOCK-TOKEN-456"
COVER_PNG = bytes.fromhex(
    "89504e470d0a1a0a0000000d4948445200000004000000040806000000"
    "8d6c1f9c0000001a49444154789c636460f8cf80043e3002090c8c8c"
    "0c0c0c0c0000f5fa0d1f2c2b8b9e0000000049454e44ae426082"
)

SONGS = [
    {
        "id": "101",
        "title": "夜航",
        "path": "/music/晚风电台/夜航/01 夜航.flac",
        "additional": {
            "song_tag": {"album": "夜航", "artist": "晚风电台", "album_artist": "晚风电台",
                         "track": 1, "disc": 1, "year": 2024, "genre": "电子"},
            "song_audio": {"bitrate": 980000, "frequency": 44100, "duration": 238,
                           "codec": "flac", "filesize": 30000000},
            "song_rating": {"rating": 5},
        },
    },
    {
        "id": "102",
        "title": "Midnight Drive",
        "artist": "WRONG TOP LEVEL ARTIST",
        "album": "Wrong Album",
        "album_artist": "Wrong Album Artist",
        "path": "/music/Neon Harbor/Midnight Drive/01 Midnight Drive.mp3",
        "additional": {
            "song_tag": {"album": "Midnight Drive", "artist": "Neon Harbor",
                         "album_artist": "Neon Harbor", "track": 1, "disc": 1,
                         "year": 2025, "genre": "Synthwave"},
            "song_audio": {"bitrate": 320, "frequency": 44100, "duration": 201,
                           "codec": "mp3", "filesize": 8000000},
            "song_rating": {"rating": 0},
        },
    },
    {
        "id": "103",
        "title": "雨后森林",
        "path": "/music/林间雨/雨后森林/01 雨后森林.flac",
        "additional": {
            "song_tag": {"album": "雨后森林", "album_artist": "林间雨",
                         "track": 1, "disc": 1, "year": 2023, "genre": "民谣"},
            "song_audio": {"bitrate": 1050, "frequency": 48000, "duration": 185,
                           "codec": "flac", "filesize": 26000000},
            "song_rating": {"rating": 0},
        },
    },
]

PLAYLISTS = [
    {"id": "1", "name": "深夜驾驶", "song_count": 2, "is_smart": False},
    {"id": "2", "name": "专注时刻", "song_count": 1, "is_smart": True},
]

PLAYLIST_SONGS = {
    "1": [SONGS[1], SONGS[0]],
    "2": [SONGS[2]],
}

API_INFO = {
    "SYNO.API.Auth": {"minVersion": 3, "maxVersion": 6, "path": "auth.cgi", "requestFormat": "JSON"},
    "SYNO.API.Info": {"minVersion": 1, "maxVersion": 1, "path": "query.cgi", "requestFormat": "JSON"},
    "SYNO.AudioStation.Song": {"minVersion": 1, "maxVersion": 3, "path": "AudioStation/song.cgi", "requestFormat": "JSON"},
    "SYNO.AudioStation.Playlist": {"minVersion": 1, "maxVersion": 3, "path": "AudioStation/playlist.cgi", "requestFormat": "JSON"},
    "SYNO.AudioStation.Cover": {"minVersion": 1, "maxVersion": 3, "path": "AudioStation/cover.cgi", "requestFormat": "JSON"},
    "SYNO.AudioStation.Stream": {"minVersion": 1, "maxVersion": 2, "path": "AudioStation/stream.cgi", "requestFormat": "JSON"},
    "SYNO.AudioStation.Lyrics": {"minVersion": 1, "maxVersion": 2, "path": "AudioStation/lyrics.cgi", "requestFormat": "JSON"},
    "SYNO.AudioStation.Info": {"minVersion": 1, "maxVersion": 2, "path": "AudioStation/info.cgi", "requestFormat": "JSON"},
}

LYRICS = """[ti:夜航]
[ar:晚风电台]
[00:00.00]夜航
[00:06.00]城市的灯沉入海面
[00:12.00]我把心事交给晚风
[00:18.00]沿着没有名字的航线
"""


def wav_bytes(duration: float = 1.0, rate: int = 22050) -> bytes:
    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as handle:
        handle.setnchannels(1)
        handle.setsampwidth(2)
        handle.setframerate(rate)
        frames = bytearray()
        for index in range(int(duration * rate)):
            value = int(12000 * math.sin(2 * math.pi * 440 * index / rate))
            frames += struct.pack("<h", value)
        handle.writeframes(bytes(frames))
    return buffer.getvalue()


STREAM_WAV = wav_bytes()


def response(data, *, status=200, content_type="application/json", cookie=None):
    if isinstance(data, (dict, list)):
        body = json.dumps(data, ensure_ascii=False).encode("utf-8")
    elif isinstance(data, str):
        body = data.encode("utf-8")
    else:
        body = data
    return body, status, content_type, cookie


def ok(data):
    return response({"success": True, "data": data})


def error(code):
    return response({"success": False, "error": {"code": code}})


class Handler(BaseHTTPRequestHandler):
    server_version = "MockNAS/1.0"

    def log_message(self, fmt, *args):  # noqa: N802 - stdlib signature
        print("MOCK", self.address_string(), fmt % args, flush=True)

    def do_GET(self):  # noqa: N802
        self.handle_request()

    def do_POST(self):  # noqa: N802
        self.handle_request()

    def handle_request(self):
        parsed = urlparse(self.path)
        params = {key: values[-1] for key, values in parse_qs(parsed.query).items()}
        if self.command == "POST":
            length = int(self.headers.get("Content-Length", "0"))
            body = self.rfile.read(length).decode("utf-8")
            for key, values in parse_qs(body, keep_blank_values=True).items():
                params[key] = values[-1]

        api = params.get("api", "")
        method = params.get("method", "")
        path = parsed.path

        if api == "SYNO.API.Info":
            body, status, ctype, cookie = ok(API_INFO)
        elif api == "SYNO.API.Auth":
            body, status, ctype, cookie = self.handle_auth(method, params)
        elif self.authenticated(params):
            body, status, ctype, cookie = self.handle_audio_station(path, api, method, params)
        else:
            body, status, ctype, cookie = error(106)

        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        if cookie:
            self.send_header("Set-Cookie", cookie)
        self.end_headers()
        self.wfile.write(body)

    def handle_auth(self, method, params):
        if method == "login":
            if params.get("account") != "tester" or params.get("passwd") != "secret":
                return error(400)
            return response(
                {"success": True, "data": {"sid": SID, "synotoken": TOKEN, "did": "mock"}},
                cookie=f"id={SID}; Path=/; HttpOnly",
            )
        if method == "logout":
            return ok({})
        return error(103)

    def authenticated(self, params):
        token = self.headers.get("X-SYNO-TOKEN") or params.get("SynoToken")
        return params.get("_sid") == SID and token == TOKEN

    def handle_audio_station(self, path, api, method, params):
        if api == "SYNO.AudioStation.Info" and method == "getinfo":
            return ok({"version": "7.0", "version_string": "7.0.1", "model": "MockStation"})

        if api == "SYNO.AudioStation.Song" and method == "list":
            offset = int(params.get("offset", "0"))
            limit = int(params.get("limit", "100"))
            if limit < 0:
                limit = len(SONGS)
            sliced = SONGS[offset: offset + limit]
            return ok({"offset": offset, "total": len(SONGS), "songs": sliced})

        if api == "SYNO.AudioStation.Playlist" and method == "list":
            return ok({"total": len(PLAYLISTS), "playlists": PLAYLISTS})

        if api == "SYNO.AudioStation.Playlist" and method == "create":
            playlist_id = str(max(map(int, PLAYLIST_SONGS), default=0) + 1)
            PLAYLISTS.append({"id": playlist_id, "name": params.get("name", ""), "song_count": 0})
            PLAYLIST_SONGS[playlist_id] = []
            return ok({"id": playlist_id})

        if api == "SYNO.AudioStation.Playlist" and method == "getinfo":
            playlist_id = params.get("id")
            if playlist_id not in PLAYLIST_SONGS:
                return error(101)
            playlist = next(item for item in PLAYLISTS if item["id"] == playlist_id)
            return ok({"playlist": {**playlist, "songs": PLAYLIST_SONGS[playlist_id]}})

        if api == "SYNO.AudioStation.Playlist" and method in {"rename", "updatesongs", "delete"}:
            playlist_id = params.get("id")
            playlist = next((item for item in PLAYLISTS if item["id"] == playlist_id), None)
            if playlist is None:
                return error(101)
            if method == "rename":
                playlist["name"] = params.get("name", "")
            elif method == "delete":
                PLAYLISTS.remove(playlist)
                del PLAYLIST_SONGS[playlist_id]
            else:
                by_id = {song["id"]: song for song in SONGS}
                try:
                    songs = [by_id[song_id] for song_id in params["songs"].split(",") if song_id]
                    offset = int(params["offset"])
                    limit = int(params["limit"])
                except (KeyError, ValueError):
                    return error(101)
                current = PLAYLIST_SONGS[playlist_id]
                if offset == -1:
                    offset = len(current)
                current[offset:offset + limit] = songs
                playlist["song_count"] = len(current)
            return ok({})

        if api == "SYNO.AudioStation.Lyrics" and method == "getlyrics":
            return ok({"lyrics": LYRICS})

        if api == "SYNO.AudioStation.Cover" and method in {"getsongcover", "getcover"}:
            return response(COVER_PNG, content_type="image/png")

        if api == "SYNO.AudioStation.Stream" and method in {"stream", "transcode"}:
            return response(STREAM_WAV, content_type="audio/wav")

        return error(103)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=18080)
    parser.add_argument("--host", default="127.0.0.1")
    args = parser.parse_args()
    server = ThreadingHTTPServer((args.host, args.port), Handler)
    print(f"MOCK listening on http://{args.host}:{args.port}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
