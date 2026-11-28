"""Optional AI processor for local-first Dwellio.

Processing buffers expire within 30 minutes; uploads may briefly use the HTTP
framework’s temporary spool and are closed after parsing. SQLite holds
opaque job IDs/hashes/status for one day to prevent duplicate paid submissions.
No accounts, Supabase calls, project database or remote image library are used.
Run exactly one worker process; access is protected by a private service code.
"""
import asyncio
from contextlib import asynccontextmanager, suppress
from dataclasses import dataclass, field
import hashlib
import hmac
import json
import os
from pathlib import Path
import secrets
import sqlite3
import time
from typing import Annotated
from uuid import UUID
from dotenv import load_dotenv
from fastapi import Depends, FastAPI, File, Form, Header, HTTPException, Request, UploadFile
from fastapi.responses import Response
import httpx
from pydantic import ValidationError
from server.ai import Brief, MAX_PHOTO, normalized_photo, render_preview
from server.offers import lookup as lookup_offers
from server.realtime import register_realtime
from server.recommendations import register_recommendations

load_dotenv(Path(__file__).resolve().parents[1]/'.env',override=False)
TTL=30*60

def state_path():
    return Path(os.getenv('DWELLIO_STATE_DIR') or Path.home()/'.cache/dwellio-service')

def service_code():
    configured=os.getenv('DWELLIO_SERVICE_TOKEN','').strip()
    if configured:return configured
    folder=state_path();folder.mkdir(parents=True,exist_ok=True,mode=0o700)
    path=folder/'access-code.txt'
    if not path.exists():
        with path.open('x') as file:file.write(secrets.token_urlsafe(32))
        path.chmod(0o600)
    return path.read_text().strip()

@dataclass(frozen=True)
class Settings:
    openai_key: str=field(default_factory=lambda:os.getenv('OPENAI_API_KEY',''))
    image_model: str=field(default_factory=lambda:os.getenv('OPENAI_IMAGE_MODEL','gpt-image-2.6-flare'))
    text_model: str=field(default_factory=lambda:os.getenv('OPENAI_TEXT_MODEL','gpt-6.1-terra'))
    access_code: str=field(default_factory=service_code)
    directory: Path=field(default_factory=state_path)
    daily_limit: int=field(default_factory=lambda:int(os.getenv('DWELLIO_DAILY_GENERATIONS','5')))
    @property
    def ready(self):return bool(self.openai_key and len(self.access_code)>=24)

class Processor:
    def __init__(self,settings,renderer=render_preview):
        self.settings,self.renderer=settings,renderer
        settings.directory.mkdir(parents=True,exist_ok=True,mode=0o700)
        path=settings.directory/'job-status.sqlite'
        self.db=sqlite3.connect(path,check_same_thread=False)
        path.chmod(0o600)
        self.db.execute('create table if not exists jobs(id text primary key, owner text not null, digest text not null, status text not null, created real not null, error text)')
        self.db.execute("update jobs set status='FAILED',error='The service restarted. An earlier provider call may have completed; check its usage before requesting a fresh preview.' where status in ('PENDING','RUNNING')")
        self.db.commit()
        self.jobs={};self.tasks=set();self.semaphore=asyncio.Semaphore(1)
    def cleanup(self):
        now=time.time()
        for job_id,job in list(self.jobs.items()):
            if now-job['created']>TTL:
                self.jobs.pop(job_id,None)
                self.db.execute("update jobs set status='FAILED',error='The temporary result expired. Your previous design remains on the phone.' where id=?",(job_id,))
        self.db.execute('delete from jobs where created<?',(now-86400,));self.db.commit()
    def row(self,job_id,owner):
        row=self.db.execute('select status,error,created from jobs where id=? and owner=?',(job_id,owner)).fetchone()
        if row is None:raise HTTPException(404,'Preview request not found. Your saved projects remain on the phone.')
        return row
    def submit(self,job_id,owner,digest,brief,photo):
        self.cleanup()
        old=self.db.execute('select owner,digest,status from jobs where id=?',(job_id,)).fetchone()
        if old:
            if old[0]!=owner:raise HTTPException(404,'Preview request not found.')
            if old[1]!=digest:raise HTTPException(409,'This request ID already contains a different design.')
            return
        count=self.db.execute('select count(*) from jobs where owner=? and created>?',(owner,time.time()-86400)).fetchone()[0]
        if count>=max(1,self.settings.daily_limit):raise HTTPException(429,'Daily preview limit reached. Try again tomorrow.')
        if len(self.jobs)>=5:raise HTTPException(429,'The preview service is busy. Try again after another request finishes.')
        now=time.time()
        self.db.execute('insert into jobs values(?,?,?,?,?,null)',(job_id,owner,digest,'PENDING',now));self.db.commit()
        self.jobs[job_id]={'photo':photo,'brief':brief,'created':now,'output':None,'notes':None}
        task=asyncio.create_task(self.run(job_id));self.tasks.add(task);task.add_done_callback(self.tasks.discard)
    async def run(self,job_id):
        async with self.semaphore:
            job=self.jobs.get(job_id)
            if job is None:return
            self.db.execute("update jobs set status='RUNNING' where id=?",(job_id,));self.db.commit()
            try:
                async with httpx.AsyncClient(follow_redirects=False) as client:
                    output,observations=await self.renderer(job['brief'],job['photo'],self.settings,client)
                if job_id not in self.jobs:return
                job.update(output=output,notes='AI illustration: verify product appearance, positions and fit.\n\nPhoto observations (unverified):\n'+'\n'.join(f"{key}: {'; '.join(values)}" for key,values in observations.items()))
                self.db.execute("update jobs set status='COMPLETED' where id=?",(job_id,))
            except asyncio.CancelledError:raise
            except Exception:
                self.db.execute("update jobs set status='FAILED',error='The AI preview could not finish. Your previous design is safe. If a provider request timed out, check its usage before requesting a new preview.' where id=?",(job_id,))
            finally:
                job.pop('photo',None);job.pop('brief',None);self.db.commit()
    def status(self,job_id,owner):
        self.cleanup();status,error,_=self.row(job_id,owner)
        if status=='COMPLETED' and job_id not in self.jobs:
            status='FAILED';error='The temporary result is no longer available. Your previous design is safe.'
        return {'id':job_id,'status':status,'error':error,'notes':self.jobs.get(job_id,{}).get('notes')}
    async def close(self):
        for task in self.tasks:task.cancel()
        if self.tasks:await asyncio.gather(*self.tasks,return_exceptions=True)
        self.jobs.clear();self.db.close()


