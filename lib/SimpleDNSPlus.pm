package SimpleDNSPlus;

use 5.014;
use strict;
use warnings;

use SimpleDNSPlus::API::V1;
use SimpleDNSPlus::API::V2;
use SimpleDNSPlus::Error::Invalid;
use SimpleDNSPlus::Error::Unsupported;
use SimpleDNSPlus::Operations;
use SimpleDNSPlus::Server;
use SimpleDNSPlus::Transport;

our $VERSION = '0.001';

my %API_CLASS      = (v1 => 'SimpleDNSPlus::API::V1', v2 => 'SimpleDNSPlus::API::V2');
my %IS_ZONE_FILTER = map { $_ => 1 } qw(type group suspended account);
my %IS_ZONE_TYPE   = map { $_ => 1 } qw(primary secondary);

sub new {
  my ($class, %arguments) = @_;
  my %stated    = (api => delete $arguments{api}, version => delete $arguments{server_version});
  my $transport = SimpleDNSPlus::Transport->new(%arguments);
  my $server    = SimpleDNSPlus::Server->new(transport => $transport, %stated);
  return bless { transport => $transport, server => $server }, $class;
}

sub url            { return $_[0]{transport}->url }
sub user_agent     { return $_[0]{transport}->user_agent }
sub server_version { return $_[0]{server}->version }
sub api            { return $_[0]{server}->api }

sub request {
  my ($self, @request) = @_;
  return $self->{transport}->request(@request);
}

sub supports {
  my ($self, $operation) = @_;
  _refuse('operation', 'Which operation? They are: ' . join ', ', SimpleDNSPlus::Operations->names)
    if !defined $operation;
  _refuse('operation', "There is no operation '$operation'")
    if !SimpleDNSPlus::Operations->is_known($operation);

  my $server = $self->{server};
  my $needed = SimpleDNSPlus::Operations->needed_version($operation, $server->api);
  return 1 if !defined $needed;
  return $server->at_least($needed) ? 1 : 0;
}

sub zones {
  my ($self, %filter) = @_;
  my ($unknown) = grep { !$IS_ZONE_FILTER{$_} } sort keys %filter;
  _refuse($unknown, "Unknown argument '$unknown'") if defined $unknown;

  my ($type, $group) = @filter{qw(type group)};
  _refuse('type', "'type' must be 'primary' or 'secondary': '$type'")
    if defined $type && !$IS_ZONE_TYPE{ lc $type };
  _refuse('group', "'group' must be the number of a zone group: '$group'")
    if defined $group && $group !~ /\A\d+\z/;
  $filter{type} = lc $type if defined $type;

  return $self->_api_for('zones')->zones(%filter);
}

sub zone_groups {
  my ($self) = @_;
  return $self->_api_for('zone_groups')->zone_groups;
}

# The object that asks for an operation in the way the server understands.
sub _api_for {
  my ($self, $operation) = @_;
  my $server = $self->{server};
  if (!$self->supports($operation)) {
    SimpleDNSPlus::Error::Unsupported->throw(
      operation      => $operation,
      server_version => $server->version,
    );
  }
  if (!$self->{asker}) {
    my %parts = (transport => $self->{transport}, server => $server);
    $self->{asker} = $API_CLASS{ $server->api }->new(%parts);
  }
  return $self->{asker};
}

sub _refuse {
  my ($argument, $message) = @_;
  return SimpleDNSPlus::Error::Invalid->throw(message => $message, argument => $argument);
}

1;

__END__

=encoding UTF-8

=head1 NAME

SimpleDNSPlus - Client for the HTTP API of the Simple DNS Plus server

=head1 VERSION

Version 0.001. This is a development version: it finds out which server it is talking to,
lists its zones and zone groups, and sends any other request as it is told to.

