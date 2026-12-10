use 5.014;
use warnings;

use lib 't/lib';

use Local::Canned;
use Local::Replay;
use Test::More;

use SimpleDNSPlus::Server;
use SimpleDNSPlus::Transport;

# How the module finds out which server it is talking to: against what each version really
# answered, and against the answers no recording has.

my %RECORDED = (
  '5.0' => ['5.0.125.0', 'v1'],
  '5.2' => ['5.2.129.0', 'v1'],
  '5.3' => ['5.3.104.0', 'v1'],
  '6.0' => ['6.0.120.0', 'v1'],
  '8.0' => ['8.0.110.0', 'v2'],
  '9.1' => ['9.1.117',   'v2'],
);
my $SDNS_8 = 'Simple-DNS-Plus/8.0.110.0 Microsoft-HTTPAPI/2.0';

sub error_of {
  my ($code) = @_;
  my $error = eval { $code->(); 1 } ? undef : $@;
  return $error;
}

sub sent {
  my ($requests) = @_;
  return [map { $_->method . q{ } . $_->uri->path_query } @{$requests}];
}

sub server_stating {
  my (%stated) = @_;
  my $transport = SimpleDNSPlus::Transport->new(url => 'http://dns.example.net:8053');
  return SimpleDNSPlus::Server->new(transport => $transport, %stated);
}

subtest 'every recorded server says what it is in one request' => sub {
  for my $name (sort keys %RECORDED) {
    my ($version, $api) = @{ $RECORDED{$name} };
    my $replay = Local::Replay->new(server => $name);
    my $dns    = $replay->client;
    is(scalar($replay->requests), 0,        "$name: nothing is asked before it is needed");
    is($dns->server_version,      $version, "$name: version $version");
    is($dns->api,                 $api,     "$name: API $api");
    is($dns->server_version,      $version, "$name: and again");
    is_deeply(sent([$replay->requests]), ['GET /v2/statistics'], "$name: one request in all");
  }
};

subtest 'the API is asked for first' => sub {
  my $replay = Local::Replay->new(server => '6.0');
  my $dns    = $replay->client;
  is($dns->api,                 'v1',        'the API');
  is($dns->server_version,      '6.0.120.0', 'then the version');
  is(scalar($replay->requests), 1,           'still one request');
};

subtest 'a version that was stated is not asked for' => sub {
  my %api_of = (
    '5.0'       => 'v1',
    '6.0.120.0' => 'v1',
    '7.9'       => 'v1',
    '8.0'       => 'v2',
    '9.1.117'   => 'v2',
    '10.0'      => 'v2'
  );
  for my $version (sort keys %api_of) {
    my ($dns, $requests) = Local::Canned->client(['nobody is there'], server_version => $version);
    is($dns->server_version, $version,          "$version: is the version");
    is($dns->api,            $api_of{$version}, "$version: means API $api_of{$version}");
    is_deeply(sent($requests), [], "$version: nothing was asked");
  }

  my ($dns, $requests) =
    Local::Canned->client(['nobody is there'], server_version => '8.0', api => 'v1');
  is($dns->api, 'v1', 'the API can be stated too, against what the version means');
  is_deeply(sent($requests), [], 'and nothing is asked');
};

subtest 'an API that was stated is not asked for, and the version still is' => sub {
  my $replay = Local::Replay->new(server => '8.0');
  my $dns    = $replay->client(api => 'v1');
  is($dns->api, 'v1', 'the API is the stated one, on a server that has both');
  is_deeply(sent([$replay->requests]), [], 'nothing was asked for it');
  is($dns->server_version, '8.0.110.0', 'the version is the server\'s');
  is_deeply(sent([$replay->requests]), ['GET /v2/statistics'], 'which takes the one request');
};

