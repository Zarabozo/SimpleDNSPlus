package SimpleDNSPlus::Server;

use 5.014;
use strict;
use warnings;

use SimpleDNSPlus::Error::Invalid;
use SimpleDNSPlus::Error::Unsupported;

our $VERSION = '0.001';

my $FIRST_WITH_V2 = '8.0';
my $NOT_FOUND     = 404;
my %IS_API        = (v1 => 1, v2 => 1);

# Every version answers this with its product version in the Server header, whatever the
# status, and only the versions with the API v. 2 have what it asks for. One request says
# both things the module needs to know. See "Telling the versions apart" in
# docs/api-by-version.md.
my $PROBE_PATH = '/v2/statistics';

sub new {
  my ($class, %args)    = @_;
  my ($api,   $version) = @args{qw(api version)};
  _refuse('api',            "'api' must be 'v1' or 'v2': '$api'") if defined $api && !$IS_API{$api};
  _refuse('server_version', "'server_version' must be a version such as 8.0: '$version'")
    if defined $version && $version !~ /\A\d+(?:[.]\d+)+\z/;
  return bless { transport => $args{transport}, api => $api, stated_version => $version }, $class;
}

sub version {
  my ($self) = @_;
  return $self->{stated_version} // $self->_probe->{version};
}

sub api {
  my ($self) = @_;
  if (!defined $self->{api}) {
    my $has_v2 =
      defined $self->{stated_version} ? $self->at_least($FIRST_WITH_V2) : $self->_probe->{has_v2};
    $self->{api} = $has_v2 ? 'v2' : 'v1';
  }
  return $self->{api};
}

sub at_least {
  my ($self, $wanted) = @_;
  my $version = $self->version;
  $self->_refuse_unknown_version if !defined $version;
  return _compared($version, $wanted) >= 0;
}

# Asked once, and only when something is needed that was not stated.
sub _probe {
  my ($self) = @_;
  return $self->{probe} if $self->{probe};
  my $transport = $self->{transport};
  my $response  = $transport->request(GET => $PROBE_PATH, any_status => 1);
  $transport->throw_for($response) if !$response->is_success && $response->status != $NOT_FOUND;

  my $software = $response->header('Server') // q{};
  my ($version) = $software =~ m{\bSimple-DNS-Plus/(\d+(?:[.]\d+)+)};
  return $self->{probe} = { has_v2 => $response->is_success, version => $version };
}

# -1, 0 or 1, comparing number by number. A version with fewer numbers is not older for
# that: 8.0 is the same as 8.0.110.0 as far as it goes.
sub _compared {
  my ($version, $other) = @_;
  my @ours   = split /[.]/, $version;
  my @theirs = split /[.]/, $other;
  for my $index (0 .. $#theirs) {
    my $difference = ($ours[$index] // 0) <=> $theirs[$index];
    return $difference if $difference;
  }
  return 0;
}

sub _refuse_unknown_version {
  my ($self) = @_;
  my $url = $self->{transport}->url;
  return SimpleDNSPlus::Error::Unsupported->throw(message =>
        "The answers from $url do not say which version of Simple DNS Plus it is, as they do"
      . q{ unless something in between removes the 'Server' header: say it with 'server_version'});
}

sub _refuse {
  my ($argument, $message) = @_;
  return SimpleDNSPlus::Error::Invalid->throw(message => $message, argument => $argument);
}

1;

__END__

=encoding UTF-8

=head1 NAME

SimpleDNSPlus::Server - What is known about the server: its version and its API

=head1 SYNOPSIS

  my $server = SimpleDNSPlus::Server->new(transport => $transport);

  say $server->version;    # 8.0.110.0
  say $server->api;        # v2
  say 'has zone groups' if $server->at_least('5.2');

=head1 DESCRIPTION

Simple DNS Plus has had two HTTP APIs, and what each can do has changed from version to
version. This object finds out which server L<SimpleDNSPlus> is talking to, so that the
rest of the module can choose how to ask for something. It is used by L<SimpleDNSPlus>
itself, which has methods for what it knows: L<SimpleDNSPlus/version> and
L<SimpleDNSPlus/api>.

Nothing is asked of the server until something has to be known, and then it is one request,
C<GET /v2/statistics>, made once. Every version answers it with its product version in the
C<Server> header, and only the versions that have the API v. 2 know what it asks for.
Whatever was stated in L</new> is not asked.

=head1 METHODS

=head2 new

  my $server = SimpleDNSPlus::Server->new(transport => $transport, %stated);

=over

=item transport

The L<SimpleDNSPlus::Transport> that reaches the server.

=item api

C<v1> or C<v2>, to use that API whatever the server has.

=item version

The version of the server, such as C<8.0> or C<8.0.110.0>, to go by that one. With it
nothing is ever asked: the API is v. 2 from 8.0 on, unless C<api> says otherwise.

=back

Dies with a L<SimpleDNSPlus::Error::Invalid> if C<api> or C<version> is not one of those.

=head2 version

The version of the server as it writes it, C<8.0.110.0> or C<9.1.117>, or the one that was
stated. It is C<undef> when the server's answers do not say, which happens when a proxy
stands in between and puts its own C<Server> header on them.

=head2 api

C<v1> or C<v2>: the API to use. It is v. 2 on a server that has it, which is every one from
8.0 on, whether or not its compatibility with v. 1 is switched on.

=head2 at_least

  if ($server->at_least('5.2')) { ... }

True when the server's version is that one or a later one. Only the numbers given are
compared: C<8.0.110.0> is at least C<8.0>.

Dies with a L<SimpleDNSPlus::Error::Unsupported> when the version is not known.

=head1 SEE ALSO

L<SimpleDNSPlus>, where the author, copyright and license of this distribution are stated.

=cut
