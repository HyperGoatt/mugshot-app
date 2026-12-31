import { strict as assert } from 'node:assert';
import { randomUUID } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { mkdir, mkdtemp, rm } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import pg from 'pg';
import { socialFixture } from './social-read-fixture.mjs';

// A disposable Unix-socket-only cluster. Never accept a database URL, use a
// developer's default database or contact the linked project.
const work=await mkdtemp('/tmp/mugshot-social-jobs-');
const root=resolve(work,'postgres');
const socket=resolve(work,'socket');
const user='social_local';
const clients=[];
const run=(bin,args)=>execFileSync(bin,args,{stdio:'pipe',env:{PATH:process.env.PATH,LANG:'C'}});
let started=false;
const data=[{kind:'frame',position:33,text:'Cinnamon Black Tea'}];
const owner=randomUUID(), consent=randomUUID(), id=randomUUID();
async function value(db,sql,...args){
  return (await db.query('select (select '+sql+') as val',args)).rows[0].val;
}
const enqueue=(c)=>value(c,'public.social_read_command_v2($1,$2,\'enqueue\',$3,null,$4)',owner,consent,id,JSON.stringify(data));
try {
  await mkdir(socket,{mode:0o700});
  run('initdb',['-D',root,'--no-sync','--encoding=UTF8','-U',user,'--auth-local=trust','--auth-host=reject']);
  run('pg_ctl',['-D',root,'-l',join(work,'log'),'-o',`-c listen_addresses='' -k ${socket} -p 55672 -F`,'-w','start']);
  started=true;
  for(let i=0;i<8;i++){
    const c=new pg.Client({host:socket,user,port:55672,database:'postgres',ssl:false});
    await c.connect();
    clients.push(c);
  }
  const [a,b]=clients;
  await a.query(await socialFixture());
  await a.query('insert into auth.users(id) values($1)',[owner]);
  await a.query("insert into private.social_read_budget(actor,monthly_only) values ($1,true)",[owner]);
  await a.query("select public.social_read_command_v2($1,$2,'consent',null,true)",[owner,consent]);
  await Promise.all(clients.map(enqueue));
  assert.equal(await value(a,'count(*)::int from pgmq.q_mugshot_social'),1);
  const claimed=(await Promise.all(clients.map(c=>value(c,'public.claim_social_read_v2()')))).filter(Boolean);
  assert.equal(claimed.length,1);
  const {handle,lease}=claimed[0];
  const dispatched=await Promise.all(clients.map(c=>value(c,'public.dispatch_social_read_v2($1,$2,true)',handle,lease)));
  assert.equal(dispatched.filter(Boolean).length,1);
  await Promise.all(clients.map(c=>value(c,'public.complete_social_read_v2($1,$2,null,1000)',handle,lease)));
  assert.equal(await value(a,'used_micros::int from private.social_read_months'),1000);
  const ids=clients.map(()=>randomUUID());
  await a.query('insert into auth.users(id) select unnest($1::uuid[])',[ids]);
  await a.query('insert into private.social_read_budget(actor,monthly_only) select unnest($1::uuid[]),true',[ids]);
  await a.query("update private.social_read_months set used_micros=9990000");
  const pilot=await Promise.all(clients.map((c,i)=>value(c,'public.reserve_social_read_v1($1,$2)',ids[i],randomUUID())));
  assert.equal(pilot.filter(Boolean).length,1,'only one pilot can reserve the final cent');
  assert.equal(await value(a,'used_micros::int from private.social_read_months'),10000000);
  assert.equal(await value(a,'public.reserve_social_read_v1($1,null)',owner),false);
  await a.query("update private.social_read_policy set mode='release'; update private.social_read_months set used_micros=24990000");
  const final=await Promise.all(clients.map((c,i)=>value(c,'public.reserve_social_read_v1($1,$2)',ids[i],randomUUID())));
  assert.equal(final.filter(Boolean).length,1);
  assert.equal(await value(a,'used_micros::int from private.social_read_months'),25000000);
  await a.query("update private.social_read_months set used_micros=0");
  await a.query("select public.social_read_command_v2($1,$2,'enqueue',$3,null,$4)",[owner,consent,randomUUID(),JSON.stringify(data)]);
  const racing=await value(a,'public.claim_social_read_v2()');
  await a.query('begin');
  await a.query("select public.social_read_command_v2($1,$2,'consent',null,false)",[owner,consent]);
  const contender=value(b,'public.dispatch_social_read_v2($1,$2,true)',racing.handle,racing.lease);
  await a.query('commit');
  assert.equal(await contender,false);
  assert.equal(await value(a,'used_micros::int from private.social_read_months'),0);
  console.log("Concurrent social admission, queue leases, revoke, settlement and final global reservation passed on disposable PostgreSQL.");
} finally {
  await Promise.all(clients.map(c=>c.end()));
  if(started)run('pg_ctl',['-D',root,'-m','fast','-w','stop']);
  await rm(work,{recursive:true,force:true});
}
