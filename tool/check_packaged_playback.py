import argparse
from contextlib import contextmanager
import ctypes as native
from http.server import BaseHTTPRequestHandler, HTTPServer, ThreadingHTTPServer
import json
import os
import re
from pathlib import Path
import secrets
import subprocess
import tempfile
import threading
import time

BROWSER_UA = ('Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36')


@contextmanager
def source(path, youtube, extractor, http_hls=False):
    if not youtube:
        fixture = Path(__file__).resolve().parents[1] / 'test/fixtures/blank-2160p.webm'
        if not fixture.is_file():
            raise RuntimeError('Missing VP9 fixture')
        assets = {'/fixture.webm': fixture.read_bytes()}
        if http_hls:
            folder = fixture.parent / 'hls'
            assets = {f'/{item.name}': item.read_bytes() for item in folder.iterdir() if item.is_file()}
            assets['/master.m3u8'] = (b'#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=300000,RESOLUTION=320x180,'
                                      b'FRAME-RATE=60,CODECS="avc1.42c015"\nmain.m3u8\n')
        requests = []

        class Media(BaseHTTPRequestHandler):
            def do_GET(self):
                requests.append(dict(self.headers))
                expected = {'User-Agent': BROWSER_UA, 'Referer': 'https://www.youtube.com/', 'Origin': 'https://www.youtube.com'}
                if http_hls:
                    # AdaptiveDemux2 forwards UA/Referer only. In the app these
                    # are loopback routes; the Dart relay adds Origin upstream.
                    expected.pop('Origin')
                missing = [name for name, value in expected.items() if self.headers.get(name) != value]
                if missing:
                    print(f'HTTP fixture rejected {self.path}: missing request context {missing}', flush=True)
                    self.send_error(400)
                    return
                data = assets.get(self.path)
                if data is None:
                    self.send_error(404)
                    return
                bounds = re.fullmatch(r'bytes=(\d+)-(\d*)', self.headers.get('Range', 'bytes=0-'))
                start = int(bounds[1]) if bounds else len(data)
                end = min(int(bounds[2]) if bounds and bounds[2] else len(data) - 1, len(data) - 1)
                if start > end:
                    self.send_error(416)
                    return
                self.send_response(206 if self.headers.get('Range') else 200)
                self.send_header('Accept-Ranges', 'bytes')
                kind = 'application/vnd.apple.mpegurl' if self.path.endswith('.m3u8') else 'video/mp4' if http_hls else 'video/webm'
                self.send_header('Content-Type', kind)
                self.send_header('Content-Length', str(end - start + 1))
                if self.headers.get('Range'):
                    self.send_header('Content-Range', f'bytes {start}-{end}/{len(data)}')
                self.end_headers()
                self.wfile.write(data[start:end + 1])

            def log_message(self, *args):
                pass

        with ThreadingHTTPServer(('127.0.0.1', 0), Media) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                route = '/master.m3u8' if http_hls else '/fixture.webm'
                yield dict(uri=f'http://127.0.0.1:{server.server_port}{route}', bitrate=300000 if http_hls else 40000000,
                           dimensions=[320, 180] if http_hls else [3840, 2160])
                if not requests:
                    raise RuntimeError('Packaged player made no HTTP requests')
            finally:
                server.shutdown()
        return
    java = path / 'runtime/bin/java.exe' if os.name == 'nt' else 'java'
    libs = extractor or path / 'extractor'
    query = dict(request=1, method='resolveHls', id='LXb3EKWsInQ', maxHeight=2160)
    result = subprocess.run([java, '-cp', str(libs / '*'), 'app.watchto.watchto.ExtractorKt'],
                            input=json.dumps(query) + '\n', capture_output=True,
                            encoding='utf-8', timeout=30, check=True)
    reply = next((json.loads(line[8:]) for line in result.stdout.splitlines()
                  if line.startswith('WATCHTO:')), None)
    if not reply or not reply.get('ok'):
        raise RuntimeError('4K acquisition failed: ' + str((reply or {}).get('error')))
    data = reply['data']
    if data['id'] != query['id'] or data['quality'] != '2160p' or not data.get('hlsAudio'):
        raise RuntimeError('Missing separate 2160p video rendition')
    primary, = data['ladder']
    playlists = {}
    for variant in [dict(primary, hlsMaster=data['hlsMaster']), *data.get('alternatives', [])]:
        codec = variant['codec'].split(',')[0]
        if not codec.startswith(('vp09', 'av01', 'avc1')):
            continue
        url, = [line for line in variant['hlsMaster'].splitlines() if line.startswith('https://')]
        route = f'/{secrets.token_urlsafe(18)}.m3u8'
        playlists[route] = (f"#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH={variant['bitrate']},"
                            f"RESOLUTION={variant['width']}x{variant['height']},FRAME-RATE={variant['fps']},"
                            f"CODECS=\"{codec}\"\n{url}\n").encode()
        variant.pop('hlsMaster')
    variants = [primary, *data.get('alternatives', [])]
    if len(variants) != len(playlists):
        raise RuntimeError('Unsupported video codec')
    print('Available 2160p profiles:', ', '.join(item['codec'].split(',')[0] for item in variants))

    class Playlist(BaseHTTPRequestHandler):
        def do_GET(self):
            master = playlists.get(self.path)
            if master is None:
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header('Content-Type', 'application/vnd.apple.mpegurl')
            self.send_header('Content-Length', str(len(master)))
            self.end_headers()
            self.wfile.write(master)

        def log_message(self, *args):
            pass

    with HTTPServer(('127.0.0.1', 0), Playlist) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            routes = [dict(uri=f'http://127.0.0.1:{server.server_port}{route}', rendition=variant)
                      for route, variant in zip(playlists, variants)]
            yield dict(uri=routes[0]['uri'], bitrate=data['bitrate'], ladder=[primary], alternatives=routes[1:])
        finally:
            server.shutdown()


