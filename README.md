# SimpleDNSPlus

A Perl client for the HTTP API of [Simple DNS Plus](https://simpledns.plus/), the DNS server
for Windows. The module itself runs on any platform.

**Status: in development, and not on CPAN yet. The operations are written and tested against
every server version; the documentation for users and the first release are what is left.**

## What it will do

Simple DNS Plus has had two HTTP APIs: the command style of versions 5.0 to 8.0 (v. 1, plain
text and XML) and the REST style of versions 8.0 and later (v. 2, JSON). This module is being
written to give one interface over both, for every server from 5.0 to 9.1:

- simple to use and to remember;
- unsurprising to someone who knows the HTTP API;
- the same code works against every server version: an operation a server lacks is
  translated into what it has where that is possible, and fails with a clear error where it
  is not.

[docs/api-by-version.md](https://github.com/Zarabozo/SimpleDNSPlus/blob/main/docs/api-by-version.md)
describes what each server version really does. It was written from answers recorded from one
installation of each version, which are in `t/fixtures/capture/`.

## Requirements

Perl 5.14 or later.

## Development

```
perl Makefile.PL
make test
```

The author tests need Perl::Tidy (the release named in `Makefile.PL`), Perl::Critic,
Test::Pod and Test::Pod::Coverage:

```
prove -lr xt/author
```

`xt/dist` measures the Kwalitee of a built distribution and needs Module::CPANTS::Analyse; it
skips when there is no tarball in the directory.

### Coverage

`tools/coverage.pl` needs Devel::Cover. It prints how much of each module the tests in `t`
run, and fails when the statements, branches, conditions or subroutines that were run are
less than `--min`, or when no test loads a module:

```
perl tools/coverage.pl --min 100
```

### Tests without a server

The tests in `t` never open a connection. `t/fixtures/capture` holds what real servers of
every supported version answered to some two thousand requests, recorded by
`tools/capture.pl`, and `t/lib/Local/Replay.pm` gives a test a client that gets those answers
back.

The `module-*` recordings are of the module itself: `tools/capture.pl --only module` has it
carry out its operations on each server and keeps every request it sends with the answer it
gets, so those tests run on exactly what the module asks. `--only module-zone-files` records
one area alone.

### Tests against real servers

`xt/live` sends real requests, and is skipped unless the environment says where to:

| Variable | Value |
|---|---|
| `SDNSPLUS_TEST_SERVERS` | A `name=url` for each server, with spaces between them: `5.0=http://192.0.2.10:8053 9.1=http://192.0.2.11:8053` |
| `SDNSPLUS_TEST_USER` | The user name of the HTTP API, the same on every server |
| `SDNSPLUS_TEST_PASS` | Its password |
| `SDNSPLUS_TEST_SWITCH_AUTH` | Optional. When true, the servers from 6.0 on are switched to Digest authentication and back to Basic |

```
prove -lr xt/live
```

These tests create and delete zones under `sdnsplus-live.test` and a zone group called
`sdnsplus-live`, so run them only against servers where that does no harm.

## License

This software is copyright (c) 2026 by Francisco Zarabozo.

This is free software; you can redistribute it and/or modify it under the same terms as the
Perl 5 programming language system itself. See [LICENSE](LICENSE).

Simple DNS Plus is a product of JH Software ApS, which is not involved in this module.
