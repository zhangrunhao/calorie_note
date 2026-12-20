"""Shared local file and diagnostic boundaries for the two one-shot commands."""

import argparse
import os
import sys
import tempfile
import time
from pathlib import Path

from snapshot import Invalid, encode, loads, require

REPO = Path(__file__).resolve().parents[2]
FIXTURE = REPO / 'tools/notion/fixtures/source.json'


def now_ms():
    return time.time_ns() // 1_000_000


def _private(path):
    info = path.stat()
    return info.st_uid == os.getuid() and not info.st_mode & 0o077


def input_file(path):
    source = path.resolve(strict=True)
    require(source.is_file(), 'input')
    if source != FIXTURE:
        require(REPO not in source.parents and _private(source.parent), 'private-input')
    return source


def _destination(path):
    folder = path.parent.resolve(strict=True)
    require(folder != REPO and REPO not in folder.parents and _private(folder), 'private-output')
    target = folder / path.name
    require(path.name not in ('', '.', '..') and not os.path.lexists(target), 'output-exists')
    return target


def publish(path, document):
    target = _destination(path)
    raw = encode(document)
    temp = None
    try:
        with tempfile.NamedTemporaryFile(dir=target.parent, delete=False) as handle:
            temp = Path(handle.name)
            handle.write(raw)
            handle.flush()
            os.fsync(handle.fileno())
        check = temp.read_bytes()
        require(check == raw and loads(check) == document, 'verification')
        # A concurrent writer must win, not be silently replaced by rename().
        os.link(temp, target)
    finally:
        if temp is not None:
            temp.unlink(missing_ok=True)


class Arguments(argparse.ArgumentParser):
    def error(self, message):
        raise Invalid('arguments')


def command(parser, argv, produce):
    parser.add_argument('--output', required=True, type=Path, help='New file in a private directory outside the repo')
    try:
        args = parser.parse_args(argv)
        target = _destination(args.output)
        data = produce(args)
        publish(target, data)
    except Invalid as error:
        category = str(error)
    except OSError:
        category = 'io'
    except KeyboardInterrupt:
        category = 'cancelled'
    except (ValueError, LookupError, TypeError, AttributeError, ArithmeticError, RuntimeError):
        # Never forward a parsing error or a fragment of the source to the terminal.
        category = 'invalid-response'
    else:
        counts = [f'{k}={len(v)}' for k, v in data.items() if isinstance(v, list)]
        print(parser.prog, 'ok', *counts)
        return 0
    print(parser.prog, 'failed:', category, file=sys.stderr)
    return 1