def check(library, stream, youtube, adapter):
    released = threading.Event()
    timestamps = []
    output = 'D3D11' if adapter else 'RGBA'
    dimensions = tuple(stream.get('dimensions', [3840, 2160]))

    @native.CFUNCTYPE(native.c_bool, native.c_size_t, native.c_void_p,
                      native.c_uint, native.c_uint, native.c_uint)
    def present(token, pixels, stride, width, height):
        if not pixels or (width, height) != dimensions or (not adapter and stride < width * 4):
            return False
        timestamps.append(time.monotonic())
        return True

    @native.CFUNCTYPE(None, native.c_size_t)
    def release(token):
        released.set()

    library.comparison_open.argtypes = [native.c_char_p, native.c_uint64, native.c_int64,
                                        native.c_size_t, type(present), type(release)]
    library.comparison_open.restype = native.c_void_p
    library.comparison_status.argtypes = [native.c_void_p, native.c_void_p, native.c_size_t]
    library.comparison_status.restype = native.c_bool
    library.comparison_close.argtypes = [native.c_void_p]
    library.comparison_close.restype = None
    library.comparison_control.argtypes = [native.c_void_p, native.c_char_p]
    library.comparison_control.restype = native.c_bool
    request = dict(stream, mode='auto' if adapter else 'software', live=False,
                   control=dict(playing=True, volume=0, rate=1, revision=1))
    handle = library.comparison_open(json.dumps(request).encode(), 2 << 30, adapter, 0, present, release)
    if not handle:
        raise RuntimeError('Could not open 4K fixture')
    status = native.create_string_buffer(2048)
    deadline = time.monotonic() + (40 if youtube else 20)
    seek_started = None
    seek_samples = None
    try:
        while time.monotonic() < deadline:
            time.sleep(0.05)
            if not library.comparison_status(handle, status, len(status)):
                raise RuntimeError('Missing playback status')
            state = json.loads(status.value)
            samples = len(timestamps)
            if state['error']:
                raise RuntimeError(state['error'])
            if youtube and state['ready'] and state['playing']:
                if seek_started is None and state['position'] >= 4000 and samples >= 4:
                    if not 59.9 <= state['fps'] <= 60:
                        raise RuntimeError('Expected a 60 fps source')
                    gaps = [after - before for before, after in zip(timestamps, timestamps[1:samples])]
                    print(f"3840x2160 {state['decoder']} at {state['fps']:.2f} source fps, "
                          f"first sample {state['first_frame_ms']} ms, {samples} {output} callbacks, "
                          f"{state['dropped']} dropped by {state['position']} ms")
                    print(f"Sink only: {len(gaps) / sum(gaps):.1f} callbacks/s, "
                          f"max gap {max(gaps) * 1000:.1f} ms, "
                          f"buffer ahead {max(0, state['buffered'] - state['position'])} ms")
                    control = dict(request['control'], seek=60000, revision=2)
                    seek_started = time.monotonic()
                    if not library.comparison_control(handle, json.dumps(control).encode()):
                        raise RuntimeError('Seek rejected')
                    deadline = time.monotonic() + 30
                elif state['revision'] == 2 and state['position'] >= 59550:
                    if seek_samples is None:
                        seek_samples = samples
                    elif 61000 <= state['position'] < 65000 and samples >= seek_samples + 3:
                        delay = (timestamps[seek_samples] - seek_started) * 1000
                        print(f"Seek {state['seek_ms']} ms, first callback after ready by {delay:.0f} ms, "
                              f"advanced to {state['position']} ms with {samples - seek_samples} "
                              f"more {output} callbacks")
                        return
            if state['ended']:
                break
        if youtube or not (state['ended'] and state['position'] >= 1900 and samples >= 4
                and state['fps'] == 60 and state['revision'] == 1):
            raise RuntimeError(f'Incomplete 4K playback: {state}, callbacks={samples}')
        print(f"{dimensions[0]}x{dimensions[1]} {state['decoder']}: {samples} {output} callbacks, {state['position']} ms, "
              f"first sample {state['first_frame_ms']} ms")
    finally:
        library.comparison_close(handle)
        if not released.wait(5):
            raise RuntimeError('Session did not release its frame callback')


