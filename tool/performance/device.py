import argparse
import contextlib
import json
import os
from pathlib import Path
import re
import select
import subprocess
import time


PACKAGE = 'app.watchto.watchto.benchmark'
APP_DIR = f'/data/user/0/{PACKAGE}'
CACHE = f'{APP_DIR}/code_cache'
COMPONENT = f'{PACKAGE}/app.watchto.watchto.MainActivity'
UNLOCKED = ('dumpsys power | grep -q "mWakefulness=Awake" && '
            'dumpsys window policy | grep -q "^[[:space:]]*showing=false$"')


def root(script, data=None, timeout=20):
    return subprocess.run(['su', '-c', script], input=data, capture_output=True,
                          check=True, timeout=timeout).stdout.decode().strip()


def upload(cache, name, data):
    root(f'cd {cache} && cat > {name}.tmp && chown $(stat -c %u:%g .) {name}.tmp '
         f'&& chmod 600 {name}.tmp && restorecon {name}.tmp && mv {name}.tmp {name}', data)


def status():
    text = root('dumpsys battery; dumpsys thermalservice | grep "Thermal Status"; '
                'echo saver: $(settings get global low_power)')
    return {name: int(value) for name, value in re.findall(
        r'^\s*(level|temperature|Thermal Status|saver|status): (\d+)', text, re.M)}


def send(pid, command):
    script = (f'test "$(pidof -s {PACKAGE})" = {pid} && '
              f'{UNLOCKED} && '
              f'dumpsys window | grep -F mCurrentFocus | grep -Fq "{PACKAGE}/" && '
              f'input {command}')
    root(script, timeout=4)


@contextlib.contextmanager
def monitor(command, output):
    script = f'({command}) & worker=$!; read stop; kill "$worker" 2>/dev/null; wait "$worker"'
    with subprocess.Popen(['su', '-c', script], stdin=subprocess.PIPE, stdout=output,
                          bufsize=0) as process:
        try:
            yield process.stdout
        finally:
            process.stdin.close()
            try:
                process.wait(timeout=3)
            except subprocess.TimeoutExpired:
                process.kill()


def messages(stream, timeout, start):
    deadline = time.monotonic() + timeout
    pending = b''
    while time.monotonic() < deadline:
        if not select.select([stream], [], [], max(0, deadline - time.monotonic()))[0]:
            break
        chunk = os.read(stream.fileno(), 4096)
        if not chunk:
            raise RuntimeError('Benchmark log stream closed')
        *lines, pending = (pending + chunk).split(b'\n')
        for line in lines:
            match = re.search(r'^\s*(\d+\.\d+) .*?WT_(TAP \d+ \d+|BACK|DONE \d+|READY.*|FAILED)$',
                              line.decode(errors='replace').rstrip())
            if match and float(match[1]) >= start:
                yield match[2]
    raise TimeoutError('Benchmark timed out')


def drive(pid, timeout, start, external, trace=None):
    command = (f'exec logcat -T {start:.6f} --pid={pid} -v epoch,usec '
               '-e "WT_(TAP|BACK|DONE|READY|FAILED)" -s flutter:I')
    with monitor(command, subprocess.PIPE) as stream:
        for message in messages(stream, timeout, start):
            if trace is not None:
                print(f'{time.monotonic():.6f} received {message}', file=trace)
            if message.startswith('DONE'):
                return
            if message == 'FAILED':
                raise RuntimeError(f'Benchmark startup or result write failed; inspect logcat for PID {pid}')
            if message.startswith('READY'):
                directory = message.removeprefix('READY ')
                if directory not in (CACHE, f'{APP_DIR}/cache'):
                    raise RuntimeError('Unexpected benchmark temporary directory')
                return directory
            if not external:
                raise RuntimeError('Unexpected physical input request')
            send(pid, 'keyevent BACK' if message == 'BACK' else message.lower())
            if trace is not None:
                print(f'{time.monotonic():.6f} sent', file=trace)


@contextlib.contextmanager
def samples(pid, output):
    command = f'''while [ -r /proc/{pid}/stat ]; do
        read uptime rest < /proc/uptime
        read gpu < /sys/class/devfreq/13000000.mali/cur_freq || gpu=NA
        read temp < /sys/class/power_supply/battery/temp || temp=NA
        awk -v prefix="$uptime $gpu $temp" '{{print prefix, $14+$15, $24}}' /proc/{pid}/stat
        sleep 1
    done'''
    with output.open('xb') as stream, monitor(command, stream):
        yield

