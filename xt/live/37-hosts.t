use 5.014;
use warnings;

use lib 'xt/lib';

use Local::Live;
use Test::More;

# The addresses of a host, set and removed on real servers through each API a server has:
# the host ends up with the addresses it was given and no others, whichever API it was.

my $reason = Local::Live->missing;
plan skip_all => $reason if $reason;

my $ZONE    = 'hosts.sdnsplus-live.test';
my $INNER   = "inner.$ZONE";
my $UNKNOWN = 'hosts-none.sdnsplus-live.test';
my $HOST    = "home.$ZONE";

sub error_of {
  my ($code) = @_;
  my $error = eval { $code->(); 1 } ? undef : $@;
  return $error;
}

# The address records of a name as "type data", and its other records.
sub addresses_of {
  my ($dns, $zone, $name) = @_;
  my @addresses = sort map { "$_->{Type} $_->{Data}" }
    grep { $_->{Name} eq $name && $_->{Type} =~ /\AA{1,4}\z/ } $dns->records($zone);
  return \@addresses;
}

sub others_of {
  my ($dns, $name) = @_;
  my @others = sort map { "$_->{Type} $_->{Data}" }
    grep { $_->{Name} eq $name && $_->{Type} !~ /\A(?:A|AAAA|SOA|NS)\z/ } $dns->records($ZONE);
  return \@others;
}

sub sets_the_addresses {
  my ($dns) = @_;
  $dns->add_record($ZONE, Name => $HOST, Type => 'AAAA', Data => '2001:db8::1');
  $dns->add_record($ZONE, Name => $HOST, Type => 'TXT',  Data => '"stays"');

  is($dns->update_host($HOST, '192.0.2.10'), undef, 'one address for a host');
  is_deeply(addresses_of($dns, $ZONE, $HOST),
    ['A 192.0.2.10'], 'is the only one it has: the IPv6 one it had is gone');
  is_deeply(others_of($dns, $HOST), ['TXT "stays"'], 'and its other record is still there');

  my @several = ('192.0.2.11', '2001:db8::11', '192.0.2.12');
  my @comment = $dns->supports('zone_groups') ? (comment => 'set by a test') : ();
  is($dns->update_host($HOST, \@several, ttl => 120, @comment), undef, 'several, with a TTL');
  is_deeply(
    addresses_of($dns, $ZONE, $HOST),
    ['A 192.0.2.11', 'A 192.0.2.12', 'AAAA 2001:db8::11'],
    'are the ones it has, of both kinds'
  );
  my @given = grep { $_->{Name} eq $HOST && $_->{Type} ne 'TXT' } $dns->records($ZONE);
  cmp_ok(scalar(grep { $_->{TTL} == 120 } @given), q{>=}, 2, 'with the TTL, as far as it is told');
  is_deeply([grep { ($_->{Comment} // q{}) ne $comment[1] } @given], [], 'and with the comment')
    if @comment;

  is($dns->update_host($HOST, ['2001:db8::12', '2001:db8::13']), undef, 'IPv6 addresses alone');
  is_deeply(
    addresses_of($dns, $ZONE, $HOST),
    ['AAAA 2001:db8::12', 'AAAA 2001:db8::13'],
    'leave none of the IPv4 ones'
  );
  return;
}

sub finds_the_zone {
  my ($dns) = @_;
  is($dns->update_host("$ZONE.",     '192.0.2.20'), undef, 'an address for the zone itself');
  is($dns->update_host("WWW.$INNER", '192.0.2.30'), undef, 'and for a host of a zone inside it');
  is_deeply(addresses_of($dns, $ZONE, $ZONE),        ['A 192.0.2.20'], 'the zone has its own');
  is_deeply(addresses_of($dns, $ZONE, "www.$INNER"), [],               'the other is not in it');
  is_deeply([map { lc } @{ addresses_of($dns, $INNER, "www.$INNER") }],
    ['a 192.0.2.30'], 'it is in the zone inside');

  my $error = error_of(sub { $dns->update_host("home.$UNKNOWN", '192.0.2.40') });
  isa_ok($error, 'SimpleDNSPlus::Error::HTTP', 'an address for a host of no zone');
  return;
}

sub removes_the_addresses {
  my ($dns) = @_;
  is($dns->remove_host($HOST), undef, 'removing the addresses of a host');
  is_deeply(addresses_of($dns, $ZONE, $HOST), [],              'leaves it none');
  is_deeply(others_of($dns, $HOST),           ['TXT "stays"'], 'and its other record');
  is($dns->remove_host($HOST), undef, 'removing them again is no error');
  isa_ok(error_of(sub { $dns->remove_host("home.$UNKNOWN") }),
    'SimpleDNSPlus::Error::HTTP', 'removing those of a host of no zone');
  return;
}

# What would remove the addresses of a host, or stop a server, never leaves.
sub refuses_what_is_no_address {
  my ($dns) = @_;
  $dns->update_host($HOST, '192.0.2.50');
  for my $bad (q{}, 'nothing', '192.0.2.300') {
    isa_ok(
      error_of(sub { $dns->update_host($HOST, $bad) }),
      'SimpleDNSPlus::Error::Invalid',
      "'$bad' as an address"
    );
  }
  isa_ok(
    error_of(sub { $dns->update_host($HOST, []) }),
    'SimpleDNSPlus::Error::Invalid',
    'no address at all'
  );
  is_deeply(addresses_of($dns, $ZONE, $HOST), ['A 192.0.2.50'], 'the host has what it had');

  return if $dns->supports('zone_groups');
  isa_ok(
    error_of(sub { $dns->update_host($HOST, '192.0.2.51', comment => 'not kept') }),
    'SimpleDNSPlus::Error::Unsupported',
    'a comment on a server that keeps none'
  );
  return;
}

sub check_api {
  my ($server, $api) = @_;
  my $dns = Local::Live->client($server, api => $api);
  Local::Live->remove_zone($dns, $_) for $INNER, $ZONE, $UNKNOWN;
  Local::Live->create_zone($dns, $_) for $ZONE, $INNER;

  my $error = error_of(
    sub {
      sets_the_addresses($dns);
      finds_the_zone($dns);
      removes_the_addresses($dns);
      refuses_what_is_no_address($dns);
    }
  );
  Local::Live->remove_zone($dns, $_) for $INNER, $ZONE;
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