=head1 SYNOPSIS

  use SimpleDNSPlus;

  my $dns = SimpleDNSPlus->new(
    url      => 'http://dns.example.net:8053',
    username => 'admin',
    password => 'secret',
  );

  say 'Simple DNS Plus ', $dns->server_version;

  # The same on every version of the server, from 5.0 to 9.1
  for my $zone ($dns->zones(type => 'primary')) {
    say $zone->{Name}, $zone->{Suspended} ? ' (suspended)' : q{};
  }

  # What a version does not have can be asked about first
  my @groups = $dns->supports('zone_groups') ? $dns->zone_groups : ();

  # Anything else in the HTTP API, as its documentation writes it
  my $statistics = $dns->request(GET => '/v2/statistics')->json;

=head1 DESCRIPTION

Simple DNS Plus is a DNS server for Windows. It can be managed over HTTP, through an API
that has changed with the product: the command style of versions 5.0 to 8.0 (HTTP API v. 1),
which answers in plain text and XML, and the REST and JSON style of versions 8.0 and later
(HTTP API v. 2).

This module offers one interface over both, for every server from 5.0 to 9.1: code written
against one server version keeps working against the others, an operation a server lacks is
translated into what it does have where that is possible, and fails with a clear error
where it is not.

=head2 One vocabulary

The operations, their arguments and what they return are those of the HTTP API v. 2, the
current one, with its own names: a zone is C<< { Name => 'example.com', Type => 'primary' } >>
because that is what C<GET /zones> answers. Whoever knows that API knows what to expect
here, and what the server's documentation says applies as it is. On a server that only has
the API v. 1, the module asks in that API's way and describes the answer in the same
terms.

A value that is true or false in the API is C<1> or C<0> here.

=head2 Which server it is

The module asks the server once, when it first needs to know, and remembers: one request,
C<GET /v2/statistics>, which every version answers with its product version and only those
with the API v. 2 know. From then on it uses the API v. 2 where the server has it and the
API v. 1 where it does not. See L</server_version> and L</api>, and the arguments of L</new>
that state either one in advance.

A server before 8.0 answers that request with C<404 Not Found>, because it has no API
v. 2. That is the answer the module expects from it, and nothing is wrong when the server's
log shows it. With C<server_version> given to L</new> the request is never made.

The version is in the C<Server> header of the answer. Where something between the module
and the server has replaced that header, there is a second way to find out: see
L</BEHIND A REVERSE PROXY>.

Most of the operations are still to come. What each server version does is described in
F<docs/api-by-version.md> in the repository.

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

=item server_version

The version of the server, such as C<8.0> or C<6.0.120.0>, when the module should go by
that and not ask. It is the sure way when something between the module and the server, a
reverse proxy for one, replaces the C<Server> header of the answers, which is where the
version is: see L</BEHIND A REVERSE PROXY>.

=item api

C<v1> or C<v2>, to use that API whatever the server has. Without it the API v. 2 is used on
every server that has it.

=back

Dies with a L<SimpleDNSPlus::Error::Invalid> when an argument is missing, wrong or unknown.

An C<https> address needs L<LWP::Protocol::https> installed.

=head2 server_version

  my $version = $dns->server_version;    # 8.0.110.0

The version of Simple DNS Plus on the server, as the server writes it: four numbers up to
8.0, three in 9.1. With C<server_version> given to L</new>, it is that one.

It is C<undef> when the server does not say, which can only happen where something has
replaced the C<Server> header of its answers. L</BEHIND A REVERSE PROXY> describes what the
module does then.

=head2 api

  my $api = $dns->api;    # v2

Which HTTP API the module is using with this server, C<v1> or C<v2>.

=head2 supports

  if ($dns->supports('zone_groups')) { ... }

True when the server has the operation, which is the name of one of the methods under
L</OPERATIONS>. A method whose operation the server lacks dies with a
L<SimpleDNSPlus::Error::Unsupported>; asking first avoids that.

Dies with a L<SimpleDNSPlus::Error::Invalid> for a name that is not an operation.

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

=head1 OPERATIONS

What can be asked of the server. Each of these works the same on every version that has
it. They die with a L<SimpleDNSPlus::Error::Unsupported> on a version that does not, with a
L<SimpleDNSPlus::Error::Invalid> for arguments that cannot be right, before anything is
sent, and with the errors of L</request> when the server cannot be reached or refuses.

