# Controlled delivery-claim rollout (#106)

Authoritative migration: `supabase/migrations/20261104204533_email_delivery_claims.sql`.
Do not duplicate it or edit historical SQL. It adds nullable UUID/timestamp
claims to both queues, two partial due-job indexes and replaces the existing
birthday-date cancellation trigger function. It must preserve pre-existing
rows and grants, and must never mark a claimed job as cancelled or sent.
No provider call or scheduler is installed by the migration itself.

## Verified hosted preflight (2026-11-29)

The hosted project vbokappwelyrvoxnkigp has none of the four claim columns.
The existing birthday cancellation trigger/function and all 17 referenced
columns exist; the function is SECURITY DEFINER and not executable by
anon/authenticated, but is not claim-aware. The original version
20261104204533 (or corresponding delivery-claim name) is absent from history.
Latest recorded version: 20261122195412. The eleven approved application
migrations have different hosted version numbers mapped in
supabase/rollout/task-manager.json; those must not be replayed.
Never run db reset, blind db push, or repair history based solely on the
repository timestamp. Confirm actual definitions and record the actual
hosted migration version after an authorized migration, not a fabricated one.

## Controlled sequence (not executed)

1. Review original SQL and the existing migration history mapping; capture
   backup/recovery point and coordinate a maintenance window. Stop all mail
   consumers/schedulers and verify no in-flight send before touching claims.
   Existing older consumers do not honor the claim protocol.
2. Run `supabase/audits/email_delivery_claim_rollout.sql` and
   `supabase/audits/mail_worker_schema_gate.sql` as operator; all pre checks
   must pass. Inspect index definitions and function body if objects already
   exist, since IF NOT EXISTS cannot repair incorrect definitions. Confirm
   source history/hash and pending counts without exposing addresses or keys.
3. Rehearse original migration against disposable schema. The new regression
   test upgrades the historical baseline and confirms unchanged queue rows,
   one conditional claim, cancellation only for unclaimed jobs, preserved
   permissions, valid indexes and repeat execution.
4. Obtain explicit live approval. Apply only reviewed original SQL atomically
   via approved Supabase migration workflow; capture actual history version
   and record mapping. Do not deploy or enable delivery during this step.
5. Re-run both catalog gates (all ready), compare before/after counts with
   consumers paused; verify hosted history and no unexpected grant changes.
   Keep delivery paused until one compatible consumer, authorized operator,
   reviewed pending rows and controlled end-to-end tests are verified.

Rollback: do not drop claim columns/indexes or clear durable claims while a
provider outcome could be unknown. Pause consumption and investigate using
provider evidence; use backup/reviewed forward fix if necessary. Do not mark
messages sent manually without evidence. #26 and operational rollout remain
open, separate from this preparation issue. No live changes performed.
