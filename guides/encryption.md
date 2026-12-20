# Encryption

With a key configured, shigoto encrypts job data with AES-256-GCM before it is
written to PostgreSQL and decrypts it when a job is run or read. Workers
always receive plaintext args. For who this protects against, see
[Security](security.md).

## Configuration

Set a 32-byte key in `sys.config`:

```erlang
{shigoto, [
    {pool, my_app_db},
    {encryption_key, <<
        16#a1, 16#b2, 16#c3, 16#d4, 16#e5, 16#f6, 16#07, 16#18,
        16#29, 16#3a, 16#4b, 16#5c, 16#6d, 16#7e, 16#8f, 16#90,
        16#a1, 16#b2, 16#c3, 16#d4, 16#e5, 16#f6, 16#07, 16#18,
        16#29, 16#3a, 16#4b, 16#5c, 16#6d, 16#7e, 16#8f, 16#90
    >>}
]}.
```

Generate one with `crypto:strong_rand_bytes(32)` and keep it out of the
repository. The application does not start with a key of another size.

## What is encrypted

| Column | `encryption_write_format` `v2` (default) | `v1` |
|---|---|---|
| job `args` | encrypted, bound to the worker | encrypted |
| job `meta` | encrypted, bound to the worker | encrypted |
| cron entry `args` | encrypted, bound to the worker | encrypted |
| job `result` | encrypted, bound to the job | **plaintext** |
| `deps_results` (results handed to a waiting job) | encrypted, bound to the job each came from | **plaintext** |
| batch `callback_args` | encrypted, bound to the callback worker | **plaintext** |
| `unique_key` | HMAC-SHA256 of the unique fields | the same |
| `errors` | plaintext, values removed (see [Security](security.md#what-is-recorded-about-a-failure)) | the same |
| `worker`, `queue`, `tags`, `partition_key`, `state`, timestamps, cron `name` and `schedule` | plaintext | plaintext |

`v2` is written unless `{encryption_write_format, v1}` is set, from 3.0. It
was `v1` up to 2.1. `v1` is the frame releases up to 1.10 write, and covers
what they covered. Every release from 1.11 reads both. The format written
must be one `encryption_read_formats` reads, or the application does not
start.

> #### Write `v1` while a node can be on 1.10 {: .warning}
>
> Releases up to 1.10 cannot read a `v2` frame. A 1.10 node that claims a job
> written as `v2` (a node not yet upgraded, or one rolled back) hands the stored
> string to `perform/1` in place of the args. The attempt fails, and a job that
> only such nodes claim runs out of attempts and is discarded. While such a
> node can claim jobs, set `{encryption_write_format, v1}`.

## How it works

1. On insert the args are JSON-encoded and encrypted under a fresh random
   96-bit nonce. The stored value is a JSON string, `"enc:..."` or
   `"enc:v2:..."`.
2. A claimed job is passed around as stored. It is decrypted when it is about
   to run, after its worker has been checked, and the plaintext exists only in
   the process running it.
3. A value that does not decrypt never reaches `perform/1`. The job fails with
   `decrypt_failed`, retries, and is discarded when it is out of attempts.
4. `shigoto:get_job/1`, `shigoto:get_batch/1` and `m:shigoto_dashboard`
   answer decrypted values. A value that does not open is shown as
   `"decrypt_failed"`, never as ciphertext.

Insert functions answer the row as stored: `args` in the map returned by
`shigoto:insert/1` is the ciphertext.

## Upgrading encryption

From a release that writes v1 (2.1 and earlier by default), with a key
configured:

1. Deploy 3.0 to every node, in any order. From 1.11 to 2.1 nothing needs to
   be set: 3.0 writes v2 and those releases read it, so while releases are
   mixed, and after a rollback, every node can run every job. From 1.10 or
   earlier, or with `require_encrypted`, set `{encryption_write_format, v1}`
   first.
2. Once every node runs 3.0 and you will not go back to 1.10, set
   `{encryption_write_format, v2}` on every node. New values are written as
   v2; nodes that still write v1 read them. With `require_encrypted`, set it
   to `false` until step 4: under v2 it refuses the plaintext results and
   callback args v1 wrote, until step 3 seals them. Plaintext args and meta
   are run in that window. Staying on `v1` keeps `require_encrypted` on args
   and meta, with results in the clear.
3. Run `shigoto:reencrypt()` once, from a 3.0 node: run on 2.1 it writes v2
   results and callback args back in the clear. It rewrites stored jobs,
   archived jobs and batches as v2, encrypts what was plaintext, moves every `unique_key` to
   the HMAC under the current key, and writes into the `meta` of every waiting
   job which jobs it waits for (`_shigoto_deps`), which is what a job is
   handed results by after step 4.
4. When it reports `failed => 0` and `skipped => 0`, set
   `{encryption_read_formats, [v2]}`, `{encryption_write_format, v2}` and
   `{require_encrypted, true}`. Keep the write format set: a node rolled back
   to 2.1 writes v1 unless told otherwise, and 3.0 does not start with
   `[v2]`, or with `require_encrypted`, and no write format.

After step 4 a v1 frame, or a plaintext row inserted by hand, is refused
instead of run, and a job is handed a result only when its sealed `meta` names
the job that produced it.

What happens when v2 is written too early: a 1.10 node that claims a job
written as v2 cannot open its args. It does not fail the job itself; it passes
the stored string to `perform/1` in place of the args map. A worker that
matches on a map fails with `function_clause`, the attempt is counted and the
job is retried, on whichever node claims it next. A job that only 1.10 nodes
claim runs out of attempts and is discarded. No plaintext is exposed. The same
happens after a rollback to 1.10 with v2 jobs still waiting.

Until v2 is written, values are as 1.10 left them: a v1 ciphertext is not bound to
its row, and results and batch callback args are not encrypted.

`shigoto:reencrypt/0,1` is safe while the queue runs and can be run again at
any time: each value is written back only if the row still holds what was
read, and a row that changed is counted as `skipped`. It answers counts per
table:

```erlang
{ok, #{
    jobs := #{scanned := 1200, rewritten := 2350, skipped := 0, failed := 0},
    archive := #{...},
    batches := #{...}
}} = shigoto:reencrypt(#{batch_size => 500}).
```

`failed` counts values that do not open under any configured key, a
ciphertext that was moved to another row or column, and a `unique_key` written
under a key that is no longer listed. They are left as they are.

Turning encryption on for a table that already holds plaintext jobs is the
same procedure from step 2.

## Key rotation

Use `encryption_keys`, a list. Values are written under the first key and
read under whichever key wrote them:

1. Deploy `{encryption_keys, [OldKey, NewKey]}` to every node. Every node can
   now read the new key; none writes under it.
2. Deploy `{encryption_keys, [NewKey, OldKey]}`. New values are written under
   `NewKey`.
3. Run `shigoto:reencrypt()`.
4. Deploy `{encryption_keys, [NewKey]}`.

Do not skip step 1 in a rolling deploy: a node that has not been given
`NewKey` yet fails the jobs written under it.

Do not do step 4 until `reencrypt` reports `failed => 0` and `skipped => 0`
for every table. A value it could not rewrite is unreadable once `OldKey` is
gone.

### Unique jobs

`unique_key` is an HMAC under the encryption key, so it changes with the key.
A unique insert looks for a job under every listed key and stores it under
the first, so duplicates are still found across steps 1 to 3. `reencrypt`
moves the `unique_key` of every row in `shigoto_jobs` to the first key. After
a clean run `OldKey` can be removed and duplicates are still found. A
`unique_key` written under a key that is already gone cannot be moved and is
counted as `failed`.

Turning encryption on is covered the same way. A job inserted before a key
was configured has its unique fields in `unique_key` in the clear, and
`reencrypt` replaces that with the HMAC. Until it has, a unique insert has to
look for such a job by the unique fields of the job being inserted, which
means sending them to PostgreSQL as a query parameter, where statement
logging (`log_statement`, `log_min_duration_statement`, `auto_explain`) can
record them. It does that only while such a job is stored:

- When the application starts, a node looks whether `shigoto_jobs` holds a
  `unique_key` that is no HMAC, and keeps the answer.
- The node that ran `shigoto:reencrypt/0,1` looks again when the run ends.
- Every node whose answer is that one is stored looks again each
  `rescue_interval` (60 seconds unless set), whether or not it runs a queue.
  So once a run has replaced the last of them, the node that ran it stops
  sending the unique fields at once and every other node within one
  `rescue_interval`, without a restart.
- A node whose answer is that none is stored does not look again until it
  starts again. That is every node of an installation that had its key from
  the start, and there a unique insert sends HMACs only.
- A check PostgreSQL does not answer is taken as "one is stored": the node
  logs `shigoto_raw_unique_check_failed` once, goes on looking for the form
  in the clear, and asks again each `rescue_interval`. Read the other way, a
  duplicate of a job from before the key would be inserted unnoticed.
- With `{require_encrypted, true}` it never looks for the form in the clear.

What this does not cover is a rollout that turns encryption on one node at a
time. A node without the key stores and finds unique fields in the clear; a
node with the key stores HMACs, and finds jobs in the clear only if one was
stored when it started. So while both kinds of node insert, the same unique
job can be inserted once by each. Give every node the key in one deploy if
your unique jobs cannot tolerate that, or run `shigoto:reencrypt()` on a node
with the key once the last node has it. Nodes on 1.10 with the same key are
not affected: they store the same HMAC and take the same lock.

A key should encrypt fewer than 2^32 values. In `v1` that counts every value
the key ever wrote. In `v2` each worker and column has its own derived key, so
the bound applies to each separately.

## Requiring encryption

By default a row with plaintext args is run even though a key is configured,
so that jobs inserted before encryption was turned on keep working. It also
means someone who can write to the table can enqueue a job without knowing
the key. `{require_encrypted, true}` closes that: plaintext `args` or `meta`
fail the job with `plaintext_refused`. It needs `encryption_write_format` to
be set, and what it refuses follows it: with `v2` a plaintext result is not
handed to a waiting job, a waiting job is handed only the results its sealed
`meta` names (bound to its row's worker once `encryption_read_formats` is
`[v2]`: a v1 `meta` is bound to nothing), and plaintext batch callback args
are not run either. With `v1` results are written in the clear, as 1.10
wrote them, and are handed on.

## Filtering on args

Stored args are ciphertext, so PostgreSQL cannot match them. With an encryption
key configured, an `args` filter on `shigoto:cancel_by/1,2`,
`shigoto:retry_by/1,2` or `shigoto_repo:find_jobs/2` (and so the DB-backed
`shigoto_testing` assertions) answers
`{error, args_filter_unsupported_with_encryption}` rather than matching
nothing. Filter on `worker`, `queue`, `tags` or `state` instead.

## Results that look like a frame

`args`, `meta` and cron args are objects in the clear, so a string that starts
with `enc:` is a ciphertext there. A result is whatever the worker returned,
and a worker may return `{ok, <<"enc:hello">>}`. In `result`, `deps_results`
and `callback_args` such a string is only taken for a ciphertext when the rest
is base64 of at least a frame's header (28 bytes for v1, 32 for v2). A result
that does have that form is stored encrypted, also in `v1`, so it is read back
as what the worker returned.

One case is left: a result of that exact form stored in the clear by 1.10 or
earlier, or before a key was configured, cannot be told from a ciphertext and
fails to open.

## Without encryption

If no key is configured, everything is stored as plaintext JSON. This is the
default.
