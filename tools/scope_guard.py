import argparse
import difflib
import fnmatch
import json
import re
import subprocess
import sys
from pathlib import Path


def git(*arguments):
    return subprocess.check_output(['git', *arguments])


def mask_regions(content, regions):
    text = content.decode('utf-8')
    for begin, end in regions:
        if text.count(begin) != 1 or text.count(end) != 1:
            raise ValueError('Missing or ambiguous approved region')
        start = text.index(begin)
        stop = text.index(end, start)
        text = text[:start] + begin + '\n<approved-region>\n' + text[stop:]
    return text


def validate(filename, before, after, policy, phase, platform='android'):
    permissions = policy['design'] + (policy['voice'] if phase in ('voice', 'all') else [])
    permissions += policy['reactions'] if phase in ('reactions', 'all') else []
    if not any(fnmatch.fnmatchcase(filename, pattern) for pattern in permissions):
        return 'File is outside the approved scope'
    if filename in ['lib/widgets/chat_panel.dart', 'lib/soul_night/cinema.dart',
                    'lib/soul_night/chat_atmosphere.dart']:
        added = '\n'.join(line[1:] for line in difflib.unified_diff(
            before.decode().splitlines(), after.decode().splitlines())
            if line.startswith('+') and not line.startswith('+++'))
        if re.search(r'\.(togglePlayback|seekTo|changeVideo|setQuality|setPlaybackRate|reportPlayback|commandPlayback|reportPosition|reportBuffer|resolve)\s*\(|\.(playing|positionMs|positionSec|rate|quality)\s*=(?!=)|media_kit|media3_surface|stream_resolver', added):
            return 'Presentation changes cannot control or replace playback'
    regions = policy.get('regions', {}).get(filename)
    regions = policy.get('platform_regions', {}).get(platform, {}).get(filename, regions)
    if regions is not None:
        active = list(regions.get('design', []))
        if phase in ('reactions', 'all'):
            active += regions.get('reactions', [])
        if phase in ('voice', 'all'):
            active += regions.get('voice', [])
        try:
            if mask_regions(before, active) != mask_regions(after, active):
                return 'A protected declaration changed'
        except (UnicodeDecodeError, ValueError) as error:
            return str(error)
    return None


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--platform', choices=['android', 'windows'], required=True)
    parser.add_argument('--phase', choices=['design', 'voice', 'reactions', 'all'], default='design')
    parser.add_argument('--policy-ref')
    arguments = parser.parse_args()
    policy_path = 'tools/scope_policy.json'
    policy = json.loads(git('show', f'{arguments.policy_ref}:{policy_path}') if arguments.policy_ref else Path(policy_path).read_bytes())
    baseline = policy['baselines'][arguments.platform]
    subprocess.run(['git', 'merge-base', '--is-ancestor', baseline, 'HEAD'], check=True)
    changed = set(git('diff', '--name-only', '-z', baseline).decode().split('\0'))
    changed.update(git('ls-files', '--others', '--exclude-standard', '-z').decode().split('\0'))
    failed = []
    for filename in sorted(changed - {''}):
        original = subprocess.run(['git', 'show', f'{baseline}:{filename}'], capture_output=True)
        current = Path(filename)
        if current.is_symlink():
            failed.append((filename, 'Symlinks are not allowed'))
            continue
        error = validate(filename, original.stdout, current.read_bytes() if current.is_file() else b'', policy, arguments.phase, arguments.platform)
        if error:
            failed.append((filename, error))
    for filename, error in failed:
        print(f'BLOCKED: {filename}: {error}', file=sys.stderr)
    if failed:
        return 1
    print(f'Scope verified: {arguments.platform}, {arguments.phase}, baseline {baseline[:7]}, {len(changed - {""})} files')
    return 0


if __name__ == '__main__':
    sys.exit(main())
