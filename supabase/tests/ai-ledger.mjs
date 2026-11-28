import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
const db=new PGlite();let checks=0;
const ok=value=>{assert.ok(value);checks++};
const a='a'.repeat(64),b='b'.repeat(64),c='c'.repeat(64),digest='d'.repeat(64);
const id=n=>`00000000-0000-4000-8000-${String(n).padStart(12,'0')}`;
await db.exec('create role anon;create role authenticated;create role service_role bypassrls;grant usage on schema public to anon,authenticated,service_role;');
await db.exec(await readFile(new URL('../migrations/202611280001_hosted_ai.sql',import.meta.url),'utf8'));
async function role(name){await db.exec('reset role');await db.exec('set role '+name)}
async function denied(sql){let failed=false;try{await db.query(sql)}catch{failed=true}ok(failed)}
async function claim(n,owner=a,hash=digest,limit=5){return(await db.query('select public.ai_claim_preview($1,$2,$3,$4) as value',[id(n),owner,hash,limit])).rows[0].value}
async function voice(n,owner,limit=20){return(await db.query('select public.ai_claim_voice($1,$2,$3) as value',[id(n),owner,limit])).rows[0].value}
for(const name of ['anon','authenticated']){
 await role(name);
 for(const table of ['ai_processing_jobs','ai_voice_sessions'])await denied('select * from public.'+table);
 await denied(`select public.ai_claim_preview('${id(1)}','${a}','${digest}',5)`);
 await denied(`select public.ai_claim_voice('${id(1)}','${a}',20)`);
 await denied('select public.ai_cleanup()');
}
await role('service_role');
ok((await claim(1)).start===true);
ok((await claim(1)).start===false);
ok((await claim(1,b)).error==='not_found');
ok((await claim(1,a,c)).error==='conflict');
ok((await claim(2,a,digest,1)).error==='quota');
await db.query("update public.ai_processing_jobs set status='FAILED' where id=$1",[id(1)]);
ok((await claim(1)).status==='FAILED');ok((await claim(2,a,digest,1)).error==='quota');
await db.exec('delete from public.ai_processing_jobs');
for(let i=1;i<=5;i++)ok((await claim(i,String(i).repeat(64))).start===true);
ok((await claim(6,'6'.repeat(64))).error==='busy');
await db.exec("update public.ai_processing_jobs set created_at=now()-interval '151 seconds';select public.ai_cleanup();");
ok((await db.query("select count(*)::int as count from public.ai_processing_jobs where status='RUNNING'")).rows[0].count===0);
await db.exec('delete from public.ai_processing_jobs');
await claim(20);await db.query("update public.ai_processing_jobs set status='COMPLETED',result_base64='YQ==',notes='Temporary observations',created_at=now()-interval '31 minutes' where id=$1",[id(20)]);
await db.exec('select public.ai_cleanup()');
const row=(await db.query('select * from public.ai_processing_jobs where id=$1',[id(20)])).rows[0];ok(row.status==='FAILED'&&row.result_base64===null&&row.notes===null);
ok((await claim(20)).start===false);
ok(await voice(30,a,1));ok(await voice(31,b));ok(!(await voice(32,c)));
await db.query('update public.ai_voice_sessions set closed_at=now() where id=$1',[id(30)]);
ok(await voice(32,c));ok(!(await voice(33,a,1)));
await db.exec("update public.ai_processing_jobs set created_at=now()-interval '25 hours';update public.ai_voice_sessions set created_at=now()-interval '25 hours';select public.ai_cleanup();");
ok((await db.query('select count(*)::int as n from public.ai_processing_jobs')).rows[0].n===0);
ok((await db.query('select count(*)::int as n from public.ai_voice_sessions')).rows[0].n===0);
await db.exec('reset role');
ok((await db.query("select count(*)::int as n from pg_tables where schemaname='public' and rowsecurity")).rows[0].n===2);
await db.close();console.log(`${checks} hosted AI ownership, idempotency, quota, expiry and private-access checks passed.`);
