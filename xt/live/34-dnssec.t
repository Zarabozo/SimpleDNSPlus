use 5.014;
use warnings;

use lib 'xt/lib';

use Local::Live;
use Test::More;

# The DNSSEC keys of a zone and its signing on real servers. Only the API v. 2 has them,
# so through the other one the module has to say so and send nothing.

my $reason = Local::Live->missing;
plan skip_all => $reason if $reason;

my $ZONE    = 'dnssec.sdnsplus-live.test';
my $UNKNOWN = 'no-dnssec.sdnsplus-live.test';
my $KSK     = 'sdnsplus-live-ksk';
my $ZSK     = 'sdnsplus-live-zsk';
my $BOTH    = 'sdnsplus-live-both';
my $NO_KEY  = 'sdnsplus-live-nokey';
my $DAYS    = 30;
my $SHA_1   = 1;
my @ALL     = qw(
  create_dnssec_key delete_dnssec_key dnssec_ds dnssec_key dnssec_keys sign_zone
  update_dnssec_key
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

sub types_in {
  my ($dns) = @_;
  my %count;
  $count{ $_->type }++ for $dns->zone_file($ZONE)->records;
  return \%count;
}

sub has_no_dnssec {
  my ($dns) = @_;
  for my $operation (@ALL) {
    ok(!$dns->supports($operation), "$operation is not supported through the API v. 1");
  }
  isa_ok(
    error_of(sub { $dns->dnssec_keys($ZONE) }),
    'SimpleDNSPlus::Error::Unsupported',
    'and asking anyway'
  );
  return;
}

sub makes_keys {
  my ($dns) = @_;
  is_deeply([$dns->dnssec_keys($ZONE)], [], 'a new zone has no keys');

  my $ksk = $dns->create_dnssec_key($ZONE, $KSK, Type => 'KSK', Notes => 'made by a test');
  is_deeply(
    [@{$ksk}{qw(ID Type Algorithm KeySize Notes)}],
    [$KSK, 'KSK', 'RSASHA256', 2048, 'made by a test'],
    'a key that signs keys is made as it was asked for'
  );
  my $zsk = $dns->create_dnssec_key($ZONE, $ZSK, KeySize => 1024);
  is_deeply([@{$zsk}{qw(ID Type KeySize)}], [$ZSK, 'ZSK', 1024], 'and one that signs the zone');

  my $error = error_of(sub { $dns->create_dnssec_key($ZONE, uc $ZSK, Notes => 'again') });
  isa_ok($error, 'SimpleDNSPlus::Error::Invalid', 'a key whose ID is taken, in other letters');
  is_deeply($dns->dnssec_key($ZONE, $ZSK), $zsk, 'which leaves the key that is there as it was');
  is_deeply(
    [sort map { $_->{ID} } $dns->dnssec_keys($ZONE)],
    [$KSK, $ZSK],
    'the zone has both keys'
  );
  is_not_found(sub { $dns->dnssec_key($ZONE, $NO_KEY) }, 'a key that is not there is not found');
  return $zsk;
}

sub changes_a_key {
  my ($dns, $zsk) = @_;
  my $idle = $dns->update_dnssec_key($ZONE, $ZSK, Notes => 'not yet', NoSign => 1);
  is_deeply(
    $idle,
    { %{$zsk}, Notes => 'not yet', NoSign => 1 },
    'a key is changed, and nothing else of it'
  );
  is_deeply($dns->dnssec_key($ZONE, $ZSK), $idle, 'which is what the server has');

  my $signing = $dns->update_dnssec_key($ZONE, $ZSK, Notes => q{}, NoSign => 0);
  is_deeply($signing, $zsk, 'and changed back');

  is_not_found(sub { $dns->update_dnssec_key($ZONE, $NO_KEY, Notes => 'none') },
    'a change to a key that is not there is not found');
  is_deeply([sort map { $_->{ID} } $dns->dnssec_keys($ZONE)], [$KSK, $ZSK], 'and makes no key');
  return;
}

sub signs_the_zone {
  my ($dns) = @_;
  my $before = types_in($dns);
  ok(!$before->{RRSIG} && !$before->{DNSKEY}, 'the zone has no signatures yet');
  is($dns->sign_zone($ZONE, expire => $DAYS), undef, 'the zone is signed');
  my $after = types_in($dns);
  is($after->{DNSKEY}, 2, 'and has its two keys in it');
  cmp_ok(
    $after->{RRSIG}, '>=',
    $before->{SOA} + $before->{NS} + $before->{A},
    'with signatures for what it had'
  );

  my @records = $dns->dnssec_ds($ZONE);
  is(scalar @records,                1, 'there is a DS record for the key that signs keys');
  is($records[0]{DigestTypeNumeric}, 2, 'made with SHA-256');
  like(
    $records[0]{MasterFileData},
    qr/\A\d+ 8 2 [[:xdigit:]]{64}\z/,
    'as a parent zone would have it'
  );
  my ($short) = $dns->dnssec_ds($ZONE, digest => $SHA_1);
  is_deeply(
    [@{$short}{qw(DigestTypeNumeric KeyTag)}],
    [$SHA_1, $records[0]{KeyTag}],
    'or with another digest'
  );
  return;
}

sub deletes_keys {
  my ($dns) = @_;
  is($dns->delete_dnssec_key($ZONE, $ZSK), undef, 'a key is deleted');
  is_deeply([map { $_->{ID} } $dns->dnssec_keys($ZONE)], [$KSK], 'and the other one is left');
  is_not_found(sub { $dns->delete_dnssec_key($ZONE, $ZSK) }, 'a key that is gone is not found');
  $dns->delete_dnssec_key($ZONE, $KSK);
  is_deeply([$dns->dnssec_keys($ZONE)], [], 'no key is left');

  is_not_found(sub { $dns->dnssec_keys($UNKNOWN) },
    'the keys of a zone that is not there are not found');
  is_not_found(sub { $dns->create_dnssec_key($UNKNOWN, $KSK) },    'and none is made for it');
  is_not_found(sub { $dns->sign_zone($UNKNOWN, expire => $DAYS) }, 'nor is it signed');
  return;
}

# The zone is still signed with the two keys that were deleted.
sub signs_with_one_key {
  my ($dns) = @_;
  is(scalar(my @old = $dns->dnssec_ds($ZONE)), 1, 'a key that is deleted stays in the zone');
  my $both = $dns->create_dnssec_key($ZONE, $BOTH, Type => 'simple');
  is($both->{Type}, 'Simple', 'a key is made that signs both the keys and the zone');
  $dns->update_dnssec_key($ZONE, $BOTH, NoSign => 1);
  my $error = error_of(sub { $dns->sign_zone($ZONE, expire => $DAYS) });
  ok(ref $error && $error->isa('SimpleDNSPlus::Error::HTTP') && $error->status == 400,
    'a zone whose only key does not sign is not signed');
  $dns->update_dnssec_key($ZONE, $BOTH, NoSign => 0);

  $dns->sign_zone($ZONE, expire => $DAYS);
  is(types_in($dns)->{DNSKEY}, 1, 'signed with that key alone, the zone has no other');
  is_deeply([map { $_->{KeyTag} } $dns->dnssec_ds($ZONE)],
    [$both->{KeyTag}], 'nor a DS record for another');
  $dns->delete_dnssec_key($ZONE, $BOTH);
  return;
}

sub check_api {
  my ($server, $api) = @_;
  my $dns = Local::Live->client($server, api => $api);
  return has_no_dnssec($dns) if $api eq 'v1';

  Local::Live->remove_zone($dns, $_) for $ZONE, $UNKNOWN;
  Local::Live->create_zone($dns, $ZONE);
  my $error = error_of(
    sub {
      my $zsk = makes_keys($dns);
      changes_a_key($dns, $zsk);
      signs_the_zone($dns);
      deletes_keys($dns);
      signs_with_one_key($dns);
    }
  );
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
