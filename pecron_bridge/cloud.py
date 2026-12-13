"""The station through the Pecron cloud, kept under its daily request limit."""

import errno
import json
import os
import socket
import time
import urllib.error
import urllib.request

from .common import vendored
from .errors import CloudError, StoreError
from .store import device_id, helper, saved_store

# The cloud allows about 1280 requests per account a day; one every 75 s stays
# under that even with the panel open all day. Between requests the last
# answer is served from a cache in $XDG_RUNTIME_DIR.
CLOUD_MIN_INTERVAL = 75
# The station reports to the cloud when its values change and otherwise only
# every ten minutes or so, so an old reading alone does not mean it is gone.
# Past this age the cloud's own online flag is asked, one request more.
CLOUD_STALE = 300
# Code the cloud answers with once the daily limit is spent; it is then left
# alone this long.
CLOUD_LIMIT_CODE = 4026
CLOUD_LIMIT_PAUSE = 3600
# The limit, roughly, for the panel's count of requests made today.
CLOUD_DAILY_LIMIT = 1280
# From this many requests in a day, reads slow down to CLOUD_SAVING_INTERVAL
# so the rest of the day fits under the limit; the panel's count turns the
# warning colour at the same point.
CLOUD_SAVING_FROM = 1000
CLOUD_SAVING_INTERVAL = 300
# The online flag costs a request of its own: it is asked once as soon as a
# reading goes stale, then at most this often. A fresh report from the
# station answers it for free.
CLOUD_ONLINE_INTERVAL = 600
CLOUD_TIMEOUT = 10.0
# A send that timed out may still have landed, and a slow mobile network
# should not turn one click into minutes of retries.
CLOUD_WRITE_ATTEMPTS = 2
# A switch sent through the cloud reaches the station in a few seconds, and
# each confirming read is a request of its own.
CLOUD_CONFIRM_DELAY = 5.0
CLOUD_CONFIRM_ATTEMPTS = 3
# Errors that say this computer has no way out, rather than that the cloud
# failed: a second try a few seconds later fails the same.
NO_NETWORK_ERRNOS = (errno.ENETUNREACH, errno.ENETDOWN, errno.EHOSTUNREACH)


def no_network(error):
    """Whether a failed request found no network at all: the name not
    resolved, or no route out."""
    reason = getattr(error, "reason", error)
    return isinstance(reason, socket.gaierror) or getattr(reason, "errno", None) in NO_NETWORK_ERRNOS


def has_internet_route():
    """Whether this computer has a default route, the way to the cloud. With
    none, as when the router is off, the cloud is not worth trying. Asks the
    kernel only; True when it can't tell."""
    try:
        code, out = helper(["ip", "-j", "route", "show", "default"])
        return code != 0 or bool(json.loads(out or "[]"))
    except (StoreError, ValueError):
        return True


def cloud_cache_path():
    runtime = os.environ.get("XDG_RUNTIME_DIR") or "/tmp"
    return os.path.join(runtime, f"pecron-cloud-{os.getuid()}.json")


def cloud_requests_today(cache):
    """How many cloud requests this computer made today, from the cache."""
    return cache.get("requests", 0) if cache.get("day") == time.strftime("%Y-%m-%d") else 0


def cloud_value(value, dtype):
    """A TSL value from its REST text, typed the way a local reading is."""
    if isinstance(value, (dict, list, bool, int, float)):
        return value
    text, kind = str(value), str(dtype).upper()
    try:
        if kind in ("INT", "ENUM"):
            return int(float(text))
        if kind in ("FLOAT", "DOUBLE"):
            return float(text)
        if kind == "BOOL":
            return text.strip().lower() in ("true", "1")
        if kind in ("STRUCT", "ARRAY"):
            return json.loads(text)
    except ValueError:
        pass
    return text


