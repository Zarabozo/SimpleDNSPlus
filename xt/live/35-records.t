use 5.014;
use warnings;

use lib 'xt/lib';

use Local::Live;
use Local::RecordSamples;
use Test::More;

use SimpleDNSPlus::RecordTypes;

# The records of a zone, read and changed one by one on real servers, through each API a
# server has. This is also where the table of record types is held against what a change
# to one record takes: every type it says a version keeps is added to that version.

my $reason = Local::Live->missing;
plan skip_all => $reason if $reason;

my $ZONE                = 'records.sdnsplus-live.test';
my $UNKNOWN             = 'records-none.sdnsplus-live.test';
my $SOA                 = "ns1.$ZONE. hostmaster.$ZONE.";
my $FIRST_WITH_COMMENTS = 5.2;
my %SAMPLE              = Local::RecordSamples->of_zone($ZONE);

sub error_of {
  my ($code) = @_;
  my $error = eval { $code->(); 1 } ? undef : $@;
  return $error;
}

sub is_passed_on {
  my ($code, $what) = @_;
  my $error = error_of($code);
  ok(ref $error && $error->isa('SimpleDNSPlus::Error::HTTP'), "$what is the failure of the server")
    or diag(defined $error ? "it died with: $error" : 'it did not die');
  return;
}

