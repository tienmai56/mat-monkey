"""Serve only the roomier-notes preview's bundled assets on loopback, never the checkout."""
import argparse
import mimetypes
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[2]
PREVIEW = ROOT / "Prototypes/NotesPreview/index.html"
FILES = {"/": PREVIEW, "/Prototypes/NotesPreview/": PREVIEW,
         "/Prototypes/NotesPreview/index.html": PREVIEW, "/styles.css": ROOT / "styles.css"}
for filename in ["fonts.css", "colors.css", "typography.css", "spacing.css", "base.css"]:
    FILES[f"/design-system/tokens/{filename}"] = ROOT / "design-system/tokens" / filename
for filename in ["BricolageGrotesque.woff2", "Archivo-normal.woff2", "Archivo-italic.woff2", "JetBrainsMono-normal.woff2"]:
    FILES[f"/assets/fonts/{filename}"] = ROOT / "assets/fonts" / filename
for filename in ["bw-sweep.jpg", "coach-help.jpg", "floor-drill.jpg", "grapple-match.jpg", "group-class.jpg", "gym-throw.jpg", "portrait-gi.jpg", "roll-gi.jpg", "roll-gi-2.jpg", "team-lineup.jpg"]:
    FILES[f"/assets/photos/{filename}"] = ROOT / "assets/photos" / filename
for name in ["calendar", "camera", "check", "chevron-down", "chevron-left", "chevron-right", "ellipsis", "image-plus", "link", "notebook-pen", "pencil", "plus", "share-2", "trash-2", "x"]:
    FILES[f"/assets/icons/{name}.svg"] = ROOT / "assets/icons" / f"{name}.svg"


class PreviewHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        self.serve(send_body=True)

    def do_HEAD(self):
        self.serve(send_body=False)

    def serve(self, send_body):
        path = FILES.get(urlsplit(self.path).path)
        if path is None or not path.is_file():
            self.send_error(404)
            return
        content = path.read_bytes()
        self.send_response(200)
        self.send_header("Content-Type", mimetypes.guess_type(str(path))[0] or "application/octet-stream")
        self.send_header("Content-Length", str(len(content)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        if send_body:
            self.wfile.write(content)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=4178)
    args = parser.parse_args()
    with ThreadingHTTPServer(("127.0.0.1", args.port), PreviewHandler) as server:
        print(f"Roomier-notes preview listening on loopback port {args.port}", flush=True)
        server.serve_forever()
