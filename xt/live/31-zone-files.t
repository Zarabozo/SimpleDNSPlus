use 5.014;
use warnings;

use lib 't/lib', 'xt/lib';

use Local::Live;
use Local::ZoneFiles;
use Test::More;

use SimpleDNSPlus::RecordTypes;
use SimpleDNSPlus::ZoneFile;

# Reading and replacing zones as zone files on real servers, through each API a server has.
# This is also where the table of record types is held against the servers: every type it
# says a version keeps is sent to that version and looked for in what comes back.

my $reason = Local::Live->missing;
plan skip_all => $reason if $reason;

my $ZONE              = 'files.sdnsplus-live.test';
my $SECONDARY_ZONE    = 'files-secondary.sdnsplus-live.test';
my $UNKNOWN           = 'files-none.sdnsplus-live.test';
my $PRIMARY_IP        = '192.0.2.200';
my $FILES             = 'Local::ZoneFiles';
my $FIRST_WITH_STATUS = 5.2;
my $FIRST_MODERN      = 6.0;

my $BASE64 = 'AwEAAaGVzdGtleWRhdGFoZXJlMTIzNDU2Nzg5MA==';
my $HEX64  = '0123456789abcdef' x 4;

# A record of each type of the table, as it was sent when the table was made.
my %SAMPLE = (
  A          => '192.0.2.70',
  A6         => '0 2001:db8::1',
  AAAA       => '2001:db8::70',
  AFSDB      => '1 afs.example.net.',
  ATMA       => '+358.400.1234567',
  CAA        => '0 issue "ca.example.net"',
  CERT       => "1 12345 8 $BASE64",
  CNAME      => 'target.example.net.',
  DHCID      => 'AAIBY2/AuCccgoJbsaxcQc9TUapptP69lOjxfNuVAA2kjEA=',
  DLV        => "12345 8 2 $HEX64",
  DNAME      => 'target.example.net.',
  DNSKEY     => "256 3 8 $BASE64",
  DS         => "12345 8 2 $HEX64",
  HINFO      => '"PC" "Windows"',
  HTTPS      => '1 . alpn="h2"',
  LOC        => '51 30 12.748 N 0 7 39.611 W 0.00m 1m 10000m 10m',
  MB         => 'mbox.example.net.',
  MG         => 'mgroup.example.net.',
  MINFO      => 'a.example.net. b.example.net.',
  MR         => 'mrename.example.net.',
  MX         => '20 mx.example.net.',
  NAPTR      => '100 10 "u" "E2U+sip" "!^.*$!sip:info@example.net!" .',
  NS         => 'ns.example.net.',
  NSAP       => '0x47.0005.80.005a00.0000.0001.e133.ffffff000161.00',
  NSEC       => "probe-nsec3.$ZONE. A RRSIG NSEC",
  NSEC3      => '1 0 10 AABBCCDD 2T7B4G4VSA5SMI47K61MV5BV1A22BOJR A RRSIG',
  NSEC3PARAM => '1 0 10 AABBCCDD',
  PTR        => 'host.example.net.',
  RP         => 'admin.example.net. info.example.net.',
  RRSIG      => "A 8 2 3600 20270109033729 20261210023729 12345 $ZONE. $BASE64",
  RT         => '10 relay.example.net.',
  SPF        => '"v=spf1 -all"',
  SRV        => '0 5 443 server.example.net.',
  SVCB       => '1 svc.example.net.',
  TLSA       => "3 1 1 $HEX64",
  TXT        => '"plain text"',
  X25        => '"311061700956"',
);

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

# The records of a zone file but its SOA, whose serial number a server may change, in an
# order that does not depend on the server's.
sub records_of {
  my ($file) = @_;
  my @records =
    map {
    join q{ }, $_->name, $_->ttl // $file->default_ttl, $_->type, $_->data, $_->comment // q{-}
    }
    grep { $_->type ne 'SOA' } $file->records;
  return [sort @records];
}

sub serial_of {
  my ($file) = @_;
  return (split q{ }, $file->soa->data)[2];
}

# Which of the zone files that are built a zone has: each says so in a record. Its serial
# number does not, on a server that chose another for one that was not higher than its own.
sub built_step_of {
  my ($file) = @_;
  my ($step) = map { $_->data =~ /zone file (\d+)/ } grep { $_->type eq 'TXT' } $file->records;
  return $step;
}

sub makes_a_zone_of_a_zone_file {
  my ($dns) = @_;
  is_not_found(sub { $dns->zone_file($ZONE) }, 'before it is made, a zone has no zone file');
  my $text    = $FILES->written_by_hand($ZONE);
  my $written = SimpleDNSPlus::ZoneFile->parse(zone => $ZONE, text => $text);
  is($dns->set_zone_file($ZONE, $text), undef, 'a zone file written by hand is sent');
  my $zone = $dns->zone($ZONE);
  is_deeply([@{$zone}{qw(Type Group Suspended)}], ['Primary', 0, 0], 'and makes a primary zone');

  my $file = $dns->zone_file($ZONE);
  is_deeply(records_of($file), records_of($written), 'which has the records that were written');
  is(serial_of($file), $FILES->first_serial, 'and the serial number');
  return $written;
}

