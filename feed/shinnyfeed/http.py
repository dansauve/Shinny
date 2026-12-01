"""Polite HTTP: one client, robots.txt per host, one retry with backoff, conditional GET."""

from __future__ import annotations

import os
import time
from collections.abc import Callable
from pathlib import Path
from urllib.parse import urlsplit
from urllib.robotparser import RobotFileParser

import httpx

from shinnyfeed import USER_AGENT

HEADERS = {"User-Agent": USER_AGENT, "Accept-Language": "en-CA,en;q=0.9,fr-CA;q=0.8"}


def make_client(**kwargs) -> httpx.Client:
    return httpx.Client(headers=HEADERS, timeout=30, follow_redirects=True, **kwargs)


class Fetcher:
    def __init__(self, client: httpx.Client, sleep: Callable[[float], None] = time.sleep):
        self.client = client
        self.sleep = sleep
        self._robots: dict[str, RobotFileParser | None] = {}

    def allowed(self, url: str) -> bool:
        parts = urlsplit(url)
        origin = f"{parts.scheme}://{parts.netloc}"
        if origin not in self._robots:
            parser: RobotFileParser | None = RobotFileParser()
            try:
                resp = self.client.get(f"{origin}/robots.txt")
                if resp.status_code == 200:
                    parser.parse(resp.text.splitlines())
                else:
                    parser = None  # no robots.txt (or blocked): treat as allowed
            except httpx.HTTPError:
                parser = None
            self._robots[origin] = parser
        parser = self._robots[origin]
        return parser is None or parser.can_fetch(USER_AGENT, url)

    def get(
        self, url: str, etag: str | None = None, last_modified: str | None = None
    ) -> httpx.Response:
        """GET with one retry on network errors and 5xx. Sends validators when given."""
        headers = {}
        if etag:
            headers["If-None-Match"] = etag
        if last_modified:
            headers["If-Modified-Since"] = last_modified
        last_exc: Exception | None = None
        resp: httpx.Response | None = None
        for attempt in range(2):
            try:
                resp = self.client.get(url, headers=headers)
                if resp.status_code < 500:
                    return resp
            except httpx.HTTPError as exc:
                last_exc = exc
            if attempt == 0:
                self.sleep(2)
        if resp is not None:
            return resp
        assert last_exc is not None
        raise last_exc


def write_atomic(path: Path, data: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_bytes(data)
    os.replace(tmp, path)
