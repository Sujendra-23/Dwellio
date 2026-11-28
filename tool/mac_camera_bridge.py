#!/usr/bin/env python3
"""Development-only, authenticated loopback camera feed for iOS Simulator.

Uses the installed ffmpeg AVFoundation input. Frames stay in RAM; audio is off.
The camera is released after five seconds without preview requests.
"""

import argparse
import json
import os
import secrets
import shutil
import subprocess
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


class Camera:
    def __init__(self, directory, device="MacBook Air Camera"):
        self.directory = directory
        self.device = device
        self.condition = threading.Condition()
        self.process = None
        self.frame = None
        self.frame_time = 0.0
        self.last_request = 0.0
        self.closed = False
        threading.Thread(target=self._idle_watch, daemon=True).start()

    def get_frame(self):
        with self.condition:
            self.last_request = time.monotonic()
            if self.process is None or self.process.poll() is not None:
                self.frame = None
                log = (self.directory / "capture.log").open("ab")
                try:
                    self.process = subprocess.Popen(
                        [shutil.which("ffmpeg"), "-hide_banner", "-loglevel", "warning",
                         "-f", "avfoundation", "-framerate", "30", "-video_size", "1280x720",
                         "-pixel_format", "nv12",
                         "-i", f"{self.device}:none", "-an", "-vf", "fps=8,scale=640:-2",
                         "-c:v", "mjpeg", "-q:v", "5", "-f", "image2pipe", "pipe:1"],
                        stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=log,
                    )
                finally:
                    log.close()
                threading.Thread(target=self._read_frames, args=(self.process,), daemon=True).start()
            deadline = time.monotonic() + 4
            while not self.frame or time.monotonic() - self.frame_time > 2:
                remaining = deadline - time.monotonic()
                if remaining <= 0 or self.process.poll() is not None:
                    return None
                self.condition.wait(remaining)
            return self.frame

    def _read_frames(self, process):
        buffer = bytearray()
        while data := process.stdout.read(8192):
            buffer.extend(data)
            while True:
                start = buffer.find(b"\xff\xd8")
                end = buffer.find(b"\xff\xd9", max(0, start + 2))
                if start < 0 or end < 0:
                    break
                frame = bytes(buffer[start:end + 2])
                del buffer[:end + 2]
                with self.condition:
                    if self.process is not process:
                        return
                    self.frame = frame
                    self.frame_time = time.monotonic()
                    self.condition.notify_all()
            if len(buffer) > 2_000_000:
                buffer.clear()
        process.stdout.close()
        with self.condition:
            self.condition.notify_all()

    def _idle_watch(self):
        while not self.closed:
            time.sleep(1)
            with self.condition:
                if self.process and time.monotonic() - self.last_request > 5:
                    process = self.process
                    self.process = None
                    self.frame = None
                    process.terminate()
                    try:
                        process.wait(timeout=2)
                    except subprocess.TimeoutExpired:
                        process.kill()

    def close(self):
        self.closed = True
        with self.condition:
            if self.process:
                self.process.terminate()
                self.process = None
            self.frame = None


def make_handler(camera, token):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def respond(self, status, content, content_type="application/json"):
            self.send_response(status)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(content)))
            self.send_header("Cache-Control", "no-store")
            self.send_header("X-Content-Type-Options", "nosniff")
            self.end_headers()
            try:
                self.wfile.write(content)
            except (BrokenPipeError, ConnectionResetError):
                pass

        def do_GET(self):
            # Reject browser DNS-rebinding requests; no CORS headers are emitted.
            host = self.headers.get("Host", "").split(":")[0]
            if host not in ("localhost", "127.0.0.1"):
                return self.respond(403, b'{"error":"loopback only"}')
            if self.path == "/health":
                return self.respond(200, b'{"service":"dwellio-camera","ok":true}')
            if self.path != "/frame.jpg":
                return self.respond(404, b'{"error":"not found"}')
            auth = self.headers.get("Authorization", "")
            if not secrets.compare_digest(auth.encode(), f"Bearer {token}".encode()):
                return self.respond(401, b'{"error":"unauthorized"}')
            frame = camera.get_frame()
            if frame is None:
                return self.respond(503, b'{"error":"Camera not ready. Allow Mac camera access, then retry."}')
            return self.respond(200, frame, "image/jpeg")

    return Handler


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=8746)
    parser.add_argument("--device", default="MacBook Air Camera")
    args = parser.parse_args()
    if not shutil.which("ffmpeg"):
        parser.error("ffmpeg is required; install it with brew install ffmpeg")
    directory = Path.home() / "Library/Caches/Dwellio/camera-bridge"
    directory.mkdir(parents=True, exist_ok=True, mode=0o700)
    directory.chmod(0o700)
    config = directory / "defines.json"
    token = secrets.token_urlsafe(32)
    camera = Camera(directory, args.device)
    server = ThreadingHTTPServer(("127.0.0.1", args.port), make_handler(camera, token))
    (directory / "bridge.pid").write_text(str(os.getpid()))
    config.touch(mode=0o600, exist_ok=True)
    config.chmod(0o600)
    config.write_text(json.dumps({"DWELLIO_MAC_CAMERA_TOKEN": token,
                                  "DWELLIO_MAC_CAMERA_PORT": args.port}))
    print(f"Mac camera bridge on loopback port {args.port}. No audio or saved frames.", flush=True)
    print(f"iOS debug defines: {config}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        camera.close()
        server.server_close()


if __name__ == "__main__":
    main()