=head2 zones

  my @zones = $dns->zones;
  my @zones = $dns->zones(type => 'secondary', group => 5, suspended => 0);

The zones of the server, each as a hash reference:

  { Name => 'example.com', Type => 'primary', Suspended => 0 }

C<Name>, C<Type> (C<primary> or C<secondary>) and C<Suspended> (C<1> or C<0>) are always
there. The rest is what the server's own list says about a zone, which depends on its API:
through v. 2, C<IDN> for a zone whose name has characters outside ASCII (C<Name> is then
its C<xn--> form); through v. 1, C<Group>, the number of its zone group or C<0>, and
C<PrimaryIP> for a secondary zone.

Without arguments it is every zone. Each argument given leaves only the zones that match:

=over

=item type

C<primary> or C<secondary>.

=item group

The number of a zone group, or C<0> for the zones in none.

=item suspended

True for the suspended zones only, false for the others only.

=item account

The zones of an account. Only through the API v. 2: on an earlier server it is a
L<SimpleDNSPlus::Error::Unsupported>.

=back

Every version has this operation. Versions before 5.2 cannot suspend a zone, so none is.

=head2 zone_groups

  my @groups = $dns->zone_groups;

The zone groups of the server, each as a hash reference:

  { ID => 5, Name => 'Customers' }

Simple DNS Plus 5.2 and later. Version 5.3 writes the names in lower case.

=head1 ERRORS

Every error is an object of L<SimpleDNSPlus::Error> or of one of its subclasses, thrown
with C<die>. Uncaught, it reads as a normal Perl error, at the line of your code that made
the call.

=head1 BEHIND A REVERSE PROXY

=head2 The version of the server

A server says its version in the C<Server> header of its answers, and that is where the
module reads it. Some proxies hand that header on, as Apache does. Others replace it with
their own, as nginx does unless its configuration has C<proxy_pass_header Server;>.

When the header does not say, the module asks once for the server's configuration,
C<GET /getconfig>, which says the version on 5.2 to 8.0. Some servers say it in neither
place:

=over

=item A server with the API v. 2: 9.1, and 8.0 with its API v. 1 switched off

L</server_version> is C<undef>. The module knows it is 8.0 at least, which is enough for
everything those servers have in common. An operation that needs to know more dies with a
L<SimpleDNSPlus::Error::Unsupported> that says to state C<server_version>.

=item A server with neither the API v. 2 nor that configuration

That is how 5.0 answers, and the module takes the server for 5.0: what came with later
versions is a L<SimpleDNSPlus::Error::Unsupported>. L</server_version> stays C<undef>,
because it was not read anywhere. The first time the module goes by that assumption it
warns, once for each object, and recommends stating C<server_version>.

=back

With C<server_version> given to L</new>, none of this is asked or assumed.

=head2 Versions 5.0 and 5.2 authenticate the connection, not each request

This is how those two versions of Simple DNS Plus behave with any client. It is not
something this module does, and nothing in it can change it. It is written here because
whoever puts such a server behind a proxy needs to know.

Simple DNS Plus 5.0 and 5.2 check the user name and the password of a request, and once
one request on a connection had the right ones, they answer every later request on that
connection: without credentials, or with wrong ones. Versions 5.3 to 9.1 check every
request.

Straight between a client and the server that changes nothing, since the connection is the
client's own. Behind a reverse proxy it does. A proxy that keeps its connections to the
server open, and uses them again for whoever asks next, hands an authenticated connection
to other clients. Apache does that unless told otherwise. With it in front of a 5.0 and of
a 5.2, after a single authenticated request everybody was answered, with no password at
all.

If you run one of those versions behind a proxy, do one of these:

=over

=item *

Have the proxy open a new connection to the server for each request. On Apache that is
C<disablereuse=On> on the C<ProxyPass> line, which was tried and closes it.

=item *

Have the proxy itself decide who may reach the API.

=item *

Move to a later version of Simple DNS Plus.

=back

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
