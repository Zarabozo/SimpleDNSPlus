use 5.014;
use warnings;

use lib 'xt/lib';

use Local::Live;
use Test::More;

# Making, changing and removing zones on real servers, through each API a server has. What
# a zone ends up as must not depend on the version or on the API.

my $reason = Local::Live->missing;
plan skip_all => $reason if $reason;

my $ZONE              = 'zones.sdnsplus-live.test';
my $SECONDARY_ZONE    = 'zones-secondary.sdnsplus-live.test';
my $UNKNOWN           = 'zones-none.sdnsplus-live.test';
my $PRIMARY_IP        = '192.0.2.200';
my $OTHER_IP          = '192.0.2.201';
my $NO_SUCH_GROUP     = 99_999;
my $FIRST_WITH_STATUS = 5.2;

sub error_of {
  my ($code) = @_;
  my $error = eval { $code->(); 1 } ? undef : $@;
  return $error;
}

sub is_not_found {
  my ($code, $what) = @_;
  my $error = error_of($code);
  ok(ref $error && $error->isa('SimpleDNSPlus::Error::HTTP') && $error->status == 404, $what)
    or diag(defined $error ? "it died with: $error" : 'it did not die');
  return;
}

# Whether or not they are there.
sub remove_zones {
  my ($dns) = @_;
  error_of(sub { $dns->delete_zone($_) }) for $ZONE, $SECONDARY_ZONE, $UNKNOWN;
  return;
}

# The records of a zone without its serial number and its layout, which is all that may
# differ between two servers.
sub records_of {
  my ($dns, $zone) = @_;
  my $text =
      $dns->api eq 'v1'
    ? $dns->request(GET => '/getzone', query => { zone => $zone })->text
    : $dns->request(GET => ['v2', 'zones', $zone, 'masterfile'])->text;
  return $text;
}

sub makes_a_primary_zone {
  my ($dns, $is_recent) = @_;
  is_not_found(sub { $dns->zone($ZONE) }, 'before it is made, a zone is not found');
  is($dns->create_zone($ZONE), undef, 'a primary zone is made');
  is_deeply(
    $dns->zone($ZONE),
    { Type => 'Primary', Group => 0, Suspended => 0 },
    'with the settings of a new zone'
  );
  like($dns->zone_state($ZONE)->{Serial}, qr/\A\d{8}01\z/, 'and a serial number of the day')
    if $is_recent;
  my $records = records_of($dns, $ZONE);
  like($records, qr/\bnobody[.]invalid[.]/, 'its SOA record is the one of a new zone');
  like($records, qr/\b10800\b.*\b3600\b.*\b1209600\b.*\b3600\b/s, 'with its numbers');
  ok(scalar(grep { $_->{Name} eq $ZONE && $_->{Type} eq 'primary' } $dns->zones),
    'it is in the list');

  my $error =
    error_of(sub { $dns->create_zone($ZONE, Type => 'Secondary', PrimaryIP => $PRIMARY_IP) });
  isa_ok($error, 'SimpleDNSPlus::Error::Invalid', 'making it again');
  is_deeply(
    $dns->zone($ZONE),
    { Type => 'Primary', Group => 0, Suspended => 0 },
    'leaves it as it was'
  );
  is(records_of($dns, $ZONE), $records, 'with its records');
  return;
}

sub changes_its_settings {
  my ($dns, $group, $is_recent) = @_;
  my $records  = records_of($dns, $ZONE);
  my %settings = (Type => 'Primary', Group => $group, Suspended => 0);
  $dns->update_zone($ZONE, Group => $group);
  is_deeply($dns->zone($ZONE), \%settings, 'a zone is put in a group');
  is(records_of($dns, $ZONE), $records, 'and keeps its records and its serial number');

  if ($is_recent) {
    $dns->update_zone($ZONE, Suspended => 1);
    is_deeply(
      $dns->zone($ZONE),
      { %settings, Suspended => 1 },
      'suspended by its settings, it stays in the group'
    );
    $dns->update_zone($ZONE, Group => 0);
    is_deeply(
      $dns->zone($ZONE),
      { %settings, Group => 0, Suspended => 1 },
      'out of the group, it stays suspended'
    );
    $dns->update_zone($ZONE, Group => $group, Suspended => 0);
    is_deeply($dns->zone($ZONE), \%settings, 'two settings at once');
  }
  $dns->update_zone($ZONE, Group => 0);
  is_deeply($dns->zone($ZONE), { %settings, Group => 0 }, 'it is taken out of the group');
  is(records_of($dns, $ZONE), $records, 'with the records it always had');

  isa_ok(
    error_of(sub { $dns->update_zone($ZONE, PrimaryIP => $OTHER_IP) }),
    'SimpleDNSPlus::Error::Invalid',
    'an address for a primary zone'
  );
  isa_ok(
    error_of(sub { $dns->update_zone($ZONE, Type => 'Secondary', PrimaryIP => $OTHER_IP) }),
    'SimpleDNSPlus::Error::Invalid',
    'another type for it'
  );
  is_deeply($dns->zone($ZONE), { %settings, Group => 0 }, 'neither changed it');
  return;
}

