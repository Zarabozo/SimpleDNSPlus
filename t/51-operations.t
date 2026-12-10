use 5.014;
use warnings;

use lib 't/lib';

use Local::Canned;
use Local::Replay;
use Test::More;

use SimpleDNSPlus;
use SimpleDNSPlus::Operations;

# The table of what each server version can do, and what is done with it: supports() and
# the error for an operation a server lacks.

my @OPERATIONS = qw(zone_groups zones);

sub error_of {
  my ($code) = @_;
  my $error = eval { $code->(); 1 } ? undef : $@;
  return $error;
}

subtest 'the table' => sub {
  is_deeply([SimpleDNSPlus::Operations->names], \@OPERATIONS, 'the operations, sorted');
  ok(SimpleDNSPlus::Operations->is_known('zones'),           'a name in it is known');
  ok(!SimpleDNSPlus::Operations->is_known('zone'),           'another is not');
  ok(!SimpleDNSPlus::Operations->is_known('needed_version'), 'nor is a method of the table itself');

  my %needed = (zones => { v1 => undef, v2 => undef }, zone_groups => { v1 => '5.2', v2 => undef });
  for my $operation (@OPERATIONS) {
    for my $api (qw(v1 v2)) {
      my $expected = $needed{$operation}{$api};
      is(SimpleDNSPlus::Operations->needed_version($operation, $api),
        $expected, "$operation through $api needs " . ($expected // 'only that API'));
    }
  }
};

subtest 'every operation can be asked for, in both ways' => sub {
  for my $operation (SimpleDNSPlus::Operations->names) {
    can_ok($_, $operation) for qw(SimpleDNSPlus SimpleDNSPlus::API::V1 SimpleDNSPlus::API::V2);
  }
};

subtest 'supports, on every recorded server' => sub {
  my %without = ('5.0' => { zone_groups => 1 });
  for my $name (qw(5.0 5.2 5.3 6.0 8.0 9.1)) {
    my $dns = Local::Replay->new(server => $name)->client;
    for my $operation (@OPERATIONS) {
      my $expected = $without{$name}{$operation} ? 0 : 1;
      is($dns->supports($operation), $expected, "$name: $operation " . ($expected ? 'yes' : 'no'));
    }
  }
};

subtest 'supports asks the server only for what it has to know' => sub {
  my $replay = Local::Replay->new(server => '8.0');
  my $dns    = $replay->client(api => 'v1');
  ok($dns->supports('zones'), 'every server with the stated API has the operation');
  is(scalar($replay->requests), 0, 'so nothing is asked');
  ok($dns->supports('zone_groups'), 'another depends on the version');
  is(scalar($replay->requests), 1, 'which is asked for');

  my ($stated, $requests) = Local::Canned->client(['nobody is there'], server_version => '5.0');
  ok(!$stated->supports('zone_groups'), 'a stated version answers by itself');
  is(scalar @{$requests}, 0, 'with nothing asked');
};

subtest 'supports wants the name of an operation' => sub {
  my ($dns) = Local::Canned->client(['nobody is there'], server_version => '8.0');
  my $error = error_of(sub { $dns->supports('zone') });
  isa_ok($error, 'SimpleDNSPlus::Error::Invalid', 'an unknown name');
  is($error->argument, 'operation',                     'names the argument');
  is($error->message,  q{There is no operation 'zone'}, 'and says so');

  $error = error_of(sub { $dns->supports });
  isa_ok($error, 'SimpleDNSPlus::Error::Invalid', 'no name');
  is($error->message, 'Which operation? They are: zone_groups, zones', 'lists them');
};

subtest 'an operation the server does not have' => sub {
  my $replay = Local::Replay->new(server => '5.0');
  my $dns    = $replay->client;
  my $error  = error_of(sub { $dns->zone_groups });
  my $line   = __LINE__ - 1;
  isa_ok($error, 'SimpleDNSPlus::Error::Unsupported');
  is($error->operation,      'zone_groups', 'names the operation');
  is($error->server_version, '5.0.125.0',   'and the version of the server');
  is(
    $error->message,
    q{'zone_groups' is not available on Simple DNS Plus 5.0.125.0},
    'in its message too'
  );
  is($error->line, $line, 'at the line that asked');
  is_deeply([map { $_->uri->path } $replay->requests],
    ['/v2/statistics'], 'and the server was not asked for it');
};

done_testing;
