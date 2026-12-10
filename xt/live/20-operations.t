use 5.014;
use warnings;

use lib 'xt/lib';

use Local::Live;
use Test::More;

# Finding out what a real server is, and the first operations, which must read the same on
# every one of them.

my $reason = Local::Live->missing;
plan skip_all => $reason if $reason;

my $ZONE              = 'operations.sdnsplus-live.test';
my $FIRST_WITH_V2     = 8;
my $FIRST_WITH_GROUPS = 5.2;

sub error_of {
  my ($code) = @_;
  my $error = eval { $code->(); 1 } ? undef : $@;
  return $error;
}

sub listed {
  my (@zones) = @_;
  my ($zone)  = grep { $_->{Name} eq $ZONE } @zones;
  return $zone;
}

# What both APIs say of a zone.
sub common {
  my ($zone) = @_;
  return { map { $_ => $zone->{$_} } qw(Name Type Suspended) };
}

sub knows_what_it_is {
  my ($server, $dns) = @_;
  my $sent    = Local::Live->authentication_log($dns);
  my $version = $dns->server_version;
  like($version, qr/\A\d+[.]\d+[.]\d+/, "the version: $version");
  my ($number) = $version =~ /\A(\d+[.]\d+)/;
  is($number, $server->{name}, 'is the one the server was named after')
    if $server->{name} =~ /\A\d+[.]\d+\z/;
  is($dns->api, $number >= $FIRST_WITH_V2 ? 'v2' : 'v1', 'the API: ' . $dns->api);

  my $asked = scalar @{$sent};
  $dns->server_version;
  $dns->api;
  is(scalar @{$sent}, $asked, 'asking again sends nothing');
  return $number;
}

# The same server as it looks behind a proxy that replaces the Server header: the answers are
# its own, with that header changed as they arrive.
sub knows_it_without_the_header {
  my ($server, $version) = @_;
  my $dns = Local::Live->client($server);
  $dns->user_agent->add_handler(
    response_done => sub { $_[0]->header(Server => 'nginx/1.27.0'); return });
  my $has_configuration = $dns->request(GET => '/getconfig', any_status => 1)->is_success;

  my @warnings;
  local $SIG{__WARN__} = sub { push @warnings, @_ };
  if ($has_configuration) {
    is($dns->server_version, $version, 'without the header, the configuration says the version');
    is(scalar @warnings,     0,        'and nothing is assumed');
    return;
  }
  is($dns->server_version, undef, 'without the header, and with no configuration, nothing does');
  if ($dns->api eq 'v2') {
    ok($dns->supports('zone_groups'), 'which changes nothing with the API v. 2');
    is(scalar @warnings, 0, 'and nothing is assumed');
    return;
  }
  is($dns->supports('zone_groups'), 0, 'it is taken for 5.0');
  like($warnings[0], qr/it is taken for 5[.]0/, 'with a warning');
  return;
}

sub lists_a_zone {
  my ($dns, $can_suspend) = @_;
  my $expected = { Name => $ZONE, Type => 'primary', Suspended => 0 };
  is_deeply(common(listed($dns->zones)), $expected, 'a new zone is in the list');
  ok(listed($dns->zones(type       => 'primary')),   'and among the primary zones');
  ok(!listed($dns->zones(type      => 'secondary')), 'not among the secondary ones');
  ok(listed($dns->zones(group      => 0)),           'among those in no group');
  ok(listed($dns->zones(suspended  => 0)),           'among those not suspended');
  ok(!listed($dns->zones(suspended => 1)),           'not among the suspended ones');
  return if !$can_suspend;

  Local::Live->suspend_zone($dns, $ZONE);
  is(listed($dns->zones)->{Suspended}, 1, 'suspended, it says so');
  ok(listed($dns->zones(suspended  => 1)), 'and is among the suspended ones');
  ok(!listed($dns->zones(suspended => 0)), 'not among the others');
  return;
}

# On a server with both APIs, the list must not depend on the one it came through.
sub reads_the_same_through_v1 {
  my ($server, $dns) = @_;
  my $by_v1 = Local::Live->client($server, api => 'v1');
  if (!$by_v1->request(GET => '/zonelist', any_status => 1)->is_success) {
    note('the API v. 1 is switched off here');
    return;
  }
  my @v2 = map { common($_) } sort { $a->{Name} cmp $b->{Name} } $dns->zones;
  my @v1 = map { common($_) } sort { $a->{Name} cmp $b->{Name} } $by_v1->zones;
  is_deeply(\@v1,                  \@v2, 'the same zones, types and states through the API v. 1');
  is_deeply([$by_v1->zone_groups], [$dns->zone_groups], 'and the same zone groups');
  return;
}

sub lists_zone_groups {
  my ($dns, $has_groups) = @_;
  is(
    $dns->supports('zone_groups'),
    $has_groups ? 1 : 0,
    'supports zone_groups: ' . ($has_groups ? 'yes' : 'no')
  );
  if (!$has_groups) {
    isa_ok(
      error_of(sub { $dns->zone_groups }),
      'SimpleDNSPlus::Error::Unsupported',
      'asking anyway'
    );
    return;
  }
  my @groups = $dns->zone_groups;
  my @odd    = grep { $_->{ID} !~ /\A\d+\z/ || !length $_->{Name} } @groups;
  is(scalar @odd, 0, scalar(@groups) . ' zone groups, each with a number and a name');
  return;
}

sub check_server {
  my ($server)   = @_;
  my $dns        = Local::Live->client($server);
  my $number     = knows_what_it_is($server, $dns);
  my $has_groups = $number >= $FIRST_WITH_GROUPS;
  knows_it_without_the_header($server, $dns->server_version);

  Local::Live->remove_zone($dns, $ZONE);
  Local::Live->create_zone($dns, $ZONE);
  my $error = error_of(
    sub {
      lists_a_zone($dns, $has_groups);
      reads_the_same_through_v1($server, $dns) if $dns->api eq 'v2';
    }
  );
  Local::Live->remove_zone($dns, $ZONE);
  is($error, undef, 'nothing failed on the way');
  ok(!listed($dns->zones), 'removed, the zone is gone from the list');

  lists_zone_groups($dns, $has_groups);
  return;
}

for my $server (Local::Live->servers) {
  subtest "server $server->{name}" => sub { check_server($server) };
}

done_testing;
