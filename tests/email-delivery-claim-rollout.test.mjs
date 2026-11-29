import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
import {pg_trgm} from '@electric-sql/pglite/contrib/pg_trgm';

test('existing claim migration preserves historical rows, grants and claimed birthday jobs on upgrade',async t=>{
 const db=new PGlite({extensions:{pg_trgm}});t.after(()=>db.close());
 const read=p=>readFile(new URL(p,import.meta.url),'utf8');
 await db.exec(await read('./helpers/supabase-auth.sql'));
 await db.exec(await read('../supabase/bootstrap/schema.sql'));
 await db.exec(await read('../supabase/bootstrap/reference-data.sql'));
 const audit=await read('../supabase/audits/email_delivery_claim_rollout.sql');
 const report=async()=> (await db.query(audit)).rows;
 const before=await report();
 assert.ok(before.filter(r=>r.phase==='pre').every(r=>r.ready),JSON.stringify(before.filter(r=>r.phase==='pre'&&!r.ready)));
 assert.equal(before.filter(r=>r.phase==='post'&&r.ready).length,0);
 const id='10000000-0000-4000-8000-000000000009';
 await db.query("insert into members(id,name,email,birth_day,birth_month) values($1,'Fixture','fixture@example.invalid',1,1)",[id]);
 const params=JSON.stringify({birthday_person_id:id,birthday_day:1,birthday_month:1});
 for(const status of ['pending','pending','sent']){
  await db.query("insert into email_queue(recipient_email,template_code,template_params,status) values('fixture@example.invalid','birthday_personal',$1::jsonb,$2)",[params,status]);
 }
 const old=(await db.query("select id,recipient_email,template_code,template_params,status from email_queue order by id")).rows;
 const migration=await read('../supabase/migrations/20261104204533_email_delivery_claims.sql');
 await db.exec(migration);
 await db.exec(migration);
 assert.deepEqual((await db.query("select id,recipient_email,template_code,template_params,status from email_queue order by id")).rows,old);
 const after=await report();assert.ok(after.every(r=>r.ready),JSON.stringify(after.filter(r=>!r.ready)));
 const birthdays=old.filter(r=>r.template_code==='birthday_personal');
 const claim=await db.query("update email_queue set delivery_claim_token=gen_random_uuid(),delivery_claimed_at=now() where id=$1 and status='pending' and delivery_claim_token is null returning delivery_claim_token",[birthdays[0].id]);
 assert.equal(claim.rows.length,1);
 assert.equal((await db.query("update email_queue set delivery_claim_token=gen_random_uuid() where id=$1 and status='pending' and delivery_claim_token is null returning id",[birthdays[0].id])).rows.length,0);
 await db.query("update members set birth_day=2 where id=$1",[id]);
 const rows=(await db.query("select status,delivery_claim_token from email_queue where template_code='birthday_personal' order by id")).rows;
 assert.deepEqual(rows.map(r=>r.status),['pending','failed','sent']);
 assert.equal(rows[0].delivery_claim_token,claim.rows[0].delivery_claim_token);
 await db.exec('SET ROLE anon');
 await assert.rejects(db.query('select * from email_queue'),e=>e.code==='42501');
 await db.exec('RESET ROLE');
 await db.exec('DROP INDEX public.email_queue_unclaimed_pending_idx');
 assert.equal((await report()).find(r=>r.name==='index:email_queue_unclaimed_pending_idx').ready,false);
});
