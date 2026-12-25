"""Share a single upstream read across AVPlayer's burst of overlapping range requests."""

from __future__ import annotations

import asyncio
import re

import httpx
from fastapi.responses import StreamingResponse

if __package__:
    from . import mp4_header
else:
    import mp4_header

# A short song can trigger dozens of overlapping open-ended probes followed by
# gap reads. Keep those bytes in transit only. Long media and seeks far ahead
# use the ordinary direct proxy path.
MAX_BYTES = 8 * 1024 * 1024
MAX_WINDOWS = 3
IDLE_SECONDS = 1.0
JOIN_SECONDS = 3.0
PROGRESS_TIMEOUT = 30.0  # Match the direct proxy's read timeout, including trickle reads.
CHUNK = 64 * 1024
RANGE = re.compile(r"bytes=([0-9]{1,12})-([0-9]{0,12})")
_windows: dict[tuple[str, str], _Window] = {}
_pumps: set[asyncio.Task] = set()


class _Window:
    def __init__(self, key, size, upstream, media_type):
        self.key = key
        self.size = size
        self.upstream = upstream
        self.media_type = media_type
        self.data = bytearray()
        self.changed = asyncio.Event()
        self.readers = 0
        self.done = False
        self.created = self.last_progress = asyncio.get_running_loop().time()
        self.expiry = None
        self.task = asyncio.create_task(self._pump())
        _pumps.add(self.task)
        self.task.add_done_callback(_pumps.discard)
        self._arm_expiry()

    def _arm_expiry(self):
        self.expiry = asyncio.get_running_loop().call_later(IDLE_SECONDS, self.close)

    def _remove(self):
        if self.expiry:
            self.expiry.cancel()
        if _windows.get(self.key) is self:
            del _windows[self.key]

    def close(self):
        self.done = True
        self._notify()
        self._remove()
        if not self.task.done() and not self.upstream.is_closed:
            self.task.cancel()

    def _notify(self):
        event, self.changed = self.changed, asyncio.Event()
        event.set()

    async def _pump(self):
        try:
            chunks = mp4_header.from_start(self.upstream.aiter_bytes(chunk_size=CHUNK))
            while True:
                try:
                    chunk = await asyncio.wait_for(anext(chunks), timeout=PROGRESS_TIMEOUT)
                except StopAsyncIteration:
                    break
                if len(self.data) + len(chunk) > self.size:
                    break
                self.data.extend(chunk)
                self.last_progress = asyncio.get_running_loop().time()
                self._notify()
        except (httpx.HTTPError, asyncio.TimeoutError):
            # A reader must never see a successful short response. Let the
            # player retry the missing range using a fresh upstream connection.
            pass
        finally:
            self.done = True
            if len(self.data) != self.size and not self.readers:
                self._remove()
            self._notify()
            await self.upstream.aclose()

    async def chunks(self, start: int, end: int):
        while start <= end:
            if start >= len(self.data):
                if self.done:
                    raise IOError("Interrupted audio stream")
                await self.changed.wait()
                continue
            stop = min(start + CHUNK, end + 1, len(self.data))
            yield bytes(self.data[start:stop])
            start = stop

    def response(self, start, end):
        headers = {
            "Accept-Ranges": "bytes",
            "Content-Length": str(end + 1 - start),
            "Content-Range": f"bytes {start}-{end}/{self.size}",
        }
        if "etag" in self.upstream.headers:
            headers["ETag"] = self.upstream.headers["etag"]
        return _RangeResponse(self, self.chunks(start, end), status_code=206,
                              headers=headers, media_type=self.media_type)


class _RangeResponse(StreamingResponse):
    """Release on disconnect even when ASGI is cancelled in send(), between yields."""

    def __init__(self, window, *args, **kwargs):
        self.window = window
        super().__init__(*args, **kwargs)

    async def __call__(self, scope, receive, send):
        window = self.window
        window.expiry.cancel()
        window.readers += 1
        try:
            await super().__call__(scope, receive, send)
        finally:
            window.readers -= 1
            if not window.readers and _windows.get(window.key) is window:
                if window.done and len(window.data) != window.size:
                    window._remove()
                else:
                    window._arm_expiry()


def join(key: tuple[str, str], byte_range: str):
    window = _windows.get(key)
    match = RANGE.fullmatch(byte_range)
    if not window or not match or (window.done and len(window.data) != window.size):
        return None
    now = asyncio.get_running_loop().time()
    # Retries must be able to open a fresh connection if this one stops
    # progressing. An existing slow reader still owns its slot in the RAM cap.
    if now - window.created > JOIN_SECONDS or (not window.done and now - window.last_progress > IDLE_SECONDS):
        return None
    start = int(match[1])
    end = min(int(match[2]) if match[2] else window.size - 1, window.size - 1)
    if start > end or start > len(window.data) + 4 * CHUNK:
        return None
    return window.response(start, end)


def begin(key: tuple[str, str], byte_range: str, upstream: httpx.Response, media_type: str):
    if (key in _windows or len(_windows) >= MAX_WINDOWS or upstream.status_code != 206
            or upstream.headers.get("content-encoding", "identity") != "identity"
            or media_type.split(";")[0].lower() != "audio/mp4"):
        return None
    length = upstream.headers.get("content-length", "")
    if not re.fullmatch(r"[0-9]{1,8}", length):
        return None
    size = int(length)
    if not CHUNK < size <= MAX_BYTES or byte_range not in ("bytes=0-", f"bytes=0-{size - 1}"):
        return None
    if upstream.headers.get("content-range") != f"bytes 0-{size - 1}/{size}":
        return None
    window = _windows[key] = _Window(key, size, upstream, media_type)
    return window.response(0, size - 1)


async def shutdown():
    windows = list(_windows.values())
    for window in windows:
        window.close()
    await asyncio.gather(*tuple(_pumps), return_exceptions=True)
    # Cancellation before the first event-loop turn skips the pump's finally.
    await asyncio.gather(*(w.upstream.aclose() for w in windows if not w.upstream.is_closed))
