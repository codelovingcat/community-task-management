-- Read-only preflight/postflight for existing migration 20261104204533.
-- No recipient data, credentials or email content. History is audited separately.
WITH required(table_name,column_name) AS (
 VALUES ('email_queue','next_attempt_at'),('email_queue','status'),
 ('email_queue','template_params'),('email_queue','template_code'),('email_queue','error_message'),('email_queue','updated_at'),
 ('speaker_email_queue','scheduled_at'),('speaker_email_queue','status'),
 ('birthday_email_deliveries','birthday_person_id'),('birthday_email_deliveries','notification_year'),
 ('notifications','type'),('notifications','related_id'),('notifications','created_at'),('notifications','dedupe_key'),
 ('members','id'),('members','birth_day'),('members','birth_month')
), claims(table_name,column_name,column_type) AS (
 VALUES ('email_queue','delivery_claim_token','uuid'),('email_queue','delivery_claimed_at','timestamp with time zone'),
 ('speaker_email_queue','delivery_claim_token','uuid'),('speaker_email_queue','delivery_claimed_at','timestamp with time zone')
), wanted_indexes(table_name,index_name,key_column) AS (
 VALUES ('email_queue','email_queue_unclaimed_pending_idx','next_attempt_at'),
 ('speaker_email_queue','speaker_email_queue_unclaimed_pending_idx','scheduled_at')
), target_function AS (
 SELECT p.oid,p.prosecdef,p.prosrc,p.proconfig FROM pg_proc p
 WHERE p.oid=to_regprocedure('public.cancel_stale_birthday_jobs_on_date_change()')
)
SELECT 'pre' AS phase,'dependency:'||r.table_name||'.'||r.column_name AS name,
 EXISTS(SELECT 1 FROM information_schema.columns c WHERE c.table_schema='public' AND c.table_name=r.table_name AND c.column_name=r.column_name) AS ready FROM required r
UNION ALL SELECT 'pre','cancellation_trigger',EXISTS(
 SELECT 1 FROM pg_trigger t JOIN target_function f ON f.oid=t.tgfoid
 WHERE t.tgrelid=to_regclass('public.members') AND NOT t.tgisinternal AND t.tgenabled IN ('O','A'))
UNION ALL SELECT 'pre','cancellation_function_security',EXISTS(
 SELECT 1 FROM target_function f WHERE f.prosecdef
 AND NOT has_function_privilege('anon',f.oid,'EXECUTE')
 AND NOT has_function_privilege('authenticated',f.oid,'EXECUTE')
 AND 'search_path=pg_catalog, public'=ANY(f.proconfig))
UNION ALL SELECT 'post','claim:'||r.table_name||'.'||r.column_name,EXISTS(
 SELECT 1 FROM information_schema.columns c WHERE c.table_schema='public' AND c.table_name=r.table_name AND c.column_name=r.column_name AND c.data_type=r.column_type AND c.is_nullable='YES') FROM claims r
UNION ALL SELECT 'post','index:'||r.index_name,EXISTS(
 SELECT 1 FROM pg_index i JOIN pg_class idx ON idx.oid=i.indexrelid
 JOIN pg_class tbl ON tbl.oid=i.indrelid JOIN pg_namespace n ON n.oid=tbl.relnamespace
 WHERE n.nspname='public' AND tbl.relname=r.table_name AND idx.relname=r.index_name
 AND i.indisvalid AND i.indisready AND i.indnkeyatts=1
 AND pg_get_indexdef(i.indexrelid,1,true)=r.key_column
 AND pg_get_expr(i.indpred,i.indrelid) LIKE '%status%pending%'
 AND pg_get_expr(i.indpred,i.indrelid) LIKE '%delivery_claim_token IS NULL%') FROM wanted_indexes r
UNION ALL SELECT 'post','claim_aware_cancellation',EXISTS(
 SELECT 1 FROM target_function f WHERE position('AND delivery_claim_token IS NULL' in f.prosrc)>0)
ORDER BY phase,name;
