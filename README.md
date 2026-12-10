# SimpleDNSPlus

A Perl client for the HTTP API of [Simple DNS Plus](https://simpledns.plus/), the DNS server
for Windows. The module itself runs on any platform.

**Status: in development. The module does nothing yet and is not on CPAN.**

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

## License

This software is copyright (c) 2026 by Francisco Zarabozo.

This is free software; you can redistribute it and/or modify it under the same terms as the
Perl 5 programming language system itself. See [LICENSE](LICENSE).

Simple DNS Plus is a product of JH Software ApS, which is not involved in this module.