# The records of the zone that are not the ones it was made with, each as its name before
# the name of the zone, its type and its data, in an order that is not the server's.
sub added {
  my ($dns) = @_;
  my @lines =
    map  { join q{ }, $_->{Name} =~ s/[.]?\Q$ZONE\E\z//r || q{@}, @{$_}{qw(Type Data)} }
    grep { $_->{Type} ne 'SOA' && "$_->{Name} $_->{Type}" !~ /\A(?:ns1[.])?\Q$ZONE\E (?:NS|A)\z/ }
    $dns->records($ZONE);
  return [sort @lines];
}

sub one {
  my ($dns, $name, $type) = @_;
  my @found = grep { $_->{Name} eq "$name.$ZONE" && $_->{Type} eq $type } $dns->records($ZONE);
  return @found == 1 ? $found[0] : { found => scalar @found };
}

sub reads_the_records {
  my ($dns) = @_;
  my @records = $dns->records($ZONE);
  is_deeply(
    [map { "$_->{Name} $_->{Type}" } @records],
    ["$ZONE SOA", "$ZONE NS", "ns1.$ZONE A"],
    'a zone has the records it was made with, each with its whole name'
  );
  like(
    $records[0]{Data},
    qr/\A\Q$SOA\E \d+ 7200 900 1209600 3600\z/,
    'the SOA record has its data on one line'
  );
  is_deeply([grep { $_->{TTL} !~ /\A\d+\z/ } @records], [], 'and each has a TTL');
  is_deeply([grep { exists $_->{Comment} } @records], [], 'and no comment where none was written');
  return;
}

sub adds_records {
  my ($dns, $has_comments) = @_;
  is($dns->add_record($ZONE, Name => "www.$ZONE", Type => 'a', Data => '192.0.2.10'),
    undef, 'a record is added');
  $dns->add_record($ZONE, Name => "timed.$ZONE.", Type => 'A', Data => '192.0.2.11', TTL => 120);
  $dns->add_record($ZONE, Name => $ZONE, Type => 'TXT', Data => '"at the top"');
  is_deeply(
    added($dns),
    ['@ TXT "at the top"', 'timed A 192.0.2.11', 'www A 192.0.2.10'],
    'the zone has what was added, at the names that were given'
  );
  is(one($dns, 'timed', 'A')->{TTL}, 120, 'a record keeps the TTL it was given');
  like(one($dns, 'www', 'A')->{TTL},
    qr/\A(?:3600|10800)\z/, 'and has one of the zone or of the server without it');

  if ($has_comments) {
    $dns->add_record(
      $ZONE,
      Name    => "noted.$ZONE",
      Type    => 'A',
      Data    => '192.0.2.12',
      Comment => 'a note'
    );
    is(one($dns, 'noted', 'A')->{Comment}, 'a note', 'a record keeps its comment');
    $dns->remove_records($ZONE, Name => "noted.$ZONE", Type => 'A');
  }
  else {
    my $error = error_of(
      sub {
        $dns->add_record(
          $ZONE,
          @{ [Name => "noted.$ZONE", Type => 'A', Data => '192.0.2.12'] },
          Comment => 'a note'
        );
      }
    );
    isa_ok(
      $error,
      'SimpleDNSPlus::Error::Unsupported',
      'a comment for a server that would not keep it'
    );
    like(
      one($dns, 'www', 'A')->{Comment},
      qr/\AAdded via HTTP API/,
      'which writes its own on what is added'
    );
  }

  is_passed_on(
    sub { $dns->add_record($ZONE, Name => "www.$ZONE", Type => 'A', Data => '192.0.2.10') },
    'a record that is there');
  is_passed_on(sub { $dns->add_record($ZONE, Name => "bad.$ZONE", Type => 'A', Data => 'nothing') },
    'data that cannot be');
  is_passed_on(
    sub { $dns->add_record($UNKNOWN, Name => "www.$UNKNOWN", Type => 'A', Data => '192.0.2.10') },
    'a zone that is not there');
  is_passed_on(sub { $dns->records($UNKNOWN) }, 'reading the records of one');
  return;
}

sub replaces_records {
  my ($dns) = @_;
  $dns->add_record($ZONE, Name => "www.$ZONE", Type => 'A', Data => '192.0.2.13');
  is(
    $dns->replace_records(
      $ZONE,
      Name => "www.$ZONE",
      Type => 'A',
      Data => '192.0.2.20',
      TTL  => 300
    ),
    undef,
    'records are replaced'
  );
  is_deeply(
    added($dns),
    ['@ TXT "at the top"', 'timed A 192.0.2.11', 'www A 192.0.2.20'],
    'by the one that was given: the others of its name and type are gone, and no other'
  );
  is(one($dns, 'www', 'A')->{TTL}, 300, 'which has its TTL');

  $dns->replace_records($ZONE, Name => "new.$ZONE", Type => 'AAAA', Data => '2001:db8::1');
  is(one($dns, 'new', 'AAAA')->{Data}, '2001:db8::1', 'where there was none, the record is added');
  $dns->remove_records($ZONE, Name => "new.$ZONE");

  $dns->replace_records(
    $ZONE,
    Name => $ZONE,
    Type => 'SOA',
    Data => "$SOA 2031010101 7200 900 1209600 3600"
  );
  my ($soa) = grep { $_->{Type} eq 'SOA' } $dns->records($ZONE);
  like($soa->{Data}, qr/\A\Q$SOA\E 20310101\d\d 7200 /, 'the SOA record is replaced as any other');
  return;
}

sub changes_several {
  my ($dns) = @_;
  is(
    $dns->change_records(
      $ZONE,
      { Name   => "a.$ZONE", Type => 'A',           Data => '192.0.2.30' },
      { Name   => "a.$ZONE", Type => 'AAAA',        Data => '2001:db8::30' },
      { Remove => 1,         Name => "timed.$ZONE", Type => 'A', Data => '192.0.2.11' },
    ),
    undef,
    'several changes are made at once'
  );
  is_deeply(added($dns),
    ['@ TXT "at the top"', 'a A 192.0.2.30', 'a AAAA 2001:db8::30', 'www A 192.0.2.20'],
    'each of them');

  is_passed_on(
    sub {
      $dns->change_records(
        $ZONE,
        { Name => "good.$ZONE", Type => 'A', Data => '192.0.2.31' },
        { Name => "bad.$ZONE",  Type => 'A', Data => 'nothing' },
        { Name => "late.$ZONE", Type => 'A', Data => '192.0.2.32' },
      );
    },
    'changes of which one cannot be made'
  );
  my @done = grep { /\A(?:good|bad|late) / } @{ added($dns) };
  my %kept = (v1 => ['good A 192.0.2.31'], v2 => []);
  is_deeply(
    \@done,
    $kept{ $dns->api },
    'leave the ones before it done through the API v. 1, and none through the API v. 2'
  );
  $dns->remove_records($ZONE, Name => "good.$ZONE", Type => 'A');
  return;
}

sub removes_records {
  my ($dns) = @_;
  $dns->add_record($ZONE, Name => "a.$ZONE", Type => 'A', Data => '192.0.2.33');
  is($dns->remove_records($ZONE, Name => "a.$ZONE", Type => 'A', Data => '192.0.2.30'),
    undef, 'a record is removed');
  is_deeply(
    [grep { /\Aa / } @{ added($dns) }],
    ['a A 192.0.2.33', 'a AAAA 2001:db8::30'],
    'the one with that data'
  );
  $dns->remove_records($ZONE, Name => uc "a.$ZONE");
  is_deeply([grep { /\Aa /i } @{ added($dns) }],
    [], 'every record of a name is removed, of whatever type');
  $dns->remove_records($ZONE, Name => $ZONE, Type => 'txt');
  is_deeply(added($dns), ['www A 192.0.2.20'],
    'and every one of a name and type, which leaves the rest of the name');
  is($dns->remove_records($ZONE, Name => "none.$ZONE"),
    undef, 'removing the records of a name without any is no failure');
  is($dns->remove_records($ZONE, Name => "none.$ZONE", Type => 'A'),
    undef, 'nor is removing by a type');
  return;
}

sub sets_every_record {
  my ($dns) = @_;
  my @records = grep { $_->{Name} ne "www.$ZONE" } $dns->records($ZONE);
  is(
    $dns->set_records(
      $ZONE, @records, { Name => "set.$ZONE", Type => 'A', Data => '192.0.2.40', TTL => 60 }
    ),
    undef,
    'every record of a zone is set at once'
  );
  is_deeply(added($dns), ['set A 192.0.2.40'],
    'which leaves the ones that were given and no other');
  is(one($dns, 'set', 'A')->{TTL},      60, 'each as it was given');
  is(scalar(() = $dns->records($ZONE)), 4,  'with the ones the zone was read with');
  return;
}

# The data that comes back is the server's way of writing what was sent, which is not
# always the way it was sent: a record is looked for by its name and type.
sub takes_the_types_of_the_table {
  my ($dns, $number) = @_;
  my $types = 'SimpleDNSPlus::RecordTypes';
  my @known = grep { $_ ne 'SOA' } $types->names;
  my @kept  = grep { $types->first_version($_) <= $number } @known;
  for my $type (@kept) {
    my $error = error_of(
      sub {
        $dns->add_record(
          $ZONE,
          Name => 'probe-' . lc($type) . ".$ZONE",
          Type => $type,
          Data => $SAMPLE{$type}
        );
      }
    );
    is($error, undef, "a $type record is added");
  }
  my %found = map { $_->{Name} => $_->{Type} } $dns->records($ZONE);
  is_deeply([grep { ($found{ 'probe-' . lc($_) . ".$ZONE" } // q{}) ne $_ } @kept],
    [], 'and every one of them is in the zone');
  for my $type (grep { $types->first_version($_) > $number } @known) {
    my $error = error_of(
      sub { $dns->add_record($ZONE, Name => "later.$ZONE", Type => $type, Data => $SAMPLE{$type}) }
    );
    isa_ok(
      $error,
      'SimpleDNSPlus::Error::Unsupported',
      "a $type record, which a later version brought"
    );
  }

  my @generic = (Name => "generic.$ZONE", Type => 'TYPE65534');
  isa_ok(
    error_of(sub { $dns->add_record($ZONE, @generic, Data => '\# 4 0A000001') }),
    'SimpleDNSPlus::Error::Unsupported',
    'a record of a type without a name, whose data no server reads in a change'
  );
  $dns->set_records($ZONE, $dns->records($ZONE), { @generic, Data => '\# 4 0A000001' });
  is(
    one($dns, 'generic', 'TYPE65534')->{Data},
    '\# 4 0A000001',
    'which is kept when every record is set'
  );
  $dns->remove_records($ZONE, @generic);
  is(one($dns, 'generic', 'TYPE65534')->{found}, 0, 'and is removed by its name and type');
  ok(!grep({ /\Alater / } @{ added($dns) }), 'nothing of a later version was sent');
  return;
}

sub check_api {
  my ($server, $api) = @_;
  my $dns = Local::Live->client($server, api => $api);
  my ($number) = $dns->server_version =~ /\A(\d+[.]\d+)/;
  Local::Live->remove_zone($dns, $_) for $ZONE, $UNKNOWN;
  Local::Live->create_zone($dns, $ZONE);

  my $error = error_of(
    sub {
      reads_the_records($dns);
      adds_records($dns, $number >= $FIRST_WITH_COMMENTS);
      replaces_records($dns);
      changes_several($dns);
      removes_records($dns);
      sets_every_record($dns);
      takes_the_types_of_the_table($dns, $number);
    }
  );
  Local::Live->remove_zone($dns, $_) for $ZONE, $UNKNOWN;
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