@contextlib.contextmanager
def memory_samples(pid, output):
    command = f'''while [ "$(pidof -s {PACKAGE})" = {pid} ]; do
        dumpsys meminfo {pid}
        sleep 1.1
    done'''
    with output.open('xb') as stream, monitor(command, stream):
        yield


def run(args):
    path = root(f'pm path {PACKAGE}').removeprefix('package:')
    if not path.startswith('/data/app/'):
        raise RuntimeError('Benchmark APK is not installed')
    digest = root(f'sha256sum "{path}"').split()[0]
    before = status()
    if before['level'] < 20 or before['temperature'] >= 430 or before['Thermal Status'] > 0 or before['saver']:
        raise RuntimeError(f'Unsafe or throttled baseline: {before}')
    if root(f'{UNLOCKED} && echo unlocked || echo locked') != 'unlocked':
        raise RuntimeError('Unlock the phone before starting. No benchmark input sent.')
    options = dict(theme=args.theme, tier=args.tier, media=args.media, repeats=args.repeats,
                   scenarios=args.scenarios.split(','), external=not args.synthetic)
    args.out.mkdir(parents=True, exist_ok=False)
    cache = CACHE if root(f'test -d {CACHE} && echo yes || echo no') == 'yes' else f'{APP_DIR}/cache'
    for attempt in range(2):
        requested = capture(args, options, cache, before, digest)
        if requested is None:
            return
        if requested == cache or attempt:
            raise RuntimeError(f'Benchmark did not receive request in {cache}')
        cache = requested

def capture(args, options, cache, before, digest):
    root(f'am force-stop {PACKAGE}; test -d {cache}')
    if args.media != 'none':
        upload(cache, 'fixture.mp4', args.fixture.read_bytes())
    root(f'rm -f {cache}/result.json')
    upload(cache, 'request.json', json.dumps(options).encode())
    try:
        start = time.time()
        launch = root(f'{UNLOCKED} && am start -W -n {COMPONENT}')
        pid = int(root(f'pidof -s {PACKAGE}'))
        print(f'pid={pid} {before} {options}', flush=True)
        resources = args.out / 'resources.txt'
        memory = args.out / 'memory.txt'
        sampler = memory_samples(pid, memory) if args.memory else contextlib.nullcontext()
        with samples(pid, resources), sampler, (args.out / 'input.txt').open('a') as trace:
            print(f'pid={pid} directory={cache}', file=trace)
            requested = drive(pid, args.timeout, start, options['external'], trace)
        if requested is not None:
            resources.rename(args.out / f'{Path(cache).name}-ready.txt')
            if args.memory:
                memory.rename(args.out / f'{Path(cache).name}-ready-memory.txt')
            return requested
        raw = root(f'cat {cache}/result.json')
        (args.out / 'raw.json').write_text(raw)
        result = json.loads(raw)
        if result['options'] != options:
            raise RuntimeError('Stale result')
        metadata = dict(before=before, after=status(), launch=launch, apkSha256=digest, pageSize=os.sysconf('SC_PAGE_SIZE'),
                        ticks=os.sysconf('SC_CLK_TCK'), pid=pid)
        (args.out / 'device.json').write_text(json.dumps(metadata, indent=2))
        print(result['revision'], len(result['actions']), 'actions', len(result['frames']), 'frames',
              result['missing'], 'missing', metadata['after'])
        if result.get('unmatchedActionFrames'):
            print('Unmatched [action, frame] pairs:', result['unmatchedActionFrames'])
        if result['errors']:
            raise RuntimeError(result['errors'])
    finally:
        root(f'am force-stop {PACKAGE}; rm -f {cache}/request.json')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('out', type=Path)
    parser.add_argument('--theme', choices=['nightscape', 'prismGlass', 'soulNight', 'classic'], default='nightscape')
    parser.add_argument('--tier', choices=['auto', 'balanced', 'ultra', 'rich', 'performance', 'reduced'], default='auto')
    parser.add_argument('--media', choices=['playing', 'paused', 'none'], default='none')
    parser.add_argument('--fixture', type=Path, default=Path('fixture.mp4'))
    parser.add_argument('--scenarios', default='keyboard,player,room')
    parser.add_argument('--repeats', type=int, choices=range(1, 101), default=1)
    parser.add_argument('--synthetic', action='store_true')
    parser.add_argument('--memory', action='store_true', help='Collect meminfo; diagnostic only, not a timing gate')
    parser.add_argument('--timeout', type=int, default=900)
    run(parser.parse_args())
