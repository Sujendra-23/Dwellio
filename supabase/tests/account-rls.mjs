import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';
const db = new PGlite();
const a='11111111-1111-4111-8111-111111111111',b='22222222-2222-4222-8222-222222222222',c='33333333-3333-4333-8333-333333333333';
let checks=0;
const ok=(value)=>{assert.ok(value);checks++};
await db.exec(`create role anon;create role authenticated;create schema auth;create table auth.users(id uuid primary key);create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;grant usage on schema auth,public to anon,authenticated;grant execute on function auth.uid() to anon,authenticated;insert into auth.users values ('${a}'),('${b}'),('${c}');`);
await db.exec(await readFile(new URL('../migrations/202611260001_accounts.sql',import.meta.url),'utf8'));
async function identity(id,role='authenticated'){await db.exec('reset role');await db.query("select set_config('request.jwt.claim.sub',$1,false)",[id]);await db.exec(`set role ${role}`)}
async function insert(id){return db.query('insert into public.delivery_profiles(id,display_name,country,address_line1,city,postal_code) values($1,$2,$3,$4,$5,$6)',[id,'Test resident','IN','12 Example Street','Bengaluru','560001'])}
async function denied(action){let failed=false;try{await action()}catch{failed=true}ok(failed)}
await identity(a);await insert(a);ok((await db.query('select * from public.delivery_profiles')).rows[0].id===a);
await identity(b);ok((await db.query('select * from public.delivery_profiles')).rows.length===0);
await denied(()=>insert(c));
ok((await db.query("update public.delivery_profiles set city='Not allowed' where id=$1 returning *",[a])).rows.length===0);
ok((await db.query('delete from public.delivery_profiles where id=$1 returning *',[a])).rows.length===0);
await insert(b);await denied(()=>db.query('update public.delivery_profiles set id=$1 where id=$2',[c,b]));
await identity(a);ok((await db.query('select city from public.delivery_profiles')).rows[0].city==='Bengaluru');
await denied(()=>db.query('insert into public.delivery_profiles(id,display_name,country,address_line1,city,postal_code) values($1,$2,$3,$4,$5,$6) on conflict(id) do update set city=excluded.city',[b,'Test','IN','12 Example Street','Changed','560001']));
await identity('', 'anon');await denied(()=>db.query('select * from public.delivery_profiles'));await denied(()=>insert(c));
await db.exec('reset role');await db.query('delete from auth.users where id=$1',[a]);
await identity(a);ok((await db.query('select * from public.delivery_profiles')).rows.length===0);await denied(()=>insert(a));
await db.exec('reset role');ok((await db.query("select tablename from pg_tables where schemaname='public'")).rows.every(row=>row.tablename==='delivery_profiles'));
await db.close();console.log(`${checks} PostgreSQL isolation, ownership, anonymous-access and deletion checks passed.`);
