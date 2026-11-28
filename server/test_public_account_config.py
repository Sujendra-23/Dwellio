import base64
import json
import os
from pathlib import Path
import runpy
import tempfile
import unittest
from unittest.mock import patch

class PublicAccountConfigTests(unittest.TestCase):
    def config(self,content):
        scope=runpy.run_path(str(Path(__file__).resolve().parents[1]/'tool/native'),run_name='native_config_test')
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder);(root/'.env').write_text(content);fn=scope['public_account_config'];fn.__globals__['ROOT']=root
            with patch.dict(os.environ,{},clear=True):return fn()
    def test_only_public_allowlist_is_returned(self):
        value=self.config('SUPABASE_URL=https://example.supabase.co\nSUPABASE_PUBLISHABLE_KEY=sb_publishable_public\nOPENAI_API_KEY=private-provider-key\nSUPABASE_SERVICE_ROLE_KEY=private-admin-key\n')
        self.assertEqual(value,{'url':'https://example.supabase.co','publishableKey':'sb_publishable_public'})
        self.assertNotIn('private',json.dumps(value))
    def test_secret_key_and_embedded_url_credentials_are_rejected(self):
        for content in ['SUPABASE_URL=https://example.supabase.co\nSUPABASE_PUBLISHABLE_KEY=sb_secret_private','SUPABASE_URL=https://user:password@example.supabase.co\nSUPABASE_PUBLISHABLE_KEY=sb_publishable_public']:
            with self.assertRaises(SystemExit):self.config(content)
    def test_legacy_anon_allowed_but_service_role_forbidden(self):
        def key(role):return 'header.'+base64.urlsafe_b64encode(json.dumps({'role':role}).encode()).decode().rstrip('=')+'.signature'
        self.assertEqual(self.config('SUPABASE_URL=https://example.supabase.co\nSUPABASE_ANON_KEY='+key('anon'))['publishableKey'],key('anon'))
        with self.assertRaises(SystemExit):self.config('SUPABASE_URL=https://example.supabase.co\nSUPABASE_ANON_KEY='+key('service_role'))
    def test_incomplete_account_config_is_explicitly_disabled(self):self.assertEqual(self.config('SUPABASE_URL=https://example.supabase.co'),{'url':'','publishableKey':''})
if __name__=='__main__':unittest.main()
