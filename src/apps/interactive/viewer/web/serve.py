#!/usr/bin/env python3
# Serves a directory with the cross-origin isolation headers that wasm pthreads
# (SharedArrayBuffer) need, on 127.0.0.1 only. Usage: serve.py [DIR] [PORT]
import functools, http.server, sys

class Handler(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

d = sys.argv[1] if len(sys.argv) > 1 else "."
port = int(sys.argv[2]) if len(sys.argv) > 2 else 8000
http.server.ThreadingHTTPServer(("127.0.0.1", port),
    functools.partial(Handler, directory=d)).serve_forever()
