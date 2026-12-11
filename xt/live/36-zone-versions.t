use 5.014;
use warnings;

use lib 'xt/lib';

use Local::Live;
use Test::More;

# The versions of a zone that real servers store, through each API a server has. A server
# before 6.0 stores none, and is checked for saying so without being asked.

my $reason = Local::Live->missing;
plan skip_all => $reason if $reason;

my $ZONE         = 'versions.sdnsplus-live.test';
my $UNKNOWN      = 'versions-none.sdnsplus-live.test';
my $FIRST_SERIAL = 2_026_010_101;
my $NO_SERIAL    = 1;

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

sub names_of {
  my (@records) = @_;
  return [sort map { "$_->{Name} $_->{Type}" } @records];
}

sub stores_versions {
  my ($dns) = @_;
  my @versions = $dns->zone_versions($ZONE);
  is(scalar @versions, 1, 'a zone that was just made has one version');
  is_deeply(
    [@{ $versions[0] }{qw(Serial Current)}],
    [$FIRST_SERIAL, 1],
    'which is the current one, with its serial number'
  );

  $dns->add_record($ZONE, Name => "www.$ZONE", Type => 'A', Data => '192.0.2.10');
  @versions = $dns->zone_versions($ZONE);
  is(scalar @versions, 2, 'a change leaves another');
  is_deeply([map { $_->{Current} } @versions], [0, 1], 'the last of them the current one');
  cmp_ok($versions[1]{Serial}, q{>}, $FIRST_SERIAL, 'with a higher serial number');
  is_deeply(
    [
      grep { $_->{TimeUTC} !~ /\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\z/ || !length $_->{Description} }
        @versions
    ],
    [],
    'each says when it was stored and what made it'
  );

  is_deeply(
    names_of($dns->records($ZONE, version => $FIRST_SERIAL)),
    ["ns1.$ZONE A", "$ZONE NS", "$ZONE SOA"],
    'the records of the first version are the ones the zone was made with'
  );
  is_deeply(
    [$dns->records($ZONE, version => $versions[1]{Serial})],
    [$dns->records($ZONE)],
    'and the ones of the current version are the ones the zone has'
  );
  is_deeply(
    names_of(
      map { { Name => $_->name, Type => $_->type } }
        $dns->zone_file($ZONE, version => $FIRST_SERIAL)->records
    ),
    ["ns1.$ZONE A", "$ZONE NS", "$ZONE SOA"],
    'which the zone file of a version agrees with'
  );

  is_not_found(
    sub { $dns->records($ZONE, version => $NO_SERIAL) },
    'a version that is not there is not found'
  );
  is_not_found(sub { $dns->zone_versions($UNKNOWN) },
    'nor are the versions of a zone that is not there');
  return;
}

sub stores_none {
  my ($dns) = @_;
  ok(!$dns->supports('zone_versions'), 'zone_versions is not supported');
  isa_ok(
    error_of(sub { $dns->zone_versions($ZONE) }),
    'SimpleDNSPlus::Error::Unsupported',
    'asking for the versions anyway'
  );
  isa_ok(
    error_of(sub { $dns->records($ZONE, version => $FIRST_SERIAL) }),
    'SimpleDNSPlus::Error::Unsupported',
    'and for the records of one'
  );
  is(scalar(() = $dns->records($ZONE)), 3, 'the records the zone has are read all the same');
  return;
}

sub check_api {
  my ($server, $api) = @_;
  my $dns = Local::Live->client($server, api => $api);
  Local::Live->remove_zone($dns, $_) for $ZONE, $UNKNOWN;
  Local::Live->create_zone($dns, $ZONE);

  my $error =
    error_of(sub { $dns->supports('zone_versions') ? stores_versions($dns) : stores_none($dns) });
  Local::Live->remove_zone($dns, $ZONE);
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
