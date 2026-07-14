import http.client
import os
import tempfile
import threading
import unittest

import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "lib"))
from file_server import create_server


class FileServerTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        with open(os.path.join(self.temp.name, "video.mp4"), "wb") as output:
            output.write(b"0123456789")
        with open(os.path.join(self.temp.name, "index.m3u8"), "w") as output:
            output.write("#EXTM3U\n")
        self.server = create_server("127.0.0.1", 0, self.temp.name)
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.port = self.server.server_address[1]

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.temp.cleanup()

    def request(self, path, headers=None):
        connection = http.client.HTTPConnection("127.0.0.1", self.port)
        connection.request("GET", path, headers=headers or {})
        response = connection.getresponse()
        body = response.read()
        connection.close()
        return response, body

    def test_hls_mime_and_no_cache(self):
        response, body = self.request("/index.m3u8")
        self.assertEqual(response.status, 200)
        self.assertEqual(response.getheader("Content-Type"), "application/vnd.apple.mpegurl")
        self.assertIn("no-cache", response.getheader("Cache-Control"))
        self.assertEqual(body, b"#EXTM3U\n")

    def test_byte_range(self):
        response, body = self.request("/video.mp4", {"Range": "bytes=2-5"})
        self.assertEqual(response.status, 206)
        self.assertEqual(response.getheader("Content-Range"), "bytes 2-5/10")
        self.assertEqual(body, b"2345")

    def test_does_not_list_directories(self):
        response, _ = self.request("/")
        self.assertEqual(response.status, 404)

    def test_blocks_parent_traversal(self):
        response, _ = self.request("/../etc/passwd")
        self.assertEqual(response.status, 404)


if __name__ == "__main__":
    unittest.main()