def create_app(settings=None,renderer=render_preview,realtime_connector=None):
    settings=settings or Settings()
    @asynccontextmanager
    async def lifespan(app):
        processor=Processor(settings,renderer);app.state.processor=processor
        async def housekeeping():
            while True:
                await asyncio.sleep(60);processor.cleanup()
        task=asyncio.create_task(housekeeping())
        yield
        task.cancel()
        with suppress(asyncio.CancelledError):await task
        await processor.close()
    app=FastAPI(title='Dwellio optional AI processor',lifespan=lifespan,docs_url=None,redoc_url=None)
    @app.middleware('http')
    async def private_responses(request,call_next):
        if request.method=='POST':
            body=bytearray()
            async for chunk in request.stream():
                body.extend(chunk)
                if len(body)>MAX_PHOTO+128*1024:return Response('Request too large',413,headers={'Cache-Control':'no-store'})
            request._body=bytes(body)
        response=await call_next(request);response.headers['Cache-Control']='no-store';response.headers['X-Content-Type-Options']='nosniff';return response
    async def authenticated(authorization:Annotated[str|None,Header()]=None):
        if len(settings.access_code)<24:raise HTTPException(503,'Configure the design service access code.')
        if not authorization or not authorization.startswith('Bearer ') or len(authorization)>512 or not hmac.compare_digest(authorization[7:].encode(),settings.access_code.encode()):
            raise HTTPException(401,'The service access code is missing or incorrect. Update it in Settings.')
        return hashlib.sha256(settings.access_code.encode()).hexdigest()
    @app.get('/health')
    async def health():return {'status':'ready' if settings.ready else 'configuration_required','aiConfigured':settings.ready,'projectStorage':'device_only','temporaryRetentionSeconds':TTL}
    @app.get('/api/session')
    async def session(owner:Annotated[str,Depends(authenticated)]):return {'authorized':True,'aiConfigured':settings.ready}
    @app.get('/api/offers/{product_id}')
    async def offers(product_id:str,country:str='IN',postal:str=''):
        if country not in ('IN','US') or len(product_id)>80 or len(postal)>20:raise HTTPException(422,'Choose a supported country and postal code.')
        result=await lookup_offers(product_id,country,postal)
        if result is None:raise HTTPException(404,'Catalog product not found.')
        return result
    @app.post('/api/generate',status_code=202)
    async def generate(request:Request,owner:Annotated[str,Depends(authenticated)],payload:Annotated[str,Form(max_length=65536)],idempotencyKey:Annotated[UUID,Form()],image:Annotated[UploadFile,File()]):
        if not settings.ready:raise HTTPException(503,'The service needs an OpenAI API key before it can create previews.')
        try:brief=Brief.model_validate_json(payload)
        except ValidationError:raise HTTPException(422,'Check the room details and furniture dimensions.') from None
        if brief.version.id!=idempotencyKey:raise HTTPException(422,'The request ID must match the proposed design version.')
        photo=normalized_photo(await image.read(MAX_PHOTO+1));await image.close()
        digest=hashlib.sha256(json.dumps(brief.model_dump(mode='json'),sort_keys=True).encode()+photo).hexdigest()
        processor=request.app.state.processor;job_id=str(idempotencyKey)
        processor.submit(job_id,owner,digest,brief,photo)
        return {'id':job_id,'status':processor.status(job_id,owner)['status']}
    @app.get('/api/generate/{job_id}')
    async def status(job_id:UUID,request:Request,owner:Annotated[str,Depends(authenticated)]):return request.app.state.processor.status(str(job_id),owner)
    @app.get('/api/generate/{job_id}/image')
    async def result(job_id:UUID,request:Request,owner:Annotated[str,Depends(authenticated)]):
        processor=request.app.state.processor;job=processor.status(str(job_id),owner)
        if job['status']!='COMPLETED':raise HTTPException(409,'The preview is not ready or its temporary result expired.')
        return Response(processor.jobs[str(job_id)]['output'],media_type='image/jpeg')
    register_realtime(app,settings,realtime_connector)
    register_recommendations(app)
    return app

app=create_app()
