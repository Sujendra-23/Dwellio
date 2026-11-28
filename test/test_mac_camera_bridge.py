import http.client
import threading
import unittest

from http.server import ThreadingHTTPServer
from tool.mac_camera_bridge import make_handler


class FakeCamera:
    calls = 0

    def get_frame(self):
        self.calls += 1
        return b"\xff\xd8test-frame\xff\xd9"


class CameraBridgeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.camera = FakeCamera()
        cls.server = ThreadingHTTPServer(
            ("127.0.0.1", 0), make_handler(cls.camera, "test-only-token")
        )
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.thread.join()

    def setUp(self):
        self.camera.calls = 0

    def request(self, path, headers=None):
        connection = http.client.HTTPConnection(*self.server.server_address, timeout=2)
        try:
            connection.request("GET", path, headers=headers or {})
            response = connection.getresponse()
            return response.status, dict(response.getheaders()), response.read()
        finally:
            connection.close()

    def test_health_does_not_start_camera(self):
        status, _, body = self.request("/health")
        self.assertEqual(status, 200)
        self.assertIn(b'dwellio-camera', body)
        self.assertEqual(self.camera.calls, 0)

    def test_frame_requires_the_test_session_token(self):
        for headers in ({}, {"Authorization": "Bearer incorrect"}):
            status, _, _ = self.request("/frame.jpg", headers)
            self.assertEqual(status, 401)
        self.assertEqual(self.camera.calls, 0)

    def test_camera_frame_is_not_cacheable(self):
        status, headers, body = self.request(
            "/frame.jpg", {"Authorization": "Bearer test-only-token"}
        )
        self.assertEqual(status, 200)
        self.assertEqual(headers["Content-Type"], "image/jpeg")
        self.assertEqual(headers["Cache-Control"], "no-store")
        self.assertEqual(body, b"\xff\xd8test-frame\xff\xd9")

    def test_nonlocal_host_cannot_request_frames(self):
        status, _, _ = self.request("/frame.jpg", {
            "Host": "untrusted.example",
            "Authorization": "Bearer test-only-token",
        })
        self.assertEqual(status, 403)
        self.assertEqual(self.camera.calls, 0)


if __name__ == "__main__":
    unittest.main()
