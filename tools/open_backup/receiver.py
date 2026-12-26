"""Loopback-only receiver for complete JSON backups."""

import argparse
import json
import os
from datetime import datetime, timedelta
from functools import partial
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from itertools import count
from pathlib import Path
from tempfile import NamedTemporaryFile


def reject_constant(value):
    raise ValueError("Invalid JSON number")


def snapshot_name(body):
    root = json.loads(body.decode("utf-8"), parse_constant=reject_constant)
    if not isinstance(root, dict) or type(root.get("createdAt")) is not int:
        raise ValueError("Expected integer createdAt")
    epoch_utc = datetime(1970, 1, 1)
    timestamp = epoch_utc + timedelta(milliseconds=root["createdAt"])
    return f"{timestamp:%Y-%m-%d_%H%M%S}_{timestamp.microsecond // 1000:03d}"


def save_backup(directory, name, body):
    # Publish only a complete file. A hard link creates the final name exclusively.
    with NamedTemporaryFile(dir=directory) as pending:
        pending.write(body)
        pending.flush()
        for index in count():
            suffix = f"_{index}" if index else ""
            try:
                os.link(pending.name, directory / f"{name}{suffix}.json")
                return
            except FileExistsError:
                continue


class BackupHandler(BaseHTTPRequestHandler):
    def __init__(self, *args, directory):
        self.directory = directory
        super().__init__(*args)

    def do_POST(self):
        if self.path != "/v1/backups":
            return self.send_error(404)
        if self.headers.get_content_type() != "application/json":
            return self.send_error(415)
        lengths = self.headers.get_all("Content-Length", [])
        if len(lengths) != 1 or "Transfer-Encoding" in self.headers:
            return self.send_error(400)
        try:
            length = int(lengths[0])
            if length <= 0:
                return self.send_error(400)
            body = self.rfile.read(length)
            if len(body) != length:
                return self.send_error(400)
            name = snapshot_name(body)
        except (ValueError, OverflowError, RecursionError):
            return self.send_error(400)
        try:
            save_backup(self.directory, name, body)
        except OSError:
            return self.send_error(500)
        self.send_response(204)
        self.end_headers()

    def log_message(self, format, *args):
        pass


def create_server(directory, port):
    handler = partial(BackupHandler, directory=directory)
    return ThreadingHTTPServer(("127.0.0.1", port), handler)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--directory", type=Path, required=True)
    parser.add_argument("--port", type=int, default=8765)
    args = parser.parse_args()
    if not args.directory.is_dir():
        parser.error("--directory must be an existing directory")
    with create_server(args.directory, args.port) as server:
        print(f"Backup directory: {args.directory.resolve()}", flush=True)
        server.serve_forever()


if __name__ == "__main__":
    main()
