package Capture::ScenarioV2;

# Exercises every endpoint of the HTTP API v. 2. The prefix is where the server has it:
# "/v2" when the v. 1 compatibility option is on, and also accepted by 9.1 when it is off.

use 5.014;
use strict;
use warnings;

use JSON::PP ();

use Capture::Data qw(
  $MAIN_ZONE $GROUP_ZONE $SECONDARY_ZONE $IDN_ZONE $TYPES_ZONE $FILE_TYPES_ZONE $STRAY_ZONE @ALL_ZONES
  $GROUP_NAME $SECOND_GROUP_NAME $RENAMED_GROUP_NAME $PRIMARY_IP
  zone_text minimal_zone_text typed_zone_text record_type_probes
);

our $VERSION = '0.001';

my $JSON_ZONE  = 'capture-json.test';
my $CROSS_ZONE = 'capture-cross.test';
my $UNKNOWN    = 'nonexistent.test';
my $JSON       = JSON::PP->new;

# Set by the entry points; every helper below sends through these.
my ($REC, $PREFIX);

sub run {
  my ($rec, $prefix) = @_;
  ($REC, $PREFIX) = ($rec, $prefix);
  clean_up();
  _home();
  _server();
  _zone_groups();
  _create_zones();
  _zone_lists();
  _records();
  _record_types();
  _update_host();
  _suspend();
  _dnssec();
  _options();
  _methods();
  _errors();
  _zone_file_types();
  _recorded_clean_up();
  $REC->end_group;
  return;
}

sub _call {
  my ($label, $method, $path, %opt) = @_;
  return $REC->request($label, $method, $PREFIX . $path, %opt);
}

sub _decoded {
  my ($response) = @_;
  return if !$response->is_success;
  return eval { $JSON->decode($response->content) };
}