def main(path, stream, youtube, adapter):
    if os.name != 'nt':
        check(native.CDLL(str(path)), stream, youtube, adapter)
        return
    gst = path / 'gst'
    with tempfile.TemporaryDirectory() as cache, os.add_dll_directory(gst / 'bin'), os.add_dll_directory(path):
        os.environ['PATH'] = os.pathsep.join(map(str, [gst / 'bin', path,
            Path(os.environ['SystemRoot']) / 'System32', os.environ['SystemRoot']]))
        for name in ('GST_PLUGIN_PATH', 'GST_PLUGIN_PATH_1_0', 'GST_PLUGIN_SYSTEM_PATH'):
            os.environ.pop(name, None)
        os.environ.update(GST_PLUGIN_SYSTEM_PATH_1_0=str(gst / 'lib/gstreamer-1.0'),
                          GIO_EXTRA_MODULES=str(gst / 'lib/gio/modules'), GST_REGISTRY_FORK='no',
                          GST_REGISTRY=str(Path(cache) / 'registry.bin'))
        check(native.CDLL(str(gst / 'bin/watchto_comparison.dll')), stream, youtube, adapter)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('bundle', type=Path, help='Windows package folder or local test library')
    parser.add_argument('--youtube', action='store_true', help='Test LXb3EKWsInQ video-only and seek to 60s')
    parser.add_argument('--extractor', type=Path, help='Override the JVM extractor library folder')
    parser.add_argument('--http-hls', action='store_true', help='Test local HLS playlists and fragments with required request headers')
    parser.add_argument('--adapter-luid', type=lambda value: int(value, 0), default=0,
                        help='Windows: use D3D11 on the specified DXGI adapter instead of CPU RGBA')
    args = parser.parse_args()
    if args.adapter_luid and (os.name != 'nt' or not -(1 << 63) <= args.adapter_luid < (1 << 63)):
        parser.error('D3D11 requires Windows and a signed 64-bit adapter LUID')
    bundle = args.bundle.resolve(strict=True)
    with source(bundle, args.youtube, args.extractor, args.http_hls) as stream:
        main(bundle, stream, args.youtube, args.adapter_luid)