subtest 'what cannot be stated' => sub {
  for my $bad ('v3', 'V2', '2', q{}) {
    my $error = error_of(sub { server_stating(api => $bad) });
    isa_ok($error, 'SimpleDNSPlus::Error::Invalid', "api '$bad'");
    is($error->argument, 'api',                                'names the argument');
    is($error->message,  "'api' must be 'v1' or 'v2': '$bad'", 'and says what it can be');
  }
  for my $bad ('eight', '8', '8.', '8.0-beta', 'v8.0', q{}) {
    my $error = error_of(sub { server_stating(version => $bad) });
    isa_ok($error, 'SimpleDNSPlus::Error::Invalid', "version '$bad'");
    is($error->argument, 'server_version', 'names the argument as SimpleDNSPlus has it');
    is($error->message,  "'server_version' must be a version such as 8.0: '$bad'", 'and says so');
  }
  my $error = error_of(sub { SimpleDNSPlus->new(url => 'http://dns.example.net', api => 'v3') });
  is($error->argument, 'api', 'SimpleDNSPlus->new refuses them too');
};

subtest 'versions are compared number by number' => sub {
  my @cases = (
    ['8.0.110.0', '8.0',       1],
    ['8.0.110.0', '8.0.110.0', 1],
    ['8.0.110.0', '8.0.111',   0],
    ['8.0.110.0', '8.1',       0],
    ['8.0.110.0', '5.2',       1],
    ['9.1.117',   '9.1.117.0', 1],
    ['9.1.117',   '9.1.117.1', 0],
    ['5.2.129.0', '5.10',      0],
    ['5.10',      '5.2',       1],
    ['10.0',      '9.1',       1],
    ['6.0',       '6.0.120',   0],
    ['6.0',       '6',         1],
  );
  for my $case (@cases) {
    my ($version, $wanted, $expected) = @{$case};
    my $is = server_stating(version => $version)->at_least($wanted) ? 1 : 0;
    is($is, $expected, "$version is " . ($expected ? q{} : 'not ') . "at least $wanted");
  }
};

subtest 'a proxy that puts its own Server header on the answers' => sub {
  my ($modern, $requests) =
    Local::Canned->client([[200, '{"Sections":[]}', Server => 'nginx/1.27.0']]);
  is($modern->api,            'v2',  'an answer to the question means the API v. 2');
  is($modern->server_version, undef, 'the version is not known');
  ok($modern->supports('zones'), 'what every server with that API has is still there');
  is(scalar @{$requests}, 1, 'and the server was asked once');

  my ($old) = Local::Canned->client([[404, 'Not Found', Server => 'Apache']]);
  is($old->api,            'v1',  'no answer to it means the API v. 1');
  is($old->server_version, undef, 'the version is not known there either');
  my $error = error_of(sub { $old->supports('zone_groups') });
  isa_ok($error, 'SimpleDNSPlus::Error::Unsupported', 'what depends on the version');
  my $missing = 'The answers from http://dns.example.net:8053 do not say which version';
  is(substr($error->message, 0, length $missing), $missing, 'says what is missing');
  like($error->message, qr/say it with 'server_version'\z/, 'and what to do');

  my ($none) = Local::Canned->client([[200, '{}']]);
  is($none->server_version, undef, 'no Server header at all is the same');

  my ($told) =
    Local::Canned->client([[404, 'Not Found', Server => 'Apache']], server_version => '6.0');
  ok($told->supports('zone_groups'), 'with the version stated, it works');
};

subtest 'a server that does not answer the question properly' => sub {
  for my $status (301, 403, 500, 503) {
    my ($dns) = Local::Canned->client([[$status, 'no', Server => $SDNS_8]]);
    my $error = error_of(sub { $dns->server_version });
    isa_ok($error, 'SimpleDNSPlus::Error::HTTP', "status $status");
    is($error->status, $status, 'with that status');
    like(
      $error->message,
      qr{\AGET /v2/statistics failed with status $status},
      'and the usual message'
    );
  }

  my ($locked) =
    Local::Canned->client([[401, q{}, 'WWW-Authenticate' => 'Basic realm="Simple DNS Plus"']]);
  like(
    error_of(sub { $locked->api })->message,
    qr/asks for a user name and password\z/,
    'a 401 is an error too'
  );

  my ($dns, $requests) =
    Local::Canned->client(['Connection refused', [200, '{}', Server => $SDNS_8]]);
  isa_ok(
    error_of(sub { $dns->server_version }),
    'SimpleDNSPlus::Error::Transport',
    'a server that is down'
  );
  is($dns->server_version, '8.0.110.0', 'is asked again the next time');
  is($dns->api,            'v2',        'and then remembered');
  is(scalar @{$requests},  2,           'two requests: the failed one and the good one');
};

done_testing;
