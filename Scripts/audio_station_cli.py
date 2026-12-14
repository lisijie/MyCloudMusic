#!/usr/bin/env python3
"""Interactively call Audio Station APIs using a DSM session."""

import argparse
from concurrent.futures import ThreadPoolExecutor
import getpass
import hashlib
import http.cookiejar
import json
import locale
import re
import time
import urllib.error
import urllib.parse
import urllib.request


AUTH = "SYNO.API.Auth"
INFO = "SYNO.API.Info"
AUDIO = "SYNO.AudioStation."
ENDPOINTS = {
    AUTH: ("auth.cgi", 6),
    INFO: ("query.cgi", 1),
    **{
        AUDIO + name: (f"AudioStation/{name.lower()}.cgi", version)
        for name, version in [
            ("Info", 2), ("Song", 3), ("Playlist", 3),
            ("Lyrics", 2), ("Cover", 3), ("Stream", 2),
        ]
    },
}
ADDITIONAL = "song_tag,song_audio,song_rating"
PORTALS = ("dsm_portal_https", "dsm_portal")


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def quickconnect_url(opener, raw_id):
    value = raw_id.strip()
    if "://" in value:
        value = urllib.parse.urlsplit(value).hostname or ""
    else:
        value = value.split("/", 1)[0]
    quick_id = re.sub(r"\.quickconnect\.(to|cn)$", "", value, flags=re.I)
    if not re.fullmatch(r"[\w-]{1,64}", quick_id):
        raise ValueError("Invalid QuickConnect ID.")

    def origin(host, scheme, port=None):
        if not isinstance(host, str):
            return None
        host = host.strip().strip("[]")
        if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.:-]*|::[a-fA-F0-9:]+", host):
            return None
        if host.lower().startswith("fe80:"):
            return None
        if port is not None and (type(port) is not int or not 1 <= port <= 65535):
            return None
        authority = f"[{host}]" if ":" in host else host
        return f"{scheme}://{authority}" + (f":{port}" if port is not None else "")

    def post(endpoint, body):
        request = urllib.request.Request(
            endpoint + "/Serv.php",
            json.dumps(body).encode(),
            {"Content-Type": "text/plain; charset=utf-8", "Accept": "application/json"},
        )
        with opener.open(request, timeout=12) as response:
            entries = json.load(response)
        if isinstance(entries, dict):
            entries = [entries]
        if not isinstance(entries, list) or not all(isinstance(item, dict) for item in entries):
            raise ValueError("Invalid QuickConnect response.")
        return entries

    region = locale.getlocale()[0] or ""
    domains = ["to", "cn"]
    if value.lower().endswith(".quickconnect.cn") or (
        not value.lower().endswith(".quickconnect.to") and region.endswith("_CN")
    ):
        domains.reverse()
    endpoints = [f"https://global.quickconnect.{domain}" for domain in domains]
    lookup = [
        dict(command="get_server_info", version=1, serverID=quick_id, id=portal,
             stop_when_error=False, stop_when_success=False, is_gofile=False)
        for portal in PORTALS
    ]
    last_error = "No NAS address was returned."
    for endpoint in endpoints:
        try:
            entries = post(endpoint, lookup)
        except (OSError, ValueError) as error:
            last_error = str(error)
            continue
        usable = []
        for index, entry in enumerate(entries):
            if not entry.get("errno") and entry.get("server") and entry.get("service"):
                usable.append({**entry, "id": entry.get("id") or PORTALS[min(index, 1)]})
            for site in entry.get("sites") or []:
                regional = origin(site, "https")
                if regional and regional not in endpoints and len(endpoints) < 6:
                    endpoints.append(regional)
        if usable:
            break
        codes = [str(entry["errno"]) for entry in entries if entry.get("errno")]
        if codes:
            last_error = "QuickConnect error " + ", ".join(codes)
    else:
        raise ValueError(f"QuickConnect lookup failed: {last_error}")

    server_id = next((entry["server"]["serverID"] for entry in usable
                      if entry["server"].get("serverID")), quick_id)
    expected = hashlib.md5(server_id.encode(), usedforsecurity=False).hexdigest()

    def probe(url, timeout):
        try:
            with opener.open(url + "/webman/pingpong.cgi?action=cors&quickconnect=true",
                             timeout=timeout) as response:
                result = json.load(response)
                ezid = result.get("ezid") if isinstance(result, dict) else None
                return (response.status == 200 and isinstance(result, dict)
                        and result.get("success") is True
                        and (not ezid or str(ezid).lower() == expected))
        except (OSError, ValueError):
            return False

    def select(addresses, timeout):
        urls = dict.fromkeys(url for url in addresses if url)
        for scheme in ("https:", "http:"):
            candidates = [url for url in urls if url.startswith(scheme)]
            with ThreadPoolExecutor(max_workers=12) as pool:
                for url, passed in zip(candidates, pool.map(lambda url: probe(url, timeout), candidates)):
                    if passed:
                        return url
        return None

    def addresses(entries, *, relay):
        result = []
        for entry in entries:
            service = entry.get("service") or {}
            scheme = "https" if entry["id"] == PORTALS[0] else "http"
            if relay:
                hosts = [service.get(key) for key in ("relay_dn", "relay_ip", "relay_ipv6")]
                ports = [service.get("relay_port")]
            else:
                server = entry["server"]
                dns = entry.get("smartdns") or {}
                external = server.get("external") or {}
                hosts = [*(dns.get("lan") or []), *(dns.get("lanv6") or [])]
                for interface in server.get("interface") or []:
                    hosts.append(interface.get("ip"))
                    hosts.extend(ip.get("address") for ip in interface.get("ipv6") or [])
                hosts.extend([server.get("fqdn"), server.get("ddns"), dns.get("host"),
                              external.get("ipv6"), external.get("ip")])
                ports = [service.get("port"), service.get("ext_port")]
                https_port = service.get("https_port") or service.get("port")
                if https_port:
                    result.append(origin(service.get("https_ip"), "https", https_port))
            for host in hosts:
                result.extend(origin(host, scheme, port) for port in ports if port)
        return result

    url = select(addresses(usable, relay=False), 5) or select(addresses(usable, relay=True), 6)
    if url:
        return url

    hosts = dict.fromkeys((entry.get("env") or {}).get("control_host") for entry in usable)
    for portal in PORTALS:
        schemes = ("https", "http") if portal == PORTALS[0] else ("http", "https")
        for host in hosts:
            for scheme in schemes:
                endpoint = origin(host, scheme)
                if not endpoint:
                    continue
                try:
                    entries = post(endpoint, dict(command="request_tunnel", version=1,
                                                  serverID=quick_id, id=portal))
                except (OSError, ValueError):
                    continue
                entries = [{**entry, "id": entry.get("id") or portal} for entry in entries
                           if not entry.get("errno")]
                url = select(addresses(entries, relay=True), 8)
                if url:
                    return url
    raise ValueError("QuickConnect found the NAS, but no direct or relay address responded.")


