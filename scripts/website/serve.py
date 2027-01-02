"""Match Pages extensionless links while serving only the selected directory."""
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from functools import partial
import sys

class Pages(SimpleHTTPRequestHandler):
    def translate_path(self, path):
        target = Path(super().translate_path(path))
        if not target.suffix and target.with_suffix('.html').is_file():
            return str(target.with_suffix('.html'))
        return str(target)

ThreadingHTTPServer(('127.0.0.1', int(sys.argv[1])), partial(Pages, directory=sys.argv[2])).serve_forever()