class CloudTransport:
    """The station through the Pecron cloud's REST API, with the account kept
    in the secret store by `cloud enable`. The cloud holds what the station
    last reported, so a reading carries read_at, when it was sent, and a
    station that stopped reporting gives none.

    Shaped like the other transports for Station; there is no session to
    open or close."""

    def __init__(self, config_path, device):
        self.config_path = config_path
        self.device = device
        self.controls = device["tsl_cache"]
        self.last_error = ""
        # The last request failed for want of any network: not worth another.
        self.no_network = False
        # When the latest reading was sent by the station, in Unix seconds.
        self.read_at = None
        # Set to skip the cache, for confirming a switch.
        self.fresh = False
        self._store = None
        self._session = None

    def connect(self):
        return True

    def disconnect(self):
        pass

    def region(self):
        (constants,) = vendored("constants")
        return constants.REGIONS.get(self.device.get("region") or "na") or constants.REGIONS["na"]

    def store(self):
        if self._store is None:
            self._store = saved_store(self.config_path, self.device)
        return self._store

    def token(self, renew=False):
        """The saved session, or a new one from the saved account once it has
        expired or been refused."""
        if self._session is None and not renew:
            try:
                self._session = json.loads(self.store().get(device_id(self.device), "cloud_token") or "{}")
            except ValueError:
                self._session = {}
        session = self._session or {}
        if not renew and session.get("token") and session.get("expires_at", 0) > time.time() + 60:
            return session["token"]
        owner = device_id(self.device)
        email = self.store().get(owner, "cloud_email")
        password = self.store().get(owner, "cloud_password")
        if not email or not password:
            raise CloudError("no cloud account saved; sign in to the cloud again")
        cloud, = vendored("cloud_api")
        self.count_request()
        try:
            fresh = cloud.login(email, password, self.region())
        except RuntimeError as error:
            raise CloudError(f"cloud sign-in failed: {error}") from error
        except (urllib.error.URLError, TimeoutError, ConnectionError) as error:
            self.no_network = no_network(error)
            raise CloudError("cloud unreachable") from error
        self._session = {"token": fresh["token"], "expires_at": fresh.get("expires_at", 0)}
        self.store().put(owner, "cloud_token", json.dumps(self._session))
        return self._session["token"]

    def request(self, path, body=None):
        """One API call. Returns the answer's data, signing in again once if
        the session is refused."""
        for renew in (False, True):
            request = urllib.request.Request(
                self.region()["base_url"] + path,
                data=None if body is None else json.dumps(body).encode(),
            )
            request.add_header("Authorization", self.token(renew))
            if body is not None:
                request.add_header("Content-Type", "application/json")
            self.count_request()
            try:
                with urllib.request.urlopen(request, timeout=CLOUD_TIMEOUT) as response:
                    answer = json.loads(response.read())
            except urllib.error.HTTPError as error:
                if error.code in (401, 403) and not renew:
                    continue
                raise CloudError(f"cloud answered HTTP {error.code}") from error
            except (urllib.error.URLError, TimeoutError, ConnectionError) as error:
                self.no_network = no_network(error)
                raise CloudError("cloud unreachable") from error
            except ValueError as error:
                raise CloudError("cloud sent an unreadable answer") from error
            code = answer.get("code")
            if code == 200:
                return answer.get("data")
            if code == CLOUD_LIMIT_CODE:
                self.save_cache(paused_until=time.time() + CLOUD_LIMIT_PAUSE)
                raise CloudError("daily cloud request limit reached; trying again in an hour")
            if renew:
                raise CloudError(f"cloud refused the request (code {code}): {answer.get('msg', '')}".rstrip(": "))
        raise CloudError("cloud refused the session")

    def count_request(self):
        """Count a request against today's, the cloud's limit being daily."""
        cache = self.load_cache()
        self.save_cache(day=time.strftime("%Y-%m-%d"), requests=cloud_requests_today(cache) + 1)

    def load_cache(self):
        try:
            with open(cloud_cache_path(), encoding="utf-8") as handle:
                cache = json.load(handle)
        except (OSError, ValueError):
            return {}
        return cache if isinstance(cache, dict) and cache.get("device_key") == self.device.get("device_key") else {}

    def save_cache(self, **changes):
        cache = {**self.load_cache(), **changes, "device_key": self.device.get("device_key")}
        path = cloud_cache_path()
        try:
            descriptor = os.open(path + ".tmp", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
            with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
                json.dump(cache, handle)
            os.replace(path + ".tmp", path)
        except OSError:
            pass

    def fetch(self):
        """The station's properties from the cloud: (kv, read_at)."""
        pk, dk = self.device["product_key"], self.device["device_key"]
        data = self.request(f"/v2/binding/enduserapi/getDeviceBusinessAttributes?pk={pk}&dk={dk}") or {}
        kv, sent = {}, []
        for item in data.get("customizeTslInfo") or []:
            value = item.get("resourceValce", "")  # sic, the API's spelling
            if item.get("resourceCode") and value != "":
                kv[item["resourceCode"]] = cloud_value(value, item.get("dataType"))
            try:
                sent.append(int(item["createTime"]) / 1000)
            except (KeyError, TypeError, ValueError):
                pass
        return kv, max(sent) if sent else None

    def online(self):
        """The cloud's own word on whether the station is connected to it,
        from the account's device list; None when it does not say."""
        data = self.request("/v2/binding/enduserapi/userDeviceList?pageSize=50&pageNum=1") or {}
        for device in data.get("list") or []:
            if device.get("deviceKey") == self.device.get("device_key"):
                status = device.get("onlineStatus")
                return None if status is None else status == 1
        return None

    @staticmethod
    def ask_online(cache, read_at, now):
        """Whether to ask the cloud's online flag for a reading past
        CLOUD_STALE: at once the first time, as a station switched off stops
        reporting, then every CLOUD_ONLINE_INTERVAL. A recent report says
        nothing about a station that has since gone quiet."""
        asked = cache.get("asked_at", 0)
        if cache.get("online") is None or asked < (read_at or 0) + CLOUD_STALE:
            return True
        return now - asked >= CLOUD_ONLINE_INTERVAL

    def read_status(self):
        self.read_at = None
        self.last_error = ""
        self.no_network = False
        now = time.time()
        cache = self.load_cache()
        try:
            if cache.get("paused_until", 0) > now:
                raise CloudError("daily cloud request limit reached; waiting before trying again")
            saving = cloud_requests_today(cache) >= CLOUD_SAVING_FROM
            interval = CLOUD_SAVING_INTERVAL if saving else CLOUD_MIN_INTERVAL
            online = cache.get("online")
            if self.fresh or now - cache.get("fetched_at", 0) >= interval or not cache.get("kv"):
                kv, read_at = self.fetch()
                changes = {"fetched_at": now, "kv": kv, "read_at": read_at}
                if read_at is not None and now - read_at <= CLOUD_STALE:
                    # A recent report is proof enough that it is online.
                    online = True
                    changes.update(online=True, online_at=now)
                elif self.ask_online(cache, read_at, now):
                    online = self.online()
                    changes.update(online=online, online_at=now, asked_at=now)
                self.save_cache(**changes)
            else:
                kv, read_at = cache["kv"], cache.get("read_at")
        except (CloudError, StoreError) as error:
            self.last_error = str(error)
            return {}
        if online is False or read_at is None:
            minutes = round((now - read_at) / 60) if read_at else None
            self.last_error = (f"station offline; last reported {minutes} min ago" if minutes is not None
                               else "station has not reported to the cloud")
            return {}
        self.read_at = read_at
        return kv

    def send_control(self, dp_id, on, dtype="BOOL", verify=False):
        code = next((code for code, control in self.controls.items() if control.get("id") == dp_id), None)
        if code is None:
            return False
        return self.send_controls([(code, dp_id, on, dtype)])

    def send_controls(self, items):
        """Write several (code, id, value, type) in one request; the API
        takes a list."""
        pk, dk = self.device["product_key"], self.device["device_key"]
        data = [{code: bool(value) if dtype.upper() == "BOOL" else int(value)} for code, _, value, dtype in items]
        self.no_network = False
        try:
            self.request("/v2/binding/enduserapi/batchControlDevice", {
                "data": json.dumps(data),
                "deviceList": [{"productKey": pk, "deviceKey": dk}],
                "type": 2,
            })
        except (CloudError, StoreError) as error:
            self.last_error = str(error)
            return False
        return True


def cloud_usage(device):
    """Today's cloud requests for the panel, once the cloud is on."""
    if not device.get("cloud"):
        return {}
    try:
        with open(cloud_cache_path(), encoding="utf-8") as handle:
            cache = json.load(handle)
    except (OSError, ValueError):
        cache = {}
    if not isinstance(cache, dict) or cache.get("device_key") != device.get("device_key"):
        cache = {}
    return {"cloud_requests": cloud_requests_today(cache), "cloud_limit": CLOUD_DAILY_LIMIT}
