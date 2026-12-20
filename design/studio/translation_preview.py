"""Serve the Studio translation source view on this machine, without a client build."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import re
import shutil

STUDIO = Path(__file__).resolve().parent
VIEW = STUDIO / 'translation'
ROOT = STUDIO.parents[1]
PHOTOS = ('fly_3.jpg', 'fly_1.jpg', 'sleep_4.jpg', 'eat_3.jpg')


def read(path):
    return path.read_text(encoding='utf-8')


def sheet_links():
    sheets = json.loads(read(VIEW / 'mapping.json'))
    if len(sheets) != 6:
        raise ValueError('Expected six reference sheets')
    for sheet in sheets:
        if not re.fullmatch(r'translate_sheet_0[1-6]_[a-z_]+\.png', sheet['file']):
            raise ValueError('Invalid reference image name')
        links = []
        for name, anchor in sheet['refs']:
            path = (ROOT / name).resolve()
            companion_source = path.parent == (ROOT/'apps/companion').resolve() and path.name in {'engine.py','pairing.py','server.py'}
            if not path.is_relative_to(ROOT) or (not companion_source and path.suffix not in {'.dart', '.kt', '.swift'}):
                raise ValueError('Unexpected reference source')
            source = read(path)
            if not anchor or source.count(anchor) != 1:
                raise ValueError(f'Check the mapping for {name} and {anchor}')
            line = source.count('\n', 0, source.index(anchor)) + 1
            links.append(f'{name}:{line} · {anchor}')
        sheet['refs'] = links
    return sheets


def preview():
    # Load the same sources as the full editor. The data contains only paths,
    # annotations and line numbers, never the referenced client source.
    data = dict(
        readOnly=True,
        profiles=json.loads(read(STUDIO / 'catalog.json'))['profiles'],
        photos={name: '/photos/' + name for name in PHOTOS},
        sheets=sheet_links(),
        spec=read(ROOT / 'docs/live-translate/purelive_studio_translate_ui_spec.md'),
    )
    payload = json.dumps(data, ensure_ascii=False).replace('<', r'\u003c')
    setup = 'window.studioReview=' + payload + ';\n'
    setup += "window.studioReview.close=()=>setViewMode('single');\n"
    setup += read(VIEW / 'clients.js')
    return (read(VIEW / 'index.html')
            .replace('/*client-styles*/', read(VIEW / 'clients.css'))
            .replace('/*client-script*/', setup)
            .replace('astra-6.3-max · v1.1 设计参考', '源码预览 · 只读')
            .encode('utf-8'))


class Viewer(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.headers.get('Host') != '127.0.0.1:' + str(self.server.server_port):
            return self.send_error(404)
        route = self.path.partition('?')[0]
        try:
            if route == '/':
                payload = preview()
                self.headers_for('text/html; charset=utf-8', len(payload))
                self.wfile.write(payload)
                return
            if route in {'/photos/' + photo for photo in PHOTOS}:
                file = STUDIO.parent / 'assets' / route.split('/')[-1]
                mime = 'image/jpeg'
            elif re.fullmatch(r'/translate_sheet_0[1-6]_[a-z_]+\.png', route):
                file = VIEW / route[1:]
                mime = 'image/png'
            else:
                return self.send_error(404)
            if file.is_symlink() or not file.is_file():
                return self.send_error(404)
            with file.open('rb') as image:
                self.headers_for(mime, file.stat().st_size)
                shutil.copyfileobj(image, self.wfile)
        except ConnectionError:
            pass
        except (ValueError, OSError, KeyError) as error:
            print('Refresh after checking the Studio sources:', error, flush=True)
            self.send_error(503, 'Studio sources temporarily unavailable')

    def headers_for(self, mime, length):
        self.send_response(200)
        self.send_header('Content-Type', mime)
        self.send_header('Content-Length', str(length))
        self.send_header('Cache-Control', 'no-store')
        self.send_header('X-Content-Type-Options', 'nosniff')
        self.send_header('Content-Security-Policy',
            "default-src 'none'; img-src 'self' data:; style-src 'unsafe-inline'; "
            "script-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'")
        self.end_headers()

    def log_message(self, *args):
        pass


if __name__ == '__main__':
    import argparse
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument('--port', type=int, default=18664)
    with ThreadingHTTPServer(('127.0.0.1', args.parse_args().port), Viewer) as server:
        print(f'http://127.0.0.1:{server.server_port}/', flush=True)
        server.serve_forever()
