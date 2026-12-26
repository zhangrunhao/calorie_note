import socket
import tempfile
import threading
import unittest
from http.client import HTTPConnection
from pathlib import Path
from unittest.mock import patch

from receiver import create_server

ENDPOINT = "/v1/backups"
HEADERS = {"Content-Type": "application/json"}
FIRST = '{ "createdAt": 1798272330123, "note": "虚构" }\n'.encode()
NAME = "2026-12-26_080530_123"


class ReceiverTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.directory = Path(temporary.name)
        self.server = create_server(self.directory, 0)
        self.addCleanup(self.server.server_close)
        thread = threading.Thread(target=self.server.serve_forever, args=(0.01,))
        thread.start()
        self.addCleanup(thread.join)
        self.addCleanup(self.server.shutdown)

    def connection(self):
        connection = HTTPConnection("127.0.0.1", self.server.server_port, timeout=3)
        self.addCleanup(connection.close)
        return connection

    def request(self, body=None, method="POST", path=ENDPOINT, headers=HEADERS):
        connection = self.connection()
        connection.request(method, path, body, headers)
        with connection.getresponse() as response:
            response.read()
            return response.status

    def files(self):
        return {path.name: path.read_bytes() for path in self.directory.iterdir()}

    def test_anonymous_upload_preserves_utf8_and_utc_milliseconds(self):
        self.assertEqual(self.request(FIRST), 204)
        self.assertEqual(self.files(), {f"{NAME}.json": FIRST})

    def test_out_of_order_completion_uses_snapshot_times(self):
        slow = self.connection()
        slow.request(
            "POST", ENDPOINT, FIRST[:-1], {**HEADERS, "Content-Length": str(len(FIRST))}
        )
        later = b'{"createdAt":1798272331001}'
        self.assertEqual(self.request(later), 204)
        expected = {"2026-12-26_080531_001.json": later}
        self.assertEqual(self.files(), expected)
        slow.send(FIRST[-1:])
        with slow.getresponse() as response:
            self.assertEqual(response.status, 204)
        expected[f"{NAME}.json"] = FIRST
        self.assertEqual(self.files(), expected)

    def test_collisions_add_suffixes_without_replacing_files(self):
        expected = {}
        for suffix in ("", "_1", "_2"):
            body = FIRST + b" " * len(expected)
            self.assertEqual(self.request(body), 204)
            expected[f"{NAME}{suffix}.json"] = body
        self.assertEqual(self.files(), expected)

    def test_interrupted_body_even_if_valid_json_is_not_saved(self):
        self.assertEqual(self.request(FIRST), 204)
        connection = self.connection()
        connection.request(
            "POST", ENDPOINT, FIRST[:-1], {**HEADERS, "Content-Length": str(len(FIRST))}
        )
        connection.sock.shutdown(socket.SHUT_WR)
        with connection.getresponse() as response:
            self.assertEqual(response.status, 400)
        self.assertEqual(self.files(), {f"{NAME}.json": FIRST})

    def test_write_failure_leaves_only_existing_backup(self):
        self.assertEqual(self.request(FIRST), 204)
        with tempfile.NamedTemporaryFile(dir=self.directory) as pending:
            pending.write(b"partial")
            with (
                patch("receiver.NamedTemporaryFile", return_value=pending),
                patch.object(pending, "write", side_effect=OSError("disk full")),
            ):
                self.assertEqual(self.request(FIRST), 500)
        self.assertEqual(self.files(), {f"{NAME}.json": FIRST})

    def test_no_listing_download_delete_or_other_upload_path(self):
        self.assertEqual(self.request(FIRST), 204)
        file_path = f"{ENDPOINT}/{NAME}.json"
        for path in (ENDPOINT, file_path):
            for method in ("GET", "DELETE"):
                self.assertEqual(self.request(method=method, path=path), 501)
        self.assertEqual(self.request(FIRST, path=file_path), 404)
        self.assertEqual(self.files(), {f"{NAME}.json": FIRST})

    def test_requires_json_with_top_level_integer_timestamp(self):
        self.assertEqual(
            self.request(FIRST, headers={"Content-Type": "text/plain"}), 415
        )
        for body in (
            b"{",
            b'{"row":{"createdAt":1}}',
            b'{"createdAt":true}',
            b'{"createdAt":1.2}',
            b'{"createdAt":"1"}',
            b'{"createdAt":1,"x":"\xff"}',
        ):
            with self.subTest(body=body):
                self.assertEqual(self.request(body), 400)
        self.assertEqual(self.files(), {})
