import time
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer


class Segments(SimpleHTTPRequestHandler):
    interrupted = False

    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory="build/ab-adaptive", **kwargs)

    def do_GET(self):
        if self.path.endswith(".m4s"):
            time.sleep(0.06)
        if self.path.endswith("chunk-stream0-00002.m4s") and not Segments.interrupted:
            Segments.interrupted = True
            self.send_error(503)
            return
        super().do_GET()


ThreadingHTTPServer(("127.0.0.1", 19783), Segments).serve_forever()
