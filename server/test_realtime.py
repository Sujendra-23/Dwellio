import asyncio
import base64
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from uuid import uuid4
from fastapi.testclient import TestClient
from starlette.websockets import WebSocketDisconnect
from server.main import Settings, create_app
from server.realtime import Start, session_config, validate_proposal

CODE='voice-private-access-code-32-characters'
class FakeProvider:
    def __init__(self):self.queue=asyncio.Queue();self.sent=[];self.closed=False;self.start=None;self.called=False;self.fail_response=False
    async def send(self,raw):
        e=json.loads(raw);self.sent.append(e)
        if e['type']=='session.update':
            self.start=e['session'];await self.queue.put(json.dumps({'type':'session.updated'}))
        elif e['type']=='input_audio_buffer.append':
            await self.queue.put(json.dumps({'type':'input_audio_buffer.speech_started'}))
            await self.queue.put(json.dumps({'type':'conversation.item.input_audio_transcription.completed','item_id':'user_audio','transcript':'నా గది బడ్జెట్ మార్చండి'}))
        elif e['type']=='response.create':
            await self.queue.put(json.dumps({'type':'response.created'}))
            if self.fail_response:
                await self.queue.put(json.dumps({'type':'response.done','response':{'status':'failed'}}));return
            if not self.called:
                self.called=True;room=json.loads(self.start['instructions'].split('Current room JSON:\n')[1]);args={'baseVersionId':room['id'],'action':'set_budget','budget':25000}
                await self.queue.put(json.dumps({'type':'response.function_call_arguments.done','name':'propose_room_change','call_id':'call_review','arguments':json.dumps(args)}))
            else:
                await self.queue.put(json.dumps({'type':'response.output_audio.delta','item_id':'reply','delta':base64.b64encode(b'\0\0'*480).decode()}))
                await self.queue.put(json.dumps({'type':'response.output_audio_transcript.delta','item_id':'reply','delta':'దయచేసి మార్పును సమీక్షించండి'}))
                await self.queue.put(json.dumps({'type':'response.output_audio_transcript.done','item_id':'reply','transcript':'దయచేసి మార్పును సమీక్షించండి'}))
            await self.queue.put(json.dumps({'type':'response.done'}))
    def __aiter__(self):return self
    async def __anext__(self):return await self.queue.get()
    async def close(self):self.closed=True

class RealtimeTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.addCleanup(self.temp.cleanup);self.providers=[];self.headers=[]
        self.settings=Settings(directory=Path(self.temp.name),access_code=CODE,openai_key='server-provider-key')
        async def connector(url,**kwargs):
            self.headers.append(kwargs['additional_headers']);provider=FakeProvider();self.providers.append(provider);return provider
        self.client_context=TestClient(create_app(self.settings,realtime_connector=connector));self.client=self.client_context.__enter__();self.addCleanup(self.client_context.__exit__,None,None,None)
        self.version={'id':str(uuid4()),'spec':{'name':'Private voice room','type':'Living room','style':'Japandi','country':'IN','width':4500,'length':3600,'height':2700,'budget':50000,'photo':'private-photo.jpg'},'items':[]}
    def start(self,ws,**values):ws.send_json({'type':'dwellio.start','version':self.version,'language':'te',**values});return ws.receive_json()
    def socket(self):return self.client.websocket_connect('/api/realtime',headers={'Authorization':'Bearer '+CODE})
    def test_auth_never_opens_provider(self):
        with self.assertRaises(WebSocketDisconnect):
            with self.client.websocket_connect('/api/realtime'):pass
        self.assertEqual(self.providers,[])
    def test_language_configuration_and_private_key_boundary(self):
        with self.socket() as ws:
            ready=self.start(ws);self.assertEqual(ready['type'],'dwellio.ready');self.assertNotIn('server-provider-key',json.dumps(ready))
            config=self.providers[0].start;self.assertEqual(config['audio']['input']['format'],{'type':'audio/pcm','rate':24000});self.assertEqual(config['audio']['input']['transcription']['language'],'te');self.assertEqual(config['output_modalities'],['audio']);self.assertEqual(config['max_output_tokens'],900);self.assertNotIn('private-photo.jpg',config['instructions']);ws.send_json({'type':'dwellio.stop'})
        self.assertEqual(self.headers[0]['Authorization'],'Bearer server-provider-key')
        self.assertTrue(self.providers[0].closed)
    def test_text_voice_tools_and_unicode_transcript(self):
        with self.socket() as ws:
            self.start(ws);ws.send_json({'type':'dwellio.audio','audio':base64.b64encode(b'\0\0'*960).decode()})
            seen=[]
            while not any(e['type']=='dwellio.user_transcript' for e in seen):seen.append(ws.receive_json())
            self.assertEqual(seen[-1]['text'],'నా గది బడ్జెట్ మార్చండి')
            ws.send_json({'type':'dwellio.text','text':'Set budget to 25000'});events=[]
            while not any(e['type']=='dwellio.assistant_done' for e in events):events.append(ws.receive_json())
            proposal=next(e['proposal'] for e in events if e['type']=='dwellio.proposal');self.assertEqual(proposal['action'],'set_budget');self.assertEqual(proposal['baseVersionId'],self.version['id']);self.assertEqual(self.version['spec']['budget'],50000)
            output=next(e for e in self.providers[0].sent if e['type']=='conversation.item.create' and e['item']['type']=='function_call_output');self.assertIn('awaiting_user_review',output['item']['output']);self.assertTrue(any(e['type']=='dwellio.audio' for e in events));ws.send_json({'type':'dwellio.interrupt','itemId':'reply','playedMs':20});ws.send_json({'type':'dwellio.stop'})
        self.assertTrue(any(e['type']=='conversation.item.truncate' and e['audio_end_ms']==20 for e in self.providers[0].sent))
        message_ids=[e['item']['id'] for e in self.providers[0].sent if e['type']=='conversation.item.create' and e['item']['type']=='message']
        self.assertTrue(message_ids)
        self.assertTrue(all(0<len(value)<=32 for value in message_ids),'Realtime conversation-item IDs must fit the provider limit')
    def test_failed_provider_response_is_reported_and_closed(self):
        with self.socket() as ws:
            self.start(ws);self.providers[0].fail_response=True;ws.send_json({'type':'dwellio.text','text':'Hello'})
            events=[]
            while not any(e['type']=='dwellio.error' for e in events):events.append(ws.receive_json())
            self.assertIn('Realtime reply failed',events[-1]['message'])
        self.assertTrue(self.providers[0].closed)
    def test_no_audio_or_context_on_disk(self):
        with self.socket() as ws:self.start(ws);ws.send_json({'type':'dwellio.stop'})
        contents=b''.join(p.read_bytes() for p in Path(self.temp.name).iterdir() if p.is_file())
        for private in [b'Private voice room',b'private-photo.jpg',b'server-provider-key',CODE.encode()]:self.assertNotIn(private,contents)
    def test_text_only_and_malformed_audio(self):
        with self.socket() as ws:
            self.start(ws,voice=False);self.assertEqual(self.providers[0].start['output_modalities'],['text']);ws.send_json({'type':'dwellio.audio','audio':'AAAA'});self.assertEqual(ws.receive_json()['type'],'dwellio.error')
    def test_invalid_language_and_client_provider_override(self):
        with self.socket() as ws:
            ws.send_json({'type':'dwellio.start','version':self.version,'language':'invented-language'});self.assertEqual(ws.receive_json()['type'],'dwellio.error')
        self.assertEqual(self.providers,[])
        with self.socket() as ws:
            self.start(ws);ws.send_json({'type':'session.update','session':{'model':'expensive-override'}});self.assertEqual(ws.receive_json()['type'],'dwellio.error')
    def test_daily_quota(self):
        with patch.dict('os.environ',{'DWELLIO_DAILY_VOICE_SESSIONS':'1'}):
            with self.socket() as ws:self.start(ws);ws.send_json({'type':'dwellio.stop'})
            with self.socket() as ws:self.assertEqual(self.start(ws)['type'],'dwellio.error')
        self.assertEqual(len(self.providers),1)
    def test_proposals_require_current_version_and_known_items(self):
        start=Start.model_validate({'version':self.version})
        for args in [{'baseVersionId':str(uuid4()),'action':'set_budget','budget':2000},{'baseVersionId':self.version['id'],'action':'move_item','itemId':'unknown','xCm':20,'zCm':10},{'baseVersionId':self.version['id'],'action':'delete_project'}]:
            with self.assertRaises(ValueError):validate_proposal(args,start)
        self.assertEqual(session_config(start,'gpt-realtime')['session']['output_modalities'],['audio'])
if __name__=='__main__':unittest.main()
