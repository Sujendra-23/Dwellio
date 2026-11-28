import asyncio
import base64
import io
import json
from pathlib import Path
import sqlite3
import tempfile
import time
import unittest
from uuid import uuid4
from unittest.mock import patch
from fastapi.testclient import TestClient
from PIL import Image
import httpx
from server.main import Settings, create_app, TTL
from server.ai import Brief, normalized_photo, render_preview
from tool.run_app import mobile_config

CODE='private-service-code-with-more-than-32-characters'

class ApiTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.addCleanup(self.temp.cleanup)
        self.settings=Settings(directory=Path(self.temp.name),access_code=CODE,openai_key='provider')
        photo=io.BytesIO();Image.new('RGB',(32,24),'white').save(photo,'JPEG');self.photo=photo.getvalue()
        self.calls=0
        async def render(brief,photo,settings,client):self.calls+=1;return photo,{'uncertainties':['Illustration only']}
        self.renderer=render
        self.context=TestClient(create_app(self.settings,render));self.client=self.context.__enter__();self.addCleanup(self.context.__exit__,None,None,None)
        self.version=str(uuid4());self.private_name='Private room '+str(uuid4())
        self.brief={'projectId':str(uuid4()),'version':{'id':self.version,'spec':{'name':self.private_name,'type':'Living room','style':'Japandi','country':'IN','width':4500,'length':3600,'height':2700,'budget':50000},'items':[]}}
    @property
    def headers(self):return {'Authorization':'Bearer '+CODE}
    def submit(self,headers=None,photo=None):return self.client.post('/api/generate',headers=self.headers if headers is None else headers,data={'payload':json.dumps(self.brief),'idempotencyKey':self.version},files={'image':('room.jpg',self.photo if photo is None else photo,'image/jpeg')})
    def done(self):
        for _ in range(100):
            result=self.client.get('/api/generate/'+self.version,headers=self.headers)
            if result.json().get('status') in ('COMPLETED','FAILED'):return result.json()
            time.sleep(.005)
        self.fail('job did not finish')
    def test_auth_and_unconfigured_provider(self):
        self.assertEqual(self.submit(headers={}).status_code,401)
        self.assertEqual(self.submit(headers={'Authorization':'Bearer wrong'}).status_code,401)
        with tempfile.TemporaryDirectory() as directory:
            with TestClient(create_app(Settings(directory=Path(directory),access_code=CODE,openai_key=''))) as c:
                self.assertFalse(c.get('/health').json()['aiConfigured'])
                result=c.post('/api/generate',headers=self.headers,data={'payload':json.dumps(self.brief),'idempotencyKey':self.version},files={'image':('room.jpg',self.photo,'image/jpeg')})
                self.assertEqual(result.status_code,503)
    def test_duplicate_submission_cannot_start_another_paid_call(self):
        self.assertEqual(self.submit().status_code,202);self.assertEqual(self.submit().status_code,202)
        self.assertEqual(self.done()['status'],'COMPLETED');self.assertEqual(self.calls,1)
        self.brief['version']['spec']['budget']=123
        self.assertEqual(self.submit().status_code,409)
    def test_invalid_images_and_geometry_rejected(self):
        self.assertEqual(self.submit(photo=b'not a photo').status_code,422)
        self.brief['version']['spec']['width']=-1;self.assertEqual(self.submit().status_code,422)
    def test_output_access_requires_code_and_is_not_cacheable(self):
        self.submit();self.done();path='/api/generate/'+self.version+'/image'
        self.assertEqual(self.client.get(path).status_code,401)
        r=self.client.get(path,headers=self.headers);self.assertEqual(r.status_code,200)
        self.assertEqual(r.headers['cache-control'],'no-store');self.assertTrue(r.content.startswith(b'\xff\xd8'))
    def test_private_project_photo_and_brief_are_not_written_to_service_database(self):
        self.submit();self.done()
        files=list(Path(self.temp.name).iterdir());self.assertEqual([p.suffix for p in files],['.sqlite'])
        database=files[0].read_bytes();self.assertNotIn(self.private_name.encode(),database);self.assertNotIn(self.photo,database)
        db=sqlite3.connect(files[0]);columns=[r[1] for r in db.execute('pragma table_info(jobs)')];db.close()
        self.assertEqual(columns,['id','owner','digest','status','created','error'])
    def test_expired_result_is_removed(self):
        self.submit();self.done()
        processor=self.client.app.state.processor;processor.jobs[self.version]['created']=time.time()-TTL-1
        result=self.client.get('/api/generate/'+self.version,headers=self.headers).json()
        self.assertEqual(result['status'],'FAILED');self.assertNotIn(self.version,processor.jobs)
    def test_restart_does_not_repeat_a_provider_request(self):
        self.submit();self.done()
        with TestClient(create_app(self.settings,self.renderer)) as restarted:
            result=restarted.get('/api/generate/'+self.version,headers=self.headers).json()
            self.assertEqual(result['status'],'FAILED')
            r=restarted.post('/api/generate',headers=self.headers,data={'payload':json.dumps(self.brief),'idempotencyKey':self.version},files={'image':('room.jpg',self.photo,'image/jpeg')})
            self.assertEqual(r.json()['status'],'FAILED')
        self.assertEqual(self.calls,1)
    def test_no_project_sync_or_account_endpoints_exist(self):
        self.assertEqual(self.client.get('/health').json()['projectStorage'],'device_only')
        self.assertEqual(self.client.get('/api/projects').status_code,404)
        self.assertEqual(self.client.delete('/api/account',headers=self.headers).status_code,404)
    def test_scanned_outline_is_bounded_and_private_fields_are_dropped(self):
        self.brief['version']['spec']['outline']=[{'x':0,'z':0,'address':'private'},{'x':1000,'z':0},{'x':1000,'z':1000}]
        self.brief['version']['spec']['scanEstimated']=True
        safe=Brief.model_validate(self.brief).model_dump(mode='json')
        self.assertTrue(safe['version']['spec']['scanEstimated'])
        self.assertNotIn('address',safe['version']['spec']['outline'][0])
        self.brief['version']['spec']['outline'][0]['x']=-1
        with self.assertRaises(ValueError): Brief.model_validate(self.brief)

    def test_daily_limit_is_enforced(self):
        with tempfile.TemporaryDirectory() as directory:
            with TestClient(create_app(Settings(directory=Path(directory),access_code=CODE,openai_key='provider',daily_limit=1),self.renderer)) as c:
                body={'payload':json.dumps(self.brief),'idempotencyKey':self.version};files={'image':('room.jpg',self.photo,'image/jpeg')}
                self.assertEqual(c.post('/api/generate',headers=self.headers,data=body,files=files).status_code,202)
                new=str(uuid4());self.brief['version']['id']=new
                self.assertEqual(c.post('/api/generate',headers=self.headers,data={'payload':json.dumps(self.brief),'idempotencyKey':new},files=files).status_code,429)
    def test_only_public_service_url_enters_mobile_configuration(self):
        result=mobile_config({'OPENAI_API_KEY':'provider','SUPABASE_SERVICE_ROLE_KEY':'old','DWELLIO_SERVICE_TOKEN':CODE,'DWELLIO_API_URL':'http://localhost:8877'},android_emulator=True)
        self.assertEqual(result,{'DWELLIO_API_URL':'http://10.0.2.2:8877'})
        with self.assertRaises(ValueError):mobile_config({'DWELLIO_API_URL':'http://example.test'},release=True)

