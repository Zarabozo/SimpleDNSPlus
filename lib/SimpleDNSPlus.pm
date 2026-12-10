package SimpleDNSPlus;

use 5.014;
use strict;
use warnings;

use SimpleDNSPlus::Transport;

our $VERSION = '0.001';

sub new {
  my ($class, %arguments) = @_;
  return bless { transport => SimpleDNSPlus::Transport->new(%arguments) }, $class;
}

sub url        { return $_[0]{transport}->url }
sub user_agent { return $_[0]{transport}->user_agent }

sub request {
  my ($self, @request) = @_;
  return $self->{transport}->request(@request);
}

1;

__END__

=encoding UTF-8

=head1 NAME

SimpleDNSPlus - Client for the HTTP API of the Simple DNS Plus server

=head1 VERSION

Version 0.001. This is a development version: it can send raw requests to a server and
nothing else yet.

=head1 SYNOPSIS

  use SimpleDNSPlus;

  my $dns = SimpleDNSPlus->new(
    url      => 'http://dns.example.net:8053',
    username => 'admin',
    password => 'secret',
  );

  # HTTP API v. 1
  my $names = $dns->request(GET => '/zonelist')->text;

  # HTTP API v. 2
  my $zones = $dns->request(GET => '/v2/zones')->json;

=head1 DESCRIPTION

Simple DNS Plus is a DNS server for Windows. It can be managed over HTTP, through an API
that has changed with the product: the command style of versions 5.0 to 8.0 (HTTP API v. 1),
which answers in plain text and XML, and the REST and JSON style of versions 8.0 and later
(HTTP API v. 2).

This module is being written to offer one interface over both, for every server from 5.0 to
9.1: code written against one server version keeps working against the others, an operation
a server lacks is translated into what it does have where that is possible, and fails with a
clear error where it is not.

Most of that is still to come. This version connects to a server and sends it the requests
it is told to, which is the part everything else will be built on. What each server version
does is described in F<docs/api-by-version.md> in the repository.

=head1 METHODS

=head2 new

  my $dns = SimpleDNSPlus->new(%arguments);

Builds the client. Nothing is sent to the server until something is asked of it.

=over

=item url

Where the HTTP API of the server is, as set in its options under "URL prefix":
C<http://dns.example.net:8053>, or with C<https>, or with a path after the host when the
server is set up under one. Required.

=item username, password

The user ID and password set in the server's HTTP API options. Both Basic and Digest
authentication work, with nothing to choose here: the server says which one it wants. Leave
them out for a server set to no authentication.

=item timeout

How many seconds to wait for an answer. 60 when not given.

=back

Dies with a L<SimpleDNSPlus::Error::Invalid> when an argument is missing, wrong or unknown.

An C<https> address needs L<LWP::Protocol::https> installed.

=head2 request

  my $response = $dns->request($method, $path, %options);

  my $response = $dns->request(GET => '/zonelist', query => { listtype => 'xml' });
  my $response = $dns->request(PUT => ['v2', 'zones', $zone], json => { Type => 'Primary' });

Sends one request exactly as it is given and returns the L<SimpleDNSPlus::Response>. This
is the way to reach anything in the HTTP API that this module has no method for. The path
is the one the server's own documentation gives; on a server that has both APIs, the paths
of v. 2 start with C</v2>.

The path, the options (C<query>, C<form>, C<json>, C<text>, C<any_status>) and the errors
are described in L<SimpleDNSPlus::Transport/request>.

=head2 url

The address given to L</new>.

=head2 user_agent

The L<SimpleDNSPlus::UserAgent> that sends the requests. It is an L<LWP::UserAgent>, and
its methods set up what L</new> has no argument for:

  $dns->user_agent->ssl_opts(SSL_ca_file => 'our-ca.pem');

=head1 ERRORS

Every error is an object of L<SimpleDNSPlus::Error> or of one of its subclasses, thrown
with C<die>. Uncaught, it reads as a normal Perl error, at the line of your code that made
the call.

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