sub handles_a_secondary_zone {
  my ($dns, $group, $is_recent) = @_;
  my %settings = (Type => 'Secondary', Group => $group, Suspended => 0, PrimaryIP => $PRIMARY_IP);
  $dns->create_zone(
    $SECONDARY_ZONE,
    Type      => 'Secondary',
    PrimaryIP => $PRIMARY_IP,
    Group     => $group
  );
  is_deeply($dns->zone($SECONDARY_ZONE), \%settings, 'a secondary zone is made in a group');
  $dns->update_zone($SECONDARY_ZONE, PrimaryIP => $OTHER_IP);
  is_deeply(
    $dns->zone($SECONDARY_ZONE),
    { %settings, PrimaryIP => $OTHER_IP },
    'another address leaves it in the group'
  );
  return if !$is_recent;

  my $state = $dns->zone_state($SECONDARY_ZONE);
  is($state->{Serial}, undef, 'it has no serial number before it is transferred');
  is_deeply(
    [sort keys %{$state}],
    [qw(Expired LastRefresh NextRefresh Serial)],
    'and its state has its transfers'
  );
  $dns->update_zone($SECONDARY_ZONE, Suspended => 1);
  $dns->update_zone($SECONDARY_ZONE, Group     => 0);
  is_deeply(
    $dns->zone($SECONDARY_ZONE),
    { %settings, PrimaryIP => $OTHER_IP, Group => 0, Suspended => 1 },
    'suspended and then taken out of the group, it stays suspended'
  );
  return;
}

sub suspends_and_resumes {
  my ($dns) = @_;
  is($dns->suspend_zone($ZONE),      undef, 'a zone is suspended');
  is($dns->suspend_zone($ZONE),      undef, 'and again, which is not an error');
  is($dns->zone($ZONE)->{Suspended}, 1,     'it is suspended');
  ok(scalar(grep { $_->{Name} eq $ZONE } $dns->zones(suspended => 1)),
    'and among the suspended ones');
  is($dns->resume_zone($ZONE),       undef, 'it is resumed');
  is($dns->resume_zone($ZONE),       undef, 'and again, which is not an error');
  is($dns->zone($ZONE)->{Suspended}, 0,     'it is resumed');
  is_not_found(sub { $dns->suspend_zone($UNKNOWN) }, 'a zone that is not there is not suspended');
  return;
}

sub refuses_a_group_that_is_not_there {
  my ($dns) = @_;
  my $error = error_of(sub { $dns->create_zone($UNKNOWN, Group => $NO_SUCH_GROUP) });
  my $class = $dns->api eq 'v1' ? 'SimpleDNSPlus::Error::Invalid' : 'SimpleDNSPlus::Error::HTTP';
  isa_ok($error, $class, 'a new zone for a group that is not there');
  is_not_found(sub { $dns->zone($UNKNOWN) }, 'which is not made');
  $error = error_of(sub { $dns->update_zone($ZONE, Group => $NO_SUCH_GROUP) });
  isa_ok($error, $class, 'an existing zone for that group');
  is($dns->zone($ZONE)->{Group}, 0, 'which stays where it was');
  return;
}

sub removes_zones {
  my ($dns) = @_;
  is($dns->delete_zone($ZONE), undef, 'a zone is deleted');
  is_not_found(sub { $dns->zone($ZONE) },        'it is gone');
  is_not_found(sub { $dns->delete_zone($ZONE) }, 'and cannot be deleted again');
  is($dns->delete_zone($SECONDARY_ZONE), undef, 'a secondary zone is deleted');
  is(scalar(grep { $_->{Name} =~ /\Azones.*[.]sdnsplus-live[.]test\z/ } $dns->zones),
    0, 'none is left in the list');
  return;
}

sub check_api {
  my ($server, $api) = @_;
  my $dns       = Local::Live->client($server, api => $api);
  my ($number)  = $dns->server_version =~ /\A(\d+[.]\d+)/;
  my $is_recent = $number >= $FIRST_WITH_STATUS;
  remove_zones($dns);
  my $group = Local::Live->zone_group($dns, $is_recent);

  my $error = error_of(
    sub {
      makes_a_primary_zone($dns, $is_recent);
      changes_its_settings($dns, $group, $is_recent);
      handles_a_secondary_zone($dns, $group, $is_recent);
      suspends_and_resumes($dns)              if $is_recent;
      refuses_a_group_that_is_not_there($dns) if $is_recent;
      removes_zones($dns);
    }
  );
  remove_zones($dns);
  Local::Live->remove_zone_group($dns, $group) if $is_recent;
  is($error, undef, 'nothing failed on the way');
  return;
}

for my $server (Local::Live->servers) {
  my %has = Local::Live->apis(Local::Live->client($server));
  for my $api (grep { $has{$_} } sort keys %has) {
    subtest "server $server->{name}, through the API $api" => sub { check_api($server, $api) };
  }
}

done_testing;
