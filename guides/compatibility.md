# Compatibility

What a shigoto version number promises, and what shigoto runs on.

## Releases

Every merge to `main` is a release. The commit type sets the bump: a fix or a
documentation change is a patch, a feature a minor, and a change marked
breaking (`!`) a major. The [changelog](https://hexdocs.pm/shigoto/changelog.html) lists every release.
CI publishes each one to Hex from its tag and signs a SLSA build provenance
attestation for the package:

```bash
curl -sO https://repo.hex.pm/tarballs/shigoto-3.0.5.tar
gh attestation verify shigoto-3.0.5.tar --repo Taure/shigoto \
  --signer-workflow Taure/erlang-ci/.github/workflows/hex-provenance.yml
```

Depend on `{shigoto, "~> 3.0"}` to take patches and minors without a code
change. The [Upgrading](upgrading.md) guide has the steps for each major.

## Public API

The public API is what HexDocs documents:

- the functions, types and callbacks of documented modules (`shigoto`,
  `shigoto_worker`, `shigoto_testing`, `shigoto_middleware`,
  `shigoto_propagator`, `shigoto_db`, `shigoto_migration`, and the others in
  the module list);
- the configuration keys and their defaults;
- the error terms the docs name, such as `{ok, {conflict, Job}}` or
  `{error, {invalid_priority, Priority}}`;
- the telemetry event names, measurements and metadata in the
  [Telemetry](telemetry.md) guide.

A module or function hidden from the docs (`-moduledoc false`, `-doc false`)
is not API and can change in any release. So can log messages, the SQL shigoto
runs, and the layout of its tables.

| Release | May contain |
|---------|-------------|
| Patch | Bug and security fixes, documentation |
| Minor | New functions, options, optional callbacks, telemetry events and metadata keys; existing code keeps working |
| Major | Removing or renaming any of the above, a changed return shape, a default that changes what existing code does, a raised minimum PostgreSQL version |

## Database schema

shigoto owns its tables (`shigoto_jobs`, `shigoto_jobs_archive`,
`shigoto_batches`, `shigoto_cron`) and migrates them itself when it starts,
recording the schema version as the comment on `shigoto_jobs`. Read and write
jobs through the API, not with SQL of your own: the columns are not API.

- A migration that only adds (a table, a column, an index) can come in a
  minor. The [Upgrading](upgrading.md) guide says what it costs on a large
  table and how to build an index beforehand.
- A migration that changes or removes something an older release reads is a
  major.
- Within a major, nodes on the previous release and the new one can run side
  by side against one database, so a rolling deploy needs no downtime. A
  major says in the Upgrading guide whether that holds across it.

## Deprecation

A function, option or behaviour is deprecated in a minor release. The docs
and the changelog say so and name what replaces it, a deprecated function is
marked `-deprecated` so `xref` reports its callers, and a deprecated setting
logs a warning at boot. It is removed no earlier than the next major.

## Supported versions

| | Supported | Tested in CI |
|---|---|---|
| Erlang/OTP | The newest release | The version in `.tool-versions`, now 29.2.1 |
| PostgreSQL | 15, 16, 17, 18 | Every pull request runs the suites on all four; a release needs all of them green |
| PgBouncer | Transaction mode: 1.21 or later. Session mode: any | 1.26 in transaction mode, locally (`pgbouncer` compose profile) |

CI moves to each new OTP release when it is out, and older ones are no longer
tested. They may still work. A PostgreSQL major is dropped in a shigoto major
after it reaches its end of life, as 3.0 dropped 14. Behind PgBouncer in
transaction mode, `max_prepared_statements` must be above 0 and `notifier`
must point at PostgreSQL itself: see
[Connection Poolers](getting-started.md#connection-poolers).

Elixir applications call shigoto as an Erlang library (`:shigoto.insert/1`).
The Elixir snippets in the guides run on the Elixir release matching the
supported OTP.

## Security fixes

The latest minor release of the current major gets security fixes, released
as a new patch version with the advisory published alongside it. Older majors
and minors get none: upgrade to receive a fix. How to report a vulnerability
is in [SECURITY.md](https://github.com/Taure/shigoto/blob/main/SECURITY.md),
and what shigoto protects against in the [Security](security.md) guide.