class Client:
    def __init__(self, url):
        self.url = url.rstrip("/")
        self.cookies = http.cookiejar.CookieJar()
        self.opener = urllib.request.build_opener(
            NoRedirect(), urllib.request.HTTPCookieProcessor(self.cookies)
        )
        self.discovery = {}
        self.sid = ""
        self.token = ""

    def request(self, api, method, params, *, post=False, extension=None):
        path, version = ENDPOINTS[api]
        if api != INFO:
            info = self.discovery.get(api, {})
            path = info.get("path", path)
            if method == "transcode":
                version = 1
            version = min(max(version, info.get("minVersion", 1)),
                          info.get("maxVersion", version))
        query = dict(params, api=api, method=method, version=version)
        headers = {"User-Agent": "SynoMusic/1.0 (iOS)"}
        if self.sid:
            query["_sid"] = self.sid
        if self.token:
            query["SynoToken"] = self.token
            if api != AUDIO + "Cover":
                headers["X-SYNO-TOKEN"] = self.token
        path = urllib.parse.quote(path.strip("/"), safe="/")
        url = f"{self.url}/webapi/{path}"
        if extension is not None:
            url += f"/0.{extension}"
            query["_dc"] = int(time.time())
        encoded = urllib.parse.urlencode(query)
        if post:
            request = urllib.request.Request(url, encoded.encode(), headers=headers)
        else:
            request = urllib.request.Request(f"{url}?{encoded}", headers=headers)
        try:
            response = self.opener.open(request, timeout=30)
        except urllib.error.HTTPError as error:
            response = error
        with response:
            content_type = response.headers.get_content_type()
            binary = content_type.startswith(("audio/", "image/", "video/")) or (
                extension is not None and content_type == "application/octet-stream"
            )
            body = response.read(64 if binary else -1)
            return response.code, content_type, body, binary

    def login(self, account, password, otp):
        discovery = require_data(self.request(INFO, "query", {"query": ",".join(ENDPOINTS)}))
        self.discovery = discovery
        params = dict(account=account, passwd=password, session="AudioStation",
                      format="cookie", enable_syno_token="yes", device_name="SynoMusic")
        if otp:
            params["otp_code"] = otp
        data = require_data(self.request(AUTH, "login", params, post=True))
        self.sid = str(data["sid"]) if data.get("sid") is not None else ""
        if not self.sid:
            self.sid = next((cookie.value for cookie in self.cookies if cookie.name == "id"), "")
        if not self.sid:
            raise ValueError("DSM did not return a session ID.")
        self.token = data.get("synotoken") or data.get("syno_token") or ""


def require_data(result):
    status, _, body, _ = result
    if not 200 <= status < 300:
        raise ValueError(f"HTTP {status}")
    try:
        payload = json.loads(body)
    except ValueError:
        raise ValueError("Expected a DSM JSON response.") from None
    if not isinstance(payload, dict) or payload.get("success") is not True:
        error = payload.get("error") if isinstance(payload, dict) else None
        code = error.get("code") if isinstance(error, dict) else "unknown"
        raise ValueError(f"DSM error {code}")
    data = payload.get("data")
    if not isinstance(data, dict):
        raise ValueError("Expected a DSM data object.")
    return data