sub replaces_the_zone {
  my ($dns, $is_modern, $written) = @_;
  my $built = $FILES->built($ZONE, 1, $is_modern);
  is($dns->set_zone_file($ZONE, $built), undef, 'a zone file that was built is sent');
  my $file = $dns->zone_file($ZONE);
  is_deeply(records_of($file), records_of($built), 'and its records are the ones of the zone');
  is(serial_of($file), $FILES->first_serial + 1, 'with its serial number');

  my $read = $dns->zone_file($ZONE);
  $read->add_record(name => "added.$ZONE", type => 'A', data => '192.0.2.90');
  is($dns->set_zone_file($ZONE, $read),
    undef, 'a zone file that was read goes back with a record more');
  my $added = $FILES->built($ZONE, 1, $is_modern);
  $added->add_record(name => "added.$ZONE", type => 'A', data => '192.0.2.90');
  is_deeply(records_of($dns->zone_file($ZONE)), records_of($added),
    'and the zone has that one too');

  if (!$is_modern) {
    my $error = error_of(sub { $dns->zone_file($ZONE, version => $FILES->first_serial) });
    isa_ok($error, 'SimpleDNSPlus::Error::Unsupported', 'a stored version, before 6.0');
    return;
  }
  my $earlier = $dns->zone_file($ZONE, version => $FILES->first_serial);
  is_deeply(records_of($earlier), records_of($written), 'the version before it is still read');
  is_not_found(sub { $dns->zone_file($ZONE, version => 1) }, 'and one that is not there is not');
  return;
}

# On a server before 6.0 a zone file reads back as it was sent until a record of the zone
# is changed, so one is, as any other request.
sub make_the_server_write_the_zone {
  my ($dns) = @_;
  return if $dns->api ne 'v1';
  my %record = (zone => $ZONE, name => 'forcer', type => 'A', data => '192.0.2.250');
  $dns->request(POST => '/addrecord', form => \%record);
  return;
}

sub keeps_the_types_of_the_table {
  my ($dns, $number) = @_;
  my $types = 'SimpleDNSPlus::RecordTypes';
  my @known = grep { $_ ne 'SOA' } $types->names;
  is_deeply([sort keys %SAMPLE], \@known, 'there is a record to send of every type of the table');

  my @kept = grep { $types->first_version($_) <= $number } @known;
  my $file = $FILES->built($ZONE, 4);
  $file->add_record(name => 'probe-' . lc($_) . ".$ZONE", type => $_, data => $SAMPLE{$_})
    for @kept;
  is($dns->set_zone_file($ZONE, $file), undef, 'a record of every type this version keeps is sent');
  make_the_server_write_the_zone($dns);
  my %found = map { $_->name => $_->type } $dns->zone_file($ZONE)->records;
  is($found{ 'probe-' . lc($_) . ".$ZONE" }, $_, "the $_ record is kept") for @kept;

  for my $type (grep { $types->first_version($_) > $number } @known) {
    my $later = $FILES->built($ZONE, 5);
    $later->add_record(name => "later.$ZONE", type => $type, data => $SAMPLE{$type});
    isa_ok(
      error_of(sub { $dns->set_zone_file($ZONE, $later) }),
      'SimpleDNSPlus::Error::Unsupported',
      "a $type record, which a later version brought"
    );
  }
  is(built_step_of($dns->zone_file($ZONE)), 4, 'and nothing of those was sent');
  return;
}

sub keeps_the_settings {
  my ($dns, $group, $is_recent) = @_;
  $dns->update_zone($ZONE, Group => $group);
  $dns->set_zone_file($ZONE, $FILES->built($ZONE, 6));
  is($dns->zone($ZONE)->{Group}, $group, 'a zone that is sent a zone file stays in its group');
  return if !$is_recent;

  $dns->suspend_zone($ZONE);
  $dns->set_zone_file($ZONE, $FILES->built($ZONE, 7));
  my $zone = $dns->zone($ZONE);
  is_deeply([@{$zone}{qw(Group Suspended)}], [$group, 1], 'and stays suspended');
  is(built_step_of($dns->zone_file($ZONE)), 7, 'with the zone file it was sent');
  $dns->resume_zone($ZONE);
  return;
}

sub leaves_a_secondary_zone_alone {
  my ($dns) = @_;
  $dns->create_zone($SECONDARY_ZONE, Type => 'Secondary', PrimaryIP => $PRIMARY_IP);
  my $file = $dns->zone_file($SECONDARY_ZONE);
  is_deeply([$file->records], [], 'a secondary zone that was never transferred has no records');
  is("$file", q{}, 'and its zone file is the empty text');

  my $error =
    error_of(
    sub { $dns->set_zone_file($SECONDARY_ZONE, $FILES->written_by_hand($SECONDARY_ZONE)) });
  isa_ok($error, 'SimpleDNSPlus::Error::Invalid', 'a zone file for it');
  is($dns->zone($SECONDARY_ZONE)->{Type},     'Secondary', 'leaves it a secondary zone');
  is("@{[$dns->zone_file($SECONDARY_ZONE)]}", q{},         'with no records');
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
      my $written = makes_a_zone_of_a_zone_file($dns);
      replaces_the_zone($dns, $number >= $FIRST_MODERN, $written);
      keeps_the_types_of_the_table($dns, $number);
      keeps_the_settings($dns, $group, $is_recent);
      leaves_a_secondary_zone_alone($dns);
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