class ProviderTests(unittest.IsolatedAsyncioTestCase):
    async def test_provider_contract_and_result_validation_without_network(self):
        brief=Brief.model_validate({'projectId':str(uuid4()),'version':{'id':str(uuid4()),'spec':{'name':'Room','type':'Bedroom','style':'Modern','country':'US','width':4000,'length':3500,'height':2600,'budget':1000},'items':[]}})
        picture=io.BytesIO();Image.new('RGB',(16,16)).save(picture,'PNG');photo=picture.getvalue();calls=[]
        def handler(request):
            calls.append(request)
            self.assertEqual(request.url.host,'api.openai.com')
            if request.url.path=='/v1/responses':
                self.assertFalse(json.loads(request.content)['store'])
                observations={key:[] for key in ('architecture','existingFurniture','lighting','obstacles','uncertainties')}
                return httpx.Response(200,json={'status':'completed','output':[{'type':'message','content':[{'type':'output_text','text':json.dumps(observations)}]}]})
            self.assertEqual(request.url.path,'/v1/images/edits');self.assertIn(b'name="image"',request.content)
            return httpx.Response(200,json={'data':[{'b64_json':base64.b64encode(photo).decode()}]})
        async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
            output,observations=await render_preview(brief,normalized_photo(photo),Settings(access_code=CODE,openai_key='provider'),client)
        self.assertTrue(output.startswith(b'\xff\xd8'));self.assertEqual(len(calls),2)

if __name__=='__main__':unittest.main()