def print_response(result):
    status, content_type, body, binary = result
    print(f"HTTP {status} ({content_type})")
    if binary:
        print(f"Binary preview ({len(body)} bytes): {body.hex(' ')}")
        return
    try:
        print(json.dumps(json.loads(body), ensure_ascii=False, indent=2))
    except ValueError:
        print(body.decode("utf-8", errors="replace"))


def choose(client, library):
    fields = {"library": library, "additional": ADDITIONAL}
    all_items = dict(fields, offset=0, limit=-1)
    commands = [
        ("Info", "getinfo", {}, (), False),
        ("Song", "list", fields, ("offset=0", "limit=10"), False),
        ("Playlist", "list", all_items, (), False),
        ("Playlist", "getinfo", all_items, ("id",), False),
        ("Playlist", "create", {"library": library}, ("name",), True),
        ("Playlist", "rename", {}, ("id", "name"), True),
        ("Playlist", "updatesongs", {}, ("id", "offset", "limit", "songs="), True),
        ("Playlist", "delete", {}, ("id",), True),
        ("Lyrics", "getlyrics", {}, ("id",), False),
        ("Cover", "getsongcover", {}, ("id", "size?"), False),
        ("Cover", "getcover", {"view": "default"}, ("album_name", "album_artist_name="), False),
        ("Cover", "getcover", {"view": "default"}, ("artist_name",), False),
        ("Stream", "stream", {}, ("id", "extension=mp3"), False),
        ("Stream", "transcode", {"format": "mp3", "bitrate": 320000}, ("id",), False),
    ]
    for index, (api, method, _, prompts, post) in enumerate(commands, 1):
        detail = f" ({prompts[0]})" if method == "getcover" else ""
        print(f"{index:2}. {api}.{method}{detail}" + (" [write]" if post else ""))
    print(" 0. Logout and exit")
    while True:
        selection = input("\nAPI number: ").strip()
        if selection == "0":
            return
        if selection not in {str(i) for i in range(1, len(commands) + 1)}:
            print(f"Choose a number from 0 to {len(commands)}.")
            continue
        api, method, defaults, prompts, post = commands[int(selection) - 1]
        params = dict(defaults)
        try:
            for prompt in prompts:
                key, separator, default = prompt.rstrip("?").partition("=")
                value = input(f"{prompt}: ").strip()
                if not value and prompt.endswith("?"):
                    continue
                if not value and not separator:
                    raise ValueError(f"{key} is required.")
                params[key] = value or default
            extension = params.pop("extension", "mp3") if api == "Stream" else None
            if extension is not None and not re.fullmatch(r"[A-Za-z0-9]{1,10}", extension):
                raise ValueError("Invalid audio extension.")
            print_response(client.request(AUDIO + api, method, params, post=post,
                                          extension=extension))
        except (OSError, ValueError) as error:
            print(f"Request failed: {error}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    connection = parser.add_mutually_exclusive_group()
    connection.add_argument("--url", help="Connect directly to a DSM base URL.")
    connection.add_argument("--mock", action="store_true", help="Connect to the local mock on port 18080.")
    parser.add_argument("--account", help="DSM account. Defaults to tester for the local mock.")
    parser.add_argument("--otp", action="store_true", help="Prompt for a DSM one-time code.")
    parser.add_argument("--library", choices=("shared", "personal"), default="shared")
    args = parser.parse_args()
    client = None
    try:
        quick_id = input("QuickConnect ID: ") if not (args.mock or args.url) else None
        account = args.account or ("tester" if args.mock else input("DSM account: ").strip())
        password = "secret" if args.mock and account == "tester" else getpass.getpass("DSM password: ")
        otp = getpass.getpass("DSM OTP: ") if args.otp else ""
        if quick_id is not None:
            print("Discovering the NAS through QuickConnect...", flush=True)
            url = quickconnect_url(urllib.request.build_opener(NoRedirect()), quick_id)
            print(f"NAS endpoint: {url}")
        else:
            url = args.url or "http://127.0.0.1:18080"
            parts = urllib.parse.urlsplit(url)
            if (parts.scheme not in ("http", "https") or not parts.hostname
                    or parts.username is not None or parts.path not in ("", "/")
                    or parts.query or parts.fragment):
                parser.error("--url must be an HTTP(S) origin, e.g. https://nas.example.com:5001")
        client = Client(url)
        client.login(account, password, otp)
        print("Logged in.")
        choose(client, args.library)
    except (KeyboardInterrupt, EOFError):
        print()
    except (OSError, ValueError) as error:
        print(f"Connection failed: {error}")
        return 1
    finally:
        if client is not None and client.sid:
            try:
                print_response(client.request(AUTH, "logout", {"session": "AudioStation"}, post=True))
            except OSError as error:
                print(f"Logout failed: {error}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