sub _zone_path {
  my ($zone, $rest) = @_;
  return "/zones/$zone" . ($rest // q{});
}

# Removes whatever an earlier run left behind, without recording it.
sub clean_up {
  for my $zone (@ALL_ZONES) {
    _call('clean', 'DELETE', _zone_path($zone), record => 0);
  }
  my $groups = _decoded(_call('clean', 'GET', '/zonegroups', record => 0)) // [];
  my @kept   = grep { ($_->{Name} // q{}) !~ /\ACapture/i } @{$groups};
  _call('clean', 'PUT', '/zonegroups', json => \@kept, record => 0) if @kept != @{$groups};
  return;
}

sub _home {
  $REC->begin_group('v2-home');
  _call('home page',               'GET', q{/});
  _call('home page as index.html', 'GET', '/index.html',   save_as => 'v2-index.html');
  _call('API definition',          'GET', '/swagger.json', save_as => 'v2-swagger.json');
  _call('no credentials',          'GET', '/zones',        auth    => 'none');
  _call('wrong password',          'GET', '/zones',        auth    => 'bad');
  return;
}

sub _server {
  $REC->begin_group('v2-server');
  _call('statistics', 'GET', '/statistics');
  _call('options',    'GET', '/options');
  _call('plug-ins',   'GET', '/plugins');
  _call('state of an unknown plug-in', 'GET',
    '/plugins/00000000-0000-0000-0000-000000000000/state');
  _call('IP blocking',                'GET',    '/ipblock');
  _call('clear the cache',            'DELETE', '/cache');
  _call('zone list, no zones',        'GET',    '/zones');
  _call('zone group list, no groups', 'GET',    '/zonegroups');
  return;
}

sub _zone_groups {
  $REC->begin_group('v2-zonegroups');
  my $existing = _decoded(_call('zone groups before', 'GET', '/zonegroups')) // [];
  my @groups   = (
    @{$existing},
    { ID => 1001, Name => $GROUP_NAME },
    { ID => 1002, Name => $SECOND_GROUP_NAME }
  );
  _call('set the zone groups', 'PUT', '/zonegroups', json => \@groups);
  _call('zone groups', 'GET', '/zonegroups');
  $groups[-1]{Name} = $RENAMED_GROUP_NAME;
  _call('rename a zone group', 'PUT', '/zonegroups', json => \@groups);
  _call('zone groups after renaming', 'GET', '/zonegroups');
  _call(
    'a zone group without an ID', 'PUT',
    '/zonegroups',                json => [@groups, { Name => 'Capture no id' }]
  );
  _call('a zone group without a name', 'PUT', '/zonegroups', json => [@groups, { ID => 1003 }]);
  _call(
    'two zone groups with one ID', 'PUT',
    '/zonegroups',                 json => [@groups, { ID => 1001, Name => 'Capture twin' }]
  );
  _call(
    'two zone groups with one name', 'PUT',
    '/zonegroups',                   json => [@groups, { ID => 1004, Name => $GROUP_NAME }]
  );
  _call('zone groups after the refused changes', 'GET', '/zonegroups');
  _call('set the zone groups again', 'PUT', '/zonegroups', json => \@groups);
  return;
}

sub _create_zones {
  $REC->begin_group('v2-zones-create');
  _call('create a primary zone with defaults', 'PUT', _zone_path($MAIN_ZONE), json => {});
  _call('settings of the new zone',  'GET', _zone_path($MAIN_ZONE));
  _call('records of the new zone',   'GET', _zone_path($MAIN_ZONE, '/records'));
  _call('zone file of the new zone', 'GET', _zone_path($MAIN_ZONE, '/masterfile'));
  _call(
    'replace the zone with a zone file',
    'PUT',
    _zone_path($MAIN_ZONE, '/masterfile'),
    text => zone_text($MAIN_ZONE)
  );
  _call('zone file as stored',      'GET', _zone_path($MAIN_ZONE, '/masterfile'));
  _call('the same zone as records', 'GET', _zone_path($MAIN_ZONE, '/records'));
  _call(
    'send the same zone file again',
    'PUT',
    _zone_path($MAIN_ZONE, '/masterfile'),
    text => zone_text($MAIN_ZONE)
  );
  _call('state after the same data', 'GET', _zone_path($MAIN_ZONE, '/state'));

  _call('create a primary zone in a group',
    'PUT', _zone_path($GROUP_ZONE), json => { Type => 'Primary', Group => 1001 });
  _call('settings of the zone in a group', 'GET', _zone_path($GROUP_ZONE));
  _call(
    'create a secondary zone without a primary address',
    'PUT',
    _zone_path($SECONDARY_ZONE),
    json => { Type => 'Secondary' }
  );
  _call(
    'create a secondary zone',
    'PUT',
    _zone_path($SECONDARY_ZONE),
    json => { Type => 'Secondary', PrimaryIP => $PRIMARY_IP }
  );
  _call('settings of the secondary zone',  'GET', _zone_path($SECONDARY_ZONE));
  _call('records of the secondary zone',   'GET', _zone_path($SECONDARY_ZONE, '/records'));
  _call('zone file of the secondary zone', 'GET', _zone_path($SECONDARY_ZONE, '/masterfile'));
  _call('create a zone with an internationalized name', 'PUT', _zone_path($IDN_ZONE), json => {});
  _call(
    'create a zone from a zone file',
    'PUT',
    _zone_path($TYPES_ZONE, '/masterfile'),
    text => minimal_zone_text($TYPES_ZONE)
  );
  _call(
    'create a zone from records',
    'PUT',
    _zone_path($JSON_ZONE, '/records'),
    json => _minimal_records($JSON_ZONE)
  );
  _call('zone file of the zone made from records', 'GET', _zone_path($JSON_ZONE, '/masterfile'));

  # No empty bodies anywhere in this scenario: an empty zone file sent to 8.0 build 110
  # made it drop the connection and stop listening until its service was restarted.
  _call(
    'create a zone from text that is not a zone file',
    'PUT',
    _zone_path('capture-bad.test', '/masterfile'),
    text => "this is not a zone file\r\n"
  );
  _call(
    'create a zone of an unknown type',
    'PUT',
    _zone_path('capture-bad.test'),
    json => { Type => 'Tertiary' }
  );
  _call(
    'create a zone with an unknown setting',
    'PUT',
    _zone_path('capture-bad.test'),
    json => { Type => 'Primary', NoSuchSetting => 1 }
  );
  _call(
    'create a zone in an unknown group',
    'PUT',
    _zone_path('capture-nodata.test'),
    json => { Type => 'Primary', Group => 99_999 }
  );
  _call('create a zone with a bad name', 'PUT', '/zones/not%20a%20zone%20name!', json => {});
  _call('settings of the zone the bad name made', 'GET',    _zone_path($STRAY_ZONE));
  _call('delete the zone the bad name made',      'DELETE', _zone_path($STRAY_ZONE));
  _call('change a primary zone into a secondary',
    'PUT', _zone_path($IDN_ZONE), json => { Type => 'Secondary', PrimaryIP => $PRIMARY_IP });
  _call('settings after changing the type', 'GET', _zone_path($IDN_ZONE));
  return;
}

sub _minimal_records {
  my ($zone) = @_;
  return [
    {
      Name => $zone,
      Type => 'SOA',
      TTL  => 3600,
      Data => "ns1.$zone. hostmaster.$zone. 2026010101 7200 900 1209600 3600"
    },
    { Name => $zone, Type => 'NS', TTL => 3600, Data => "ns1.$zone." },
    {
      Name    => "ns1.$zone",
      Type    => 'A',
      TTL     => 3600,
      Data    => '192.0.2.1',
      Comment => 'name server'
    },
  ];
}

sub _zone_lists {
  $REC->begin_group('v2-zone-lists');
  _call('zone list', 'GET', '/zones');
  _call("zone list, $_->[0]", 'GET', '/zones', query => $_->[1])
    for (
    ['primary zones',             [type      => 'primary']],
    ['secondary zones',           [type      => 'secondary']],
    ['type in upper case',        [type      => 'PRIMARY']],
    ['an unknown type',           [type      => 'tertiary']],
    ['zones of a group',          [group     => 1001]],
    ['zones in no group',         [group     => 0]],
    ['zones of an unknown group', [group     => 99_999]],
    ['suspended zones',           [suspended => 'true']],
    ['zones not suspended',       [suspended => 'false']],
    ['zones of an account',       [account   => 'nobody']],
    ['an unknown filter',         [nosuch    => 1]],
    );
  for my $zone ($MAIN_ZONE, $SECONDARY_ZONE) {
    _call("state of $zone",    'GET', _zone_path($zone, '/state'));
    _call("versions of $zone", 'GET', _zone_path($zone, '/versions'));
  }
  my $versions =
    _decoded(_call('versions, to pick one', 'GET', _zone_path($MAIN_ZONE, '/versions'))) // [];
  my $serial = @{$versions} ? $versions->[-1]{Serial} : 2_026_010_101;
  _call(
    'records of an earlier version',
    'GET',
    _zone_path($MAIN_ZONE, '/records'),
    query => [version => $serial]
  );
  _call(
    'zone file of an earlier version',
    'GET',
    _zone_path($MAIN_ZONE, '/masterfile'),
    query => [version => $serial]
  );
  _call(
    'records of a version that does not exist',
    'GET',
    _zone_path($MAIN_ZONE, '/records'),
    query => [version => 1]
  );
  _call(
    'records of a version that is not a number',
    'GET',
    _zone_path($MAIN_ZONE, '/records'),
    query => [version => 'first']
  );
  _call('settings, zone name in upper case',       'GET', _zone_path(uc $MAIN_ZONE));
  _call('settings, zone name with a trailing dot', 'GET', _zone_path("$MAIN_ZONE."));
  return;
}

sub _records {
  my $zone = $MAIN_ZONE;
  my $path = _zone_path($zone, '/records');
  $REC->begin_group('v2-records');
  my $show  = sub { _call("zone file after: $_[0]", 'GET', _zone_path($zone, '/masterfile')) };
  my $patch = sub {
    my ($label, @changes) = @_;
    _call($label, 'PATCH', $path, json => \@changes);
    return $show->($label);
  };
  $patch->('add a record', { Name => "www2.$zone", Type => 'A', Data => '192.0.2.11' });
  $patch->(
    'add a record with a TTL and a comment',
    { Name => "www3.$zone", Type => 'A', TTL => 120, Data => '192.0.2.13', Comment => 'a comment' }
  );
  $patch->(
    'add a record at the zone name',
    { Name => $zone, Type => 'TXT', Data => '"added at apex"' }
  );
  $patch->(
    'add a record with a trailing dot in its name',
    { Name => "abs.$zone.", Type => 'A', Data => '192.0.2.14' }
  );
  $patch->(
    'add a record with a relative name',
    { Name => 'relative', Type => 'A', Data => '192.0.2.15' }
  );
  $patch->('add a record named @', { Name => q{@}, Type => 'TXT', Data => '"named at sign"' });
  $patch->(
    'add a second address for a name',
    { Name => "www2.$zone", Type => 'A', Data => '192.0.2.12' }
  );
  $patch->('add a record that exists', { Name => "www2.$zone", Type => 'A', Data => '192.0.2.12' });
  $patch->(
    'add a CNAME where an address exists',
    { Name => "www2.$zone", Type => 'CNAME', Data => "$zone." }
  );
  $patch->(
    'add a record with a lower-case type',
    { Name => "lower.$zone", Type => 'a', Data => '192.0.2.16' }
  );
  $patch->(
    'add two records in one request',
    { Name => "multi.$zone", Type => 'A',    Data => '192.0.2.17' },
    { Name => "multi.$zone", Type => 'AAAA', Data => '2001:db8::17' }
  );
  $patch->(
    'replace a record: remove, then add',
    { Remove => JSON::PP::true, Name => "www3.$zone", Type => 'A', Data => '192.0.2.13' },
    { Name   => "www3.$zone", Type => 'A', TTL => 600, Data => '192.0.2.20', Comment => 'replaced' }
  );
  $patch->(
    'remove one record by its data',
    { Remove => JSON::PP::true, Name => "www2.$zone", Type => 'A', Data => '192.0.2.11' }
  );
  $patch->(
    'remove every record of a name and type',
    { Remove => JSON::PP::true, Name => "multi.$zone", Type => 'AAAA' }
  );
  $patch->('remove every record of a name', { Remove => JSON::PP::true, Name => "multi.$zone" });
  $patch->(
    'remove a record that does not exist',
    { Remove => JSON::PP::true, Name => "nothing.$zone", Type => 'A', Data => '192.0.2.250' }
  );
  $patch->(
    'add with Remove set to false',
    { Remove => JSON::PP::false, Name => "kept.$zone", Type => 'A', Data => '192.0.2.18' }
  );
  $patch->(
    'set the serial number',
    { Remove => JSON::PP::true, Name => $zone, Type => 'SOA' },
    {
      Name => $zone,
      Type => 'SOA',
      TTL  => 3600,
      Data => "ns1.$zone. hostmaster.$zone. 2030010101 7200 900 1209600 3600"
    }
  );

  _call('add a record with bad data',
    'PATCH', $path, json => [{ Name => "bad.$zone", Type => 'A', Data => 'not-an-address' }]);
  _call('add a record without data', 'PATCH', $path,
    json => [{ Name => "bad.$zone", Type => 'A' }]);
  _call('add a record without a type',
    'PATCH', $path, json => [{ Name => "bad.$zone", Data => '192.0.2.30' }]);
  _call('add a record without a name',
    'PATCH', $path, json => [{ Type => 'A', Data => '192.0.2.30' }]);
  _call('add a record outside the zone',
    'PATCH', $path, json => [{ Name => 'host.example.net', Type => 'A', Data => '192.0.2.30' }]);
  _call('add a record of an unknown type',
    'PATCH', $path, json => [{ Name => "bad.$zone", Type => 'BOGUS', Data => 'data' }]);
  _call(
    'a good and a bad change together',
    'PATCH', $path,
    json => [
      { Name => "good.$zone", Type => 'A', Data => '192.0.2.31' },
      { Name => "bad.$zone",  Type => 'A', Data => 'not-an-address' }
    ]
  );
  _call(
    'add a record to an unknown zone',
    'PATCH',
    _zone_path($UNKNOWN, '/records'),
    json => [{ Name => "www.$UNKNOWN", Type => 'A', Data => '192.0.2.30' }]
  );
  _call(
    'add a record to a secondary zone',
    'PATCH',
    _zone_path($SECONDARY_ZONE, '/records'),
    json => [{ Name => "www.$SECONDARY_ZONE", Type => 'A', Data => '192.0.2.30' }]
  );
  $show->('refused changes');

  my $records = _decoded(_call('records before replacing them all', 'GET', $path)) // [];
  my @kept    = grep { $_->{Name} !~ /\A(?:www\d|kept|relative|lower)[.]/ } @{$records};
  _call('replace every record', 'PUT', $path, json => \@kept);
  _call('records after replacing them all', 'GET', $path);
  _call('replace every record with a list that has no SOA',
    'PUT', $path, json => [grep { $_->{Type} ne 'SOA' } @kept]);
  $show->('a list without SOA');
  return;
}

sub _record_types {
  $REC->begin_group('v2-record-types');
  for my $probe (record_type_probes()) {
    my ($type, $data) = @{$probe};
    my $name = 'probe-' . lc($type) . ".$TYPES_ZONE";
    _call(
      "add a $type record",
      'PATCH',
      _zone_path($TYPES_ZONE, '/records'),
      json => [{ Name => $name, Type => $type, Data => $data }]
    );
  }
  _call('records with every accepted type',   'GET', _zone_path($TYPES_ZONE, '/records'));
  _call('zone file with every accepted type', 'GET', _zone_path($TYPES_ZONE, '/masterfile'));
  return;
}

sub _update_host {
  my $host = "dyn.$MAIN_ZONE";
  $REC->begin_group('v2-updatehost');
  my $show = sub { _call("zone file after: $_[0]", 'GET', _zone_path($MAIN_ZONE, '/masterfile')) };
  my $send = sub {
    my ($label, @pairs) = @_;
    return _call($label, 'POST', '/updatehost', query => \@pairs);
  };
  $send->('create a host', name => $host, ip => '192.0.2.77');
  $show->('create');
  $send->('change a host to two addresses', name => $host, ip => '192.0.2.78,2001:db8::78');
  $show->('two addresses');
  $send->(
    'change a host, with a TTL and a comment',
    name    => $host,
    ip      => '192.0.2.79',
    ttl     => 120,
    comment => 'dynamic'
  );
  $show->('TTL and comment');
  $send->('delete a host with an empty address', name => $host, ip => q{});
  $show->('empty address');
  $send->('create a host again', name => $host, ip => '192.0.2.80');
  $send->('delete a host without an address', name => $host);
  $show->('no address');
  $send->('host with the v1 parameter names', host => $host,          data => '192.0.2.81');
  $send->('host in an unknown zone',          name => "dyn.$UNKNOWN", ip   => '192.0.2.77');

  # No host with a bad address: 9.1 build 117 dropped the connection on one and stopped
  # listening until its service was restarted.
  $send->('no host', ip => '192.0.2.77');
  _call(
    'host parameters as a form', 'POST',
    '/updatehost',               form => [name => $host, ip => '192.0.2.82']
  );
  $show->('refused host updates');
  $send->('delete the host', name => $host);
  return;
}

sub _suspend {
  $REC->begin_group('v2-suspend');
  _call('suspend a zone',                'POST', _zone_path($MAIN_ZONE, '/suspend'));
  _call('zone list, one zone suspended', 'GET',  '/zones');
  _call('suspended zones',              'GET', '/zones', query => [suspended => 'true']);
  _call('settings of a suspended zone', 'GET', _zone_path($MAIN_ZONE));
  _call('state of a suspended zone',    'GET', _zone_path($MAIN_ZONE, '/state'));
  _call('records of a suspended zone',  'GET', _zone_path($MAIN_ZONE, '/records'), body => 'omit');
  _call('suspend a suspended zone',            'POST', _zone_path($MAIN_ZONE, '/suspend'));
  _call('resume a zone',                       'POST', _zone_path($MAIN_ZONE, '/resume'));
  _call('resume a zone that is not suspended', 'POST', _zone_path($MAIN_ZONE, '/resume'));
  _call('settings of a resumed zone',          'GET',  _zone_path($MAIN_ZONE));
  _call('suspend through the settings',
    'PUT', _zone_path($MAIN_ZONE), json => { Type => 'Primary', Suspended => JSON::PP::true });
  _call('settings after suspending through them', 'GET', _zone_path($MAIN_ZONE));
  _call('settings without Suspended', 'PUT', _zone_path($MAIN_ZONE), json => { Type => 'Primary' });
  _call('settings after leaving Suspended out', 'GET',  _zone_path($MAIN_ZONE));
  _call('suspend an unknown zone',              'POST', _zone_path($UNKNOWN,        '/suspend'));
  _call('resume an unknown zone',               'POST', _zone_path($UNKNOWN,        '/resume'));
  _call('suspend a secondary zone',             'POST', _zone_path($SECONDARY_ZONE, '/suspend'));
  _call('resume a secondary zone',              'POST', _zone_path($SECONDARY_ZONE, '/resume'));
  return;
}

sub _dnssec {
  my $zone = $JSON_ZONE;
  my $keys = _zone_path($zone, '/dnsseckeys');
  $REC->begin_group('v2-dnssec');
  _call('keys of a zone without keys', 'GET', $keys);
  _call(
    'sign a zone without keys',
    'POST',
    _zone_path($zone, '/dnssecsign'),
    query => [expire => 30]
  );
  _call('DS records of a zone without keys', 'GET', _zone_path($zone, '/dnssecds'));
  my @attempts = (
    [
      'capture-ksk',
      { Algorithm => 'RSASHA256', KeySize => 2048, Type => 'KSK', Notes => 'capture' }
    ],
    ['capture-zsk',          { Algorithm => 'RSASHA256',       KeySize => 1024, Type => 'ZSK' }],
    ['capture-ecdsa',        { Algorithm => 'ECDSAP256SHA256', KeySize => 256,  Type => 'KSK' }],
    ['capture-ecdsa-nosize', { Algorithm => 'ECDSAP256SHA256', Type    => 'ZSK' }],
    ['capture-ed25519',      { Algorithm => 'ED25519',         Type    => 'ZSK' }],
    ['capture-sha1',         { Algorithm => 'RSASHA1',         KeySize => 1024, Type => 'ZSK' }],
    ['capture-number',       { Algorithm => 8,                 KeySize => 2048, Type => 'ZSK' }],
    ['capture-notype',       { Algorithm => 'RSASHA256',       KeySize => 2048 }],
    ['capture-nosize',       { Algorithm => 'RSASHA256',       Type    => 'ZSK' }],
    ['capture-empty',        {}],
  );
  for my $attempt (@attempts) {
    my ($id, $key) = @{$attempt};
    _call("create key $id", 'PUT', "$keys/$id", json => $key);
  }
  _call(
    'create a key whose ID exists, with other settings',
    'PUT',
    "$keys/capture-zsk",
    json => {
      Algorithm => 'RSASHA256',
      KeySize   => 2048,
      Type      => 'KSK',
      Notes     => 'changed',
      NoSign    => JSON::PP::true
    }
  );
  _call('keys',                         'GET', $keys);
  _call('one key',                      'GET', "$keys/capture-ksk");
  _call('one key, ID in upper case',    'GET', "$keys/CAPTURE-KSK");
  _call('an unknown key',               'GET', "$keys/capture-nothing");
  _call('settings of a zone with keys', 'GET', _zone_path($zone));
  _call('sign the zone', 'POST', _zone_path($zone, '/dnssecsign'), query => [expire => 30]);
  _call('sign without an expiry',     'POST', _zone_path($zone, '/dnssecsign'));
  _call('records of a signed zone',   'GET',  _zone_path($zone, '/records'));
  _call('zone file of a signed zone', 'GET',  _zone_path($zone, '/masterfile'));
  _call('DS records',                 'GET',  _zone_path($zone, '/dnssecds'));
  _call("DS records, digest $_", 'GET', _zone_path($zone, '/dnssecds'), query => [digest => $_])
    for 1, 2, 4, 3;
  _call('state of a signed zone',  'GET', _zone_path($zone,    '/state'));
  _call('keys of an unknown zone', 'GET', _zone_path($UNKNOWN, '/dnsseckeys'));
  _call(
    'sign an unknown zone',
    'POST',
    _zone_path($UNKNOWN, '/dnssecsign'),
    query => [expire => 30]
  );
  _call(
    'sign a secondary zone',
    'POST',
    _zone_path($SECONDARY_ZONE, '/dnssecsign'),
    query => [expire => 30]
  );
  _call('delete a key',            'DELETE', "$keys/capture-zsk");
  _call('delete an unknown key',   'DELETE', "$keys/capture-nothing");
  _call('keys after deleting one', 'GET',    $keys);
  my $remaining = _decoded(_call('keys, to delete the rest', 'GET', $keys)) // [];
  _call("delete key $_->{ID}", 'DELETE', "$keys/$_->{ID}") for @{$remaining};
  _call('records after deleting every key', 'GET', _zone_path($zone, '/records'), body => 'omit');
  return;
}

sub _options {
  $REC->begin_group('v2-options');
  my $options = _decoded(_call('options', 'GET', '/options', body => 'omit')) // {};
  my $lines   = $options->{Log_ActiveLog_Lines}                               // 100;
  my $value   = sub {
    my ($label) = @_;
    my $now = _decoded(_call('read', 'GET', '/options', record => 0)) // {};
    return _call(
      "$label: the value is " . ($now->{Log_ActiveLog_Lines} // 'missing'), 'GET',
      '/options',                                                           body => 'omit'
    );
  };
  _call('change one option', 'PATCH', '/options', json => { Log_ActiveLog_Lines => $lines + 1 });
  $value->('after changing one option');
  _call('change it back', 'PATCH', '/options', json => { Log_ActiveLog_Lines => $lines });
  $value->('after changing it back');
  _call('an unknown option', 'PATCH', '/options', json => { No_Such_Option => 1 });
  $value->('after the refused changes');

  my $blocking = _call('IP blocking', 'GET', '/ipblock');
  _call('send the IP blocking settings back', 'PUT', '/ipblock', json => $blocking->decoded_content)
    if $blocking->is_success;
  my $plugins = _call('plug-ins', 'GET', '/plugins');
  _call('send the plug-in settings back', 'PUT', '/plugins', json => $plugins->decoded_content)
    if $plugins->is_success;
  return;
}

sub _methods {
  $REC->begin_group('v2-methods');
  _call('path in upper case',         'GET', '/ZONES');
  _call('path with a trailing slash', 'GET', '/zones/');
  _call(
    'compressed answer', 'GET', '/statistics',
    headers => ['Accept-Encoding' => 'gzip'],
    body    => 'omit'
  );
  return;
}

sub _errors {
  $REC->begin_group('v2-errors');
  _call('settings of an unknown zone',  'GET',    _zone_path($UNKNOWN));
  _call('records of an unknown zone',   'GET',    _zone_path($UNKNOWN, '/records'));
  _call('zone file of an unknown zone', 'GET',    _zone_path($UNKNOWN, '/masterfile'));
  _call('state of an unknown zone',     'GET',    _zone_path($UNKNOWN, '/state'));
  _call('versions of an unknown zone',  'GET',    _zone_path($UNKNOWN, '/versions'));
  _call('delete an unknown zone',       'DELETE', _zone_path($UNKNOWN));
  _call('settings of a bad zone name',  'GET',    '/zones/not%20a%20zone%20name!');
  _call('an unknown part of a zone',    'GET',    _zone_path($MAIN_ZONE, '/nosuch'));
  _call('a path that does not exist',   'GET',    '/nosuch');
  return;
}

# The zone file counterpart of the record type probes. It runs last because a zone file
# has stopped a server before, and a stop here costs only the clean-up.
sub _zone_file_types {
  my $zone = $FILE_TYPES_ZONE;
  $REC->begin_group('v2-zone-file-types');
  _call('create the zone for a zone file with every type', 'PUT', _zone_path($zone), json => {});
  _call(
    'send a zone file with every type',
    'PUT',
    _zone_path($zone, '/masterfile'),
    text => typed_zone_text($zone)
  );
  _call('zone file with every type, as stored',     'GET',    _zone_path($zone, '/masterfile'));
  _call('records of the zone file with every type', 'GET',    _zone_path($zone, '/records'));
  _call("delete $zone",                             'DELETE', _zone_path($zone));
  return;
}

sub _recorded_clean_up {
  $REC->begin_group('v2-cleanup');
  _call('empty the zone groups while one has a zone', 'PUT',    '/zonegroups', json => []);
  _call('zone groups after the refused change',       'GET',    '/zonegroups');
  _call("delete $_",                                  'DELETE', _zone_path($_))
    for $MAIN_ZONE, $GROUP_ZONE, $SECONDARY_ZONE, $IDN_ZONE, $TYPES_ZONE, $JSON_ZONE;
  _call('delete a zone that was just deleted', 'DELETE', _zone_path($MAIN_ZONE));
  $REC->end_group;
  clean_up();
  $REC->begin_group('v2-cleanup-end');
  _call('zone list at the end',       'GET', '/zones');
  _call('zone group list at the end', 'GET', '/zonegroups');
  return;
}

# The same zone and server state read through both APIs, on a server that has both:
# the reference for translating between them.
sub run_side_by_side {
  my ($rec, $prefix) = @_;
  ($REC, $PREFIX) = ($rec, $prefix);
  my $zone = $CROSS_ZONE;
  my $v1   = sub {
    my ($label, $command, @pairs) = @_;
    return $REC->request("v1: $label", 'GET', "/$command", (@pairs ? (query => \@pairs) : ()));
  };
  my $v2 = sub { my ($label, @rest) = @_; return _call("v2: $label", @rest) };
  clean_up();

  $REC->begin_group('both-zone');
  $REC->request(
    'v1: create a primary zone', 'POST',
    '/updatezone',               form => [zone => $zone, data => zone_text($zone)]
  );
  $v1->('zone file', 'getzone', zone => $zone);
  $v2->('zone file', 'GET', _zone_path($zone, '/masterfile'));
  $v2->('records',   'GET', _zone_path($zone, '/records'));
  $v2->('settings',  'GET', _zone_path($zone));
  $v1->('zone status', 'zonestatus', zone => $zone);
  $v2->('state', 'GET', _zone_path($zone, '/state'));
  $v1->('versions', 'zoneversions', zone => $zone);
  $v2->('versions', 'GET', _zone_path($zone, '/versions'));
  $v1->('zone list as XML',  'zonelist', format => 'xml');
  $v1->('zone list as text', 'zonelist', format => 'text');
  $v2->('zone list', 'GET', '/zones');

  $REC->begin_group('both-changes');
  $REC->request(
    'v1: add a record with a comment',
    'POST',
    '/addrecord',
    form => [
      zone    => $zone,
      name    => 'viav1',
      type    => 'A',
      data    => '192.0.2.101',
      ttl     => 120,
      comment => 'from v1'
    ]
  );
  $v2->('records after a v1 change', 'GET', _zone_path($zone, '/records'));
  $v2->(
    'add a record with a comment',
    'PATCH',
    _zone_path($zone, '/records'),
    json => [
      {
        Name    => "viav2.$zone",
        Type    => 'A',
        TTL     => 120,
        Data    => '192.0.2.102',
        Comment => 'from v2'
      }
    ]
  );
  $v1->('zone file after a v2 change', 'getzone', zone => $zone);
  $v2->('suspend', 'POST', _zone_path($zone, '/suspend'));
  $v1->('zone list as XML, suspended through v2', 'zonelist',   format => 'xml');
  $v1->('zone status, suspended through v2',      'zonestatus', zone   => $zone);
  $v1->('resume',                                 'resumezone', zone   => $zone);
  $v2->('settings, resumed through v1', 'GET', _zone_path($zone));

  $REC->begin_group('both-zonegroups');
  my $added = $v1->('add a zone group', 'addzonegroup', name => $GROUP_NAME);
  my ($id) = ($added->decoded_content // q{}) =~ /(\d+)/;
  $v2->('zone groups', 'GET', '/zonegroups');
  $v1->('zone group list as XML', 'zonegrouplist', format => 'xml');
  if (defined $id) {
    $v2->(
      'put the zone in the group',
      'PUT', _zone_path($zone), json => { Type => 'Primary', Group => $id + 0 }
    );
    $v1->('zone list of the group, as XML', 'zonelist', format => 'xml', zonegroup => $id);
    $v2->('zone list of the group', 'GET', '/zones', query => [group => $id]);
  }

  $REC->begin_group('both-server');
  $v1->('status as XML',  'status', format => 'xml');
  $v1->('status as text', 'status', format => 'text');
  $v2->('statistics', 'GET', '/statistics');
  $v1->('configuration', 'getconfig');
  $v2->('options', 'GET', '/options');

  $REC->begin_group('both-cleanup');
  $v2->('delete the zone', 'DELETE', _zone_path($zone));
  $v1->('remove the zone group', 'removezonegroup', id => $id) if defined $id;
  $REC->end_group;
  clean_up();
  return;
}

# Where each API answers, which changes with the v. 1 compatibility option.
sub record_layout {
  my ($rec, $group) = @_;
  $rec->begin_group($group);
  for my $path (
    q{/},        '/index.html',  '/v2/',    '/v2/index.html', '/zones', '/v2/zones',
    '/zonelist', '/v2/zonelist', '/status', '/getconfig'
    )
  {
    $rec->request("GET $path", 'GET', $path, body => 'omit');
  }
  for my $path ('/swagger.json', '/v2/swagger.json') {
    my $response = $rec->request("GET $path", 'GET', $path, body => 'omit');
    my $title    = (eval { $JSON->decode($response->content) } // {})->{info}{title}
      // 'no API definition';
    my $base = (eval { $JSON->decode($response->content) } // {})->{basePath} // 'none';
    $rec->request("$path is '$title', basePath $base", 'GET', $path, body => 'omit');
  }
  return;
}

# Switches the option through whichever path has the options, then waits for the API to
# answer again, since changing it restarts the listener. Returns true when it took effect.
sub set_v1_compatibility {
  my ($rec, $prefix, $enable) = @_;
  $rec->begin_group($enable ? 'v1-compatibility-on' : 'v1-compatibility-off');
  my @prefixes = defined $prefix ? ($prefix) : ('/v2', q{});
  for my $try (@prefixes) {
    my $response = $rec->request(
      'switch the v. 1 compatibility option',
      'PATCH', "$try/options",
      json     => { HTTPAPI_EnableV1 => $enable ? JSON::PP::true : JSON::PP::false },
      tolerate => 1
    );
    last if $response->is_success;
  }
  for my $attempt (1 .. 30) {
    sleep 1;
    for my $try ('/v2', q{}) {
      my $response = $rec->request('wait', 'GET', "$try/options", record => 0, tolerate => 1);
      next if !$response->is_success;
      my $options = eval { $JSON->decode($response->content) } // {};
      return 1 if !!$options->{HTTPAPI_EnableV1} == !!$enable;
    }
  }
  return 0;
}

1;
