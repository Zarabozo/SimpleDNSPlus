package Local::Live;

# The live tests send real requests to real servers, which the environment names:
#
#   SDNSPLUS_TEST_SERVERS   a "name=url" for each server, with spaces between them, as in
#                           "5.0=http://192.0.2.10:8053 9.1=http://192.0.2.11:8053"
#   SDNSPLUS_TEST_USER      the user name and the password of the HTTP API, which are the
#   SDNSPLUS_TEST_PASS      same on every server
#
# Without all three, every live test is skipped. The tests create and delete zones, all with
# names under "sdnsplus-live.test", so the servers must be ones where that does no harm.

use 5.014;
use strict;
use warnings;

use Carp qw(croak);

use SimpleDNSPlus;

our $VERSION = '0.001';

my @NEEDED  = qw(SDNSPLUS_TEST_SERVERS SDNSPLUS_TEST_USER SDNSPLUS_TEST_PASS);
my $TIMEOUT = 30;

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
