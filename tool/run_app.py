"""Allowlist public mobile config. Never pass the workspace .env to Flutter."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile
from urllib.parse import urlparse
from dotenv import dotenv_values

ROOT = Path(__file__).resolve().parents[1]
PUBLIC_KEYS = ('DWELLIO_API_URL',)


def mobile_config(env, android_emulator=False, release=False):
    config = {k: env[k] for k in PUBLIC_KEYS if env.get(k) and not env[k].startswith('YOUR_')}
    api = config.get('DWELLIO_API_URL', '')
    if android_emulator and urlparse(api).hostname in ('localhost', '127.0.0.1'):
        config['DWELLIO_API_URL'] = api.replace(urlparse(api).hostname, '10.0.2.2', 1)
    if release and any(urlparse(config.get(k, '')).scheme != 'https' for k in ('DWELLIO_API_URL',) if config.get(k)):
        raise ValueError('Configured release services must use HTTPS. Use a debug build for localhost testing.')
    return config


def main():
    parser = argparse.ArgumentParser(description='Run Dwellio using public .env configuration only.')
    parser.add_argument('-d', '--device', required=True)
    parser.add_argument('--release', action='store_true')
    args, extra = parser.parse_known_args()
    env = dict(dotenv_values(ROOT / '.env'))
    config = mobile_config(env, android_emulator=args.device.startswith('emulator-'), release=args.release)
    # The file contains public values only; still restrict its permissions.
    fd, path = tempfile.mkstemp(prefix='dwellio-public-', suffix='.json')
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, 'w') as file:
            json.dump(config, file)
        command = [str(ROOT / 'tool/flutter_native'), 'run', '-d', args.device,
                   '--dart-define-from-file=' + path]
        if args.release:
            command.append('--release')
        raise SystemExit(subprocess.call(command + extra, cwd=ROOT))
    finally:
        Path(path).unlink(missing_ok=True)


if __name__ == '__main__':
    try:
        main()
    except ValueError as error:
        raise SystemExit(str(error)) from None
