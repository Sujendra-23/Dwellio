#!/usr/bin/env python3
"""Explicit cloud smoke check: creates and removes two temporary Auth users.

Run from this repository with `python3 supabase/tests/verify-hosted.py --run`.
Uses the signed-in Supabase CLI. Admin credentials and passwords stay in memory.
Admin-created, confirmed example.invalid identities do not send email. Never
invites users, changes email settings, or deletes accounts it did not create.
"""
import argparse
import importlib.machinery
import importlib.util
import json
from pathlib import Path
import secrets
import subprocess
import urllib.error
import urllib.parse
import urllib.request
import uuid


ROOT = Path(__file__).resolve().parents[2]


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--run', action='store_true', required=True)
    parser.parse_args()
    loader = importlib.machinery.SourceFileLoader('dwellio_native', str(ROOT/'tool/native'))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    native = importlib.util.module_from_spec(spec)
    loader.exec_module(native)
    config = native.public_account_config()
    if not all(config.values()):
        raise RuntimeError('Public project configuration is incomplete.')
    origin, public_key = config['url'], config['publishableKey']
    ref = urllib.parse.urlparse(origin).hostname.split('.')[0]

    def cli(*args):
        result = subprocess.run(['npx', '--yes', 'supabase', *args, '--output', 'json'],
                                cwd=ROOT, capture_output=True, text=True, timeout=45)
        if result.returncode:
            raise RuntimeError('Supabase CLI authorization failed; credentials were not logged.')
        return json.loads(result.stdout)

    projects = cli('projects', 'list')
    if not any(p.get('id') == ref or p.get('ref') == ref for p in projects):
        raise RuntimeError('Configured project is not accessible to the signed-in account.')
    keys = cli('projects', 'api-keys', '--remote='+ref, '--reveal')
    admin_key = next((k['api_key'] for k in keys if k.get('name') == 'service_role'), None)
    if not admin_key or not admin_key.startswith('eyJ'):
        raise RuntimeError('A server-side legacy admin key is unavailable; no users were created.')

    opener = urllib.request.build_opener(NoRedirect())

    def request(path, method='GET', body=None, token=None, admin=False, prefer=None):
        headers = {'apikey': admin_key if admin else public_key, 'Accept': 'application/json'}
        if admin or token:
            headers['Authorization'] = 'Bearer '+(admin_key if admin else token)
        if body is not None:
            headers['Content-Type'] = 'application/json'
        if prefer:
            headers['Prefer'] = prefer
        req = urllib.request.Request(origin+path, method=method, headers=headers,
                                     data=json.dumps(body).encode() if body is not None else None)
        try:
            with opener.open(req, timeout=25) as res:
                status, data = res.status, res.read(262144)
        except urllib.error.HTTPError as error:
            status, data = error.code, error.read(262144)
        try:
            value = json.loads(data) if data else None
        except ValueError:
            value = None
        return status, value

    checks, created = [], []
    cleanup_ok = True
    failure = None

    def check(name, condition):
        checks.append({'check': name, 'passed': bool(condition)})
        print(('PASS ' if condition else 'FAIL ')+name, flush=True)
        if not condition:
            raise RuntimeError(name)

    def profile(user_id, country='US', postal='90210'):
        return {'id': user_id, 'display_name': 'Setup verification', 'country': country,
                'address_line1': '12 Example Street', 'address_line2': '',
                'city': 'Los Angeles', 'region': 'CA', 'postal_code': postal}

    try:
        status, _ = request('/rest/v1/delivery_profiles?select=id&limit=0')
        check('anonymous profile access denied', status in (401, 403))
        status, _ = request('/functions/v1/delete-account', 'POST', {})
        check('account deletion requires a user token', status == 401)
        sessions = []
        for _ in range(2):
            email = 'dwellio-setup-'+uuid.uuid4().hex+'@example.invalid'
            password = secrets.token_urlsafe(30)
            status, user = request('/auth/v1/admin/users', 'POST',
                                   {'email': email, 'password': password, 'email_confirm': True,
                                    'user_metadata': {'display_name': 'Setup verification'}}, admin=True)
            if status not in (200, 201) or not isinstance(user, dict) or user.get('email') != email:
                raise RuntimeError('Temporary account creation failed (HTTP '+str(status)+').')
            user_id = str(uuid.UUID(user['id']))
            created.append(user_id)
            status, session = request('/auth/v1/token?grant_type=password', 'POST',
                                      {'email': email, 'password': password})
            check('temporary account '+str(len(created))+' can log in',
                  status == 200 and session.get('user', {}).get('id') == user_id)
            sessions.append({'id': user_id, 'password': password, **session})

        a, b = sessions
        row_a = '/rest/v1/delivery_profiles?id=eq.'+a['id']+'&select=id,country,postal_code'
        row_b = '/rest/v1/delivery_profiles?id=eq.'+b['id']+'&select=id'
        for index, s in enumerate(sessions, 1):
            status, rows = request('/rest/v1/delivery_profiles?on_conflict=id', 'POST',
                                   profile(s['id']), s['access_token'],
                                   prefer='resolution=merge-duplicates,return=representation')
            check('account '+str(index)+' saves its own address',
                  status in (200, 201) and len(rows) == 1 and rows[0]['id'] == s['id'])
        status, rows = request(row_a, token=a['access_token'])
        check('saved address can be read back',
              status == 200 and rows == [{'id': a['id'], 'country': 'US', 'postal_code': '90210'}])
        status, rows = request(row_a, token=b['access_token'])
        check('another account cannot read the address', status == 200 and rows == [])
        status, rows = request(row_b, token=a['access_token'])
        check('address isolation works in both directions', status == 200 and rows == [])
        status, rows = request(row_a, 'PATCH', {'city': 'Unauthorized'}, b['access_token'],
                               prefer='return=representation')
        check('another account cannot edit the address', status == 200 and rows == [])
        status, rows = request(row_a, 'DELETE', token=b['access_token'], prefer='return=representation')
        check('another account cannot delete the address', status == 200 and rows == [])
        status, _ = request('/rest/v1/delivery_profiles?on_conflict=id', 'POST', profile(a['id']),
                            b['access_token'], prefer='resolution=merge-duplicates,return=representation')
        check('another account cannot upsert the address', status == 403)
        status, refreshed = request('/auth/v1/token?grant_type=refresh_token', 'POST',
                                     {'refresh_token': a['refresh_token']})
        check('session refresh works', status == 200 and refreshed.get('user', {}).get('id') == a['id'])
        a['access_token'] = refreshed['access_token']
        status, _ = request('/functions/v1/delete-account', 'POST',
                            {'password': 'deliberately-wrong-password'}, a['access_token'])
        check('account deletion rejects an incorrect password', status == 401)
        status, result = request('/functions/v1/delete-account', 'POST',
                                 {'password': a['password'], 'user_id': b['id']}, a['access_token'])
        check('deletion removes only the authenticated account', status == 200 and result == {'deleted': True})
        status, _ = request('/auth/v1/admin/users/'+a['id'], admin=True)
        check('deleted account no longer exists', status == 404)
        status, rows = request(row_a, admin=True)
        check('deleted account address was removed', status == 200 and rows == [])
        status, user = request('/auth/v1/admin/users/'+b['id'], admin=True)
        check('user-supplied deletion target was ignored', status == 200 and user.get('id') == b['id'])
        status, _ = request('/rest/v1/delivery_profiles', 'POST', profile(a['id']), a['access_token'])
        check('old access token cannot recreate a deleted profile', status in (401, 403, 409))
        status, _ = request('/auth/v1/logout?scope=local', 'POST', token=b['access_token'])
        check('logout succeeds', status in (200, 204))
    except Exception as error:
        # Only static check names or exception types are reported; never server bodies.
        failure = str(error) if isinstance(error, RuntimeError) else type(error).__name__
    finally:
        for user_id in created:
            try:
                status, _ = request('/auth/v1/admin/users/'+user_id, 'DELETE', admin=True)
                if status not in (200, 204, 404):
                    cleanup_ok = False
                status, _ = request('/auth/v1/admin/users/'+user_id, admin=True)
                if status != 404:
                    cleanup_ok = False
                status, rows = request('/rest/v1/delivery_profiles?id=eq.'+user_id+'&select=id', admin=True)
                if status != 200 or rows != []:
                    cleanup_ok = False
            except Exception:
                cleanup_ok = False
        report = {'checks': checks, 'passed': failure is None and cleanup_ok,
                  'failure': failure, 'temporaryAccountsCreated': len(created),
                  'temporaryAccountsAndProfilesRemoved': cleanup_ok,
                  'emailsSent': False, 'emailDeliveryTested': False}
        out = ROOT/'output/verification/native/accounts/reports/supabase-hosted-tests.json'
        out.write_text(json.dumps(report, indent=2)+'\n')
        print('Temporary-account cleanup: '+('passed' if cleanup_ok else 'FAILED'), flush=True)
        if failure:
            print('Cloud check stopped: '+failure, flush=True)
        if failure or not cleanup_ok:
            raise SystemExit(1)


if __name__ == '__main__':
    main()
