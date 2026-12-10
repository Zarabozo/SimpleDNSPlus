package SimpleDNSPlus;

use 5.014;
use strict;
use warnings;

our $VERSION = '0.001';

1;

__END__

=encoding UTF-8

=head1 NAME

SimpleDNSPlus - Client for the HTTP API of the Simple DNS Plus server

=head1 VERSION

Version 0.001. This is a development version: the module does nothing yet.

=head1 DESCRIPTION

Simple DNS Plus is a DNS server for Windows. It can be managed over HTTP, through an API
that has changed with the product: the command style of versions 5.0 to 8.0 (HTTP API v. 1),
which answers in plain text and XML, and the REST and JSON style of versions 8.0 and later
(HTTP API v. 2).

This module is being written to offer one interface over both, for every server from 5.0 to
9.1: code written against one server version keeps working against the others, an operation
a server lacks is translated into what it does have where that is possible, and fails with a
clear error where it is not.

Nothing of that is in this version, which only holds the distribution's structure. What each
server version does is described in F<docs/api-by-version.md> in the repository.

=head1 SUPPORT

Report problems and ask for features at
L<https://github.com/Zarabozo/SimpleDNSPlus/issues>.

The source is at L<https://github.com/Zarabozo/SimpleDNSPlus>.

=head1 AUTHOR

Francisco Zarabozo <zarabozo@cpan.org>

=head1 COPYRIGHT AND LICENSE

This software is copyright (c) 2026 by Francisco Zarabozo.

This is free software; you can redistribute it and/or modify it under the same terms as the
Perl 5 programming language system itself.

Simple DNS Plus is a product of JH Software ApS, which is not involved in this module.

=cut
