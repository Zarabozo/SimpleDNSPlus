package Local::Live;

# The live tests send real requests to real servers, which the environment names:
#
#   SDNSPLUS_TEST_SERVERS   a "name=url" for each server, with spaces between them, as in
#                           "5.0=http://192.0.2.10:8053 9.1=http://192.0.2.11:8053"
#   SDNSPLUS_TEST_USER      the user name and the password of the HTTP API, which are the
#   SDNSPLUS_TEST_PASS      same on every server
#
# Without all three, every live test is skipped. The tests create and delete zones, all with
# names under "sdnsplus-live.test", and zone groups with names that begin with "sdnsplus-live",
# so the servers must be ones where that does no harm.

use 5.014;
use strict;
use warnings;

use Carp qw(croak);

use SimpleDNSPlus;

our $VERSION = '0.001';

my @NEEDED  = qw(SDNSPLUS_TEST_SERVERS SDNSPLUS_TEST_USER SDNSPLUS_TEST_PASS);
my $TIMEOUT = 30;

my $GROUP_NAME            = 'sdnsplus-live';
my $GROUP_BEFORE_REQUESTS = 7;

# Why the live tests cannot run here, or nothing when they can.
sub missing {
  my @unset = grep { !length($ENV{$_} // q{}) } @NEEDED;
  return @unset ? "live tests need @unset in the environment" : undef;
}

# The servers to test, each as { name => ..., url => ... }, in the order they are given.
sub servers {
  my @servers;
  for my $entry (split q{ }, $ENV{SDNSPLUS_TEST_SERVERS} // q{}) {
    my ($name, $url) = split /=/, $entry, 2;
    croak "SDNSPLUS_TEST_SERVERS has '$entry', which is not a name=url" if !length($url // q{});
    push @servers, { name => $name, url => $url };
  }
  return @servers;
}

# A client for a server, with the user name and password of the environment unless others
# are given. Any argument of SimpleDNSPlus can be given.
sub client {
  my ($class, $server, %args) = @_;
  my %credentials = (username => $ENV{SDNSPLUS_TEST_USER}, password => $ENV{SDNSPLUS_TEST_PASS});
  return SimpleDNSPlus->new(url => $server->{url}, timeout => $TIMEOUT, %credentials, %args);
}

# Which of the two APIs a server answers on: (v1 => true or false, v2 => true or false).
sub apis {
  my ($class, $dns) = @_;
  my %paths = (v1 => '/zonelist', v2 => '/v2/zones');
  return
    map { $_ => $dns->request(GET => $paths{$_}, any_status => 1)->is_success } sort keys %paths;
}

# Makes a small primary zone, in the way of the API the client is using.
sub create_zone {
  my ($class, $dns, $zone) = @_;
  my @lines = (
    '$TTL 3600', "\@\tIN\tSOA\tns1.$zone. hostmaster.$zone. ( 2026010101 7200 900 1209600 3600 )",
    "\@\tIN\tNS\tns1.$zone.", "ns1\tIN\tA\t192.0.2.1",
  );
  my $file = join q{}, map { "$_\r\n" } @lines;
  return $dns->request(POST => '/updatezone', form => { zone => $zone, data => $file })
    if $dns->api eq 'v1';
  return $dns->request(PUT => ['v2', 'zones', $zone, 'masterfile'], text => $file);
}

# Whether or not it is there.
sub remove_zone {
  my ($class, $dns, $zone) = @_;
  return $dns->request(GET => '/removezone', query => { zone => $zone }, any_status => 1)
    if $dns->api eq 'v1';
  return $dns->request(DELETE => ['v2', 'zones', $zone], any_status => 1);
}

sub suspend_zone {
  my ($class, $dns, $zone) = @_;
  return $dns->request(GET  => '/suspendzone', query => { zone => $zone }) if $dns->api eq 'v1';
  return $dns->request(POST => ['v2', 'zones', $zone, 'suspend']);
}

# The number of a zone group for the tests, which is made when it is not there. A server
# before 5.2 has no request about groups and takes any number for one.
sub zone_group {
  my ($class, $dns, $has_group_requests) = @_;
  return $GROUP_BEFORE_REQUESTS if !$has_group_requests;
  my ($existing) = grep { lc $_->{Name} eq lc $GROUP_NAME } $dns->zone_groups;
  return $existing ? $existing->{ID} : $dns->add_zone_group($GROUP_NAME);
}

# Whether or not it is there. A group that has zones is not removed, so they go first.
sub remove_zone_group {
  my ($class, $dns, $group) = @_;
  return eval { $dns->remove_zone_group($group); 1 };
}

# Starts a list of how the client authenticates each request it sends from now on: 'none',
# 'Basic' or 'Digest'. The list grows as the client is used.
sub authentication_log {
  my ($class, $dns) = @_;
  my @sent;
  $dns->user_agent->add_handler(
    request_send => sub {
      my ($scheme) = ($_[0]->header('Authorization') // 'none') =~ /\A(\w+)/;
      push @sent, $scheme;
      return;
    }
  );
  return \@sent;
}

1;
