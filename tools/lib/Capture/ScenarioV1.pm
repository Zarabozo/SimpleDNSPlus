package Capture::ScenarioV1;

# Exercises every command of the HTTP API v. 1, on any server version. Commands a version
# does not have are sent anyway: its refusal is part of what we want on record.

use 5.014;
use strict;
use warnings;

use Capture::Data qw(
  $MAIN_ZONE $GROUP_ZONE $SECONDARY_ZONE $IDN_ZONE $TYPES_ZONE $FILE_TYPES_ZONE @ALL_ZONES
  $GROUP_NAME $SECOND_GROUP_NAME $RENAMED_GROUP_NAME $PRIMARY_IP
  zone_text minimal_zone_text typed_zone_text record_type_probes
);

our $VERSION = '0.001';

my $ALIAS_ZONE = 'capture-alias.test';
my $BODY_ZONE  = 'capture-body.test';
my $UNKNOWN    = 'nonexistent.test';

sub run {
  my ($rec) = @_;
  clean_up($rec);
  _home($rec);
  _status($rec);
  _lists($rec, 'v1-empty-lists');
  my @groups = _zone_groups($rec);
  _create_zones($rec, $groups[0]);
  _lists($rec, 'v1-zone-lists', $groups[0]);
  _zone_details($rec);
  _records($rec);
  _record_types($rec);
  _zone_file_types($rec);
  _update_host($rec);
  _suspend($rec);
  _aliases($rec);
  _versions($rec);
  _misc($rec);
  _methods($rec);
  _errors($rec);
  _recorded_clean_up($rec, @groups);
  $rec->end_group;
  return;
}

sub _get {
  my ($rec, $label, $command, @pairs) = @_;
  return $rec->request($label, 'GET', "/$command", (@pairs ? (query => \@pairs) : ()));
}

sub _post {
  my ($rec, $label, $command, @pairs) = @_;
  return $rec->request($label, 'POST', "/$command", form => \@pairs);
}

# Removes whatever an earlier run left behind, without recording it. Group names are
# matched in any case because 5.3 stores them in lower case.
sub clean_up {
  my ($rec) = @_;
  for my $zone (@ALL_ZONES) {
    $rec->request('clean', 'GET', '/removezone', query => [zone => $zone], record => 0);
  }
  my $list =
    $rec->request('clean', 'GET', '/zonegrouplist', query => [format => 'xml'], record => 0);
  return if !$list->is_success;
  my $xml = $list->decoded_content // q{};
  while ($xml =~ /<zonegroup\b([^>]*)>/g) {
    my $attributes = $1;
    my ($id)       = $attributes =~ /\bid="(\d+)"/;
    my ($name)     = $attributes =~ /\bname="([^"]*)"/;
    next if !defined $id || ($name // q{}) !~ /\ACapture/i;
    $rec->request('clean', 'GET', '/removezonegroup', query => [id => $id], record => 0);
  }
  return;
}

sub _home {
  my ($rec) = @_;
  $rec->begin_group('v1-home');
  $rec->request('home page',                 'GET', q{/},            save_as => 'v1-home.html');
  $rec->request('home page as index.html',   'GET', '/index.html',   save_as => 'v1-index.html');
  $rec->request('API definition',            'GET', '/swagger.json', save_as => 'v1-swagger.json');
  $rec->request('no credentials',            'GET', '/zonelist',     auth    => 'none');
  $rec->request('wrong password',            'GET', '/zonelist',     auth    => 'bad');
  $rec->request('home page, no credentials', 'GET', q{/},            auth    => 'none');
  return;
}

sub _status {
  my ($rec) = @_;
  $rec->begin_group('v1-status');
  _get($rec, 'status, default format', 'status');
  _get($rec, 'status as text',         'status', format => 'text');
  _get($rec, 'status as XML',          'status', format => 'xml');
  $rec->request(
    'status as HTML', 'GET', '/status',
    query   => [format => 'html'],
    save_as => 'v1-status.html'
  );
  _get($rec, 'status as JSON, which v1 does not have', 'status', format => 'json');
  return;
}

# The zone and zone group lists in every format any version documents: 5.0 selects the
# format with listtype, later versions with format.
sub _lists {
  my ($rec, $group_name, $group_id) = @_;
  $rec->begin_group($group_name);
  _get($rec, 'zone list, default format', 'zonelist');
  _get($rec, "zone list, format=$_",      'zonelist', format   => $_) for qw(text xml);
  _get($rec, "zone list, listtype=$_",    'zonelist', listtype => $_)
    for qw(xml simple primary secondary extended);
  _get(
    $rec, 'zone list, both format=xml and listtype=simple', 'zonelist',
    format   => 'xml',
    listtype => 'simple'
  );
  for my $id (grep { defined } $group_id, 0, 99_999) {
    _get($rec, "zone list of group $id, format=xml", 'zonelist', format => 'xml', zonegroup => $id);
    _get(
      $rec, "zone list of group $id, listtype=xml", 'zonelist',
      listtype  => 'xml',
      zonegroup => $id
    );
    _get($rec, "zone list of group $id, as text", 'zonelist', zonegroup => $id);
  }
  _get($rec, 'zone group list, default format', 'zonegrouplist');
  _get($rec, "zone group list, format=$_", 'zonegrouplist', format => $_) for qw(text xml);
  return;
}

sub _zone_groups {
  my ($rec) = @_;
  $rec->begin_group('v1-zonegroups');
  my @ids;
  for my $name ($GROUP_NAME, $SECOND_GROUP_NAME) {
    my $response = _get($rec, "add zone group '$name'", 'addzonegroup', name => $name);
    my ($id) = ($response->decoded_content // q{}) =~ /\A\s*(\d+)\s*\z/;
    push @ids, $id if $response->is_success && defined $id;
  }
  _get($rec, 'add a zone group whose name exists', 'addzonegroup', name => $GROUP_NAME);
  _get($rec, 'add a zone group without a name', 'addzonegroup');
  _get(
    $rec, 'rename the second zone group', 'renamezonegroup',
    id   => $ids[1] // 2,
    name => $RENAMED_GROUP_NAME
  );
  _get(
    $rec, 'rename an unknown zone group', 'renamezonegroup',
    id   => 99_999,
    name => 'Capture nothing'
  );
  _get($rec, 'rename without a name',   'renamezonegroup', id     => $ids[1] // 2);
  _get($rec, 'zone group list as text', 'zonegrouplist',   format => 'text');
  _get($rec, 'zone group list as XML',  'zonegrouplist',   format => 'xml');

  # A group left behind by the duplicate-name request has to go too.
  my $list =
    _get($rec, 'zone group list as XML, for cleaning up', 'zonegrouplist', format => 'xml');
  my $xml   = $list->is_success ? $list->decoded_content // q{} : q{};
  my %known = map { $_ => 1 } @ids;
  while ($xml =~ /<zonegroup\b[^>]*\bid="(\d+)"/g) {
    push @ids, $1 if !$known{$1}++;
  }
  return @ids;
}

sub _create_zones {
  my ($rec, $group_id) = @_;
  $rec->begin_group('v1-zones-create');
  _post(
    $rec, 'create a primary zone', 'updatezone',
    zone => $MAIN_ZONE,
    data => zone_text($MAIN_ZONE)
  );
  _get($rec, 'zone file as stored', 'getzone', zone => $MAIN_ZONE);
  _post(
    $rec, 'send the same zone again', 'updatezone',
    zone => $MAIN_ZONE,
    data => zone_text($MAIN_ZONE)
  );
  _get($rec, 'zone file after the same data', 'getzone', zone => $MAIN_ZONE);
  _post(
    $rec, 'create a primary zone in a group',
    'updatezone',
    zone      => $GROUP_ZONE,
    zonegroup => $group_id // 1,
    data      => minimal_zone_text($GROUP_ZONE)
  );
  _post(
    $rec, 'create a secondary zone', 'updatezone',
    zone     => $SECONDARY_ZONE,
    masterip => $PRIMARY_IP
  );
  _post(
    $rec, 'create a zone with an internationalized name',
    'updatezone',
    zone => $IDN_ZONE,
    data => minimal_zone_text($IDN_ZONE)
  );
  _post(
    $rec, 'create the zone for record types',
    'updatezone',
    zone => $TYPES_ZONE,
    data => minimal_zone_text($TYPES_ZONE)
  );
  _post(
    $rec, 'create a zone from text that is not a zone file',
    'updatezone',
    zone => 'capture-bad.test',
    data => "this is not a zone file\r\n"
  );
  _post($rec, 'create a primary zone without data', 'updatezone', zone => 'capture-nodata.test');
  _post($rec, 'create a zone without a name', 'updatezone', data => minimal_zone_text($MAIN_ZONE));
  _post(
    $rec, 'create a secondary zone with a bad primary address',
    'updatezone',
    zone     => 'capture-bad.test',
    masterip => 'not-an-address'
  );
  return;
}

sub _zone_details {
  my ($rec) = @_;
  $rec->begin_group('v1-zone-details');
  for my $zone ($MAIN_ZONE, $GROUP_ZONE, $SECONDARY_ZONE, $IDN_ZONE) {
    _get($rec, "status of $zone",    'zonestatus', zone => $zone);
    _get($rec, "zone file of $zone", 'getzone',    zone => $zone);
  }
  _get($rec, 'zone file, name in upper case',       'getzone', zone => uc $MAIN_ZONE);
  _get($rec, 'zone file, name with a trailing dot', 'getzone', zone => "$MAIN_ZONE.");
  return;
}

sub _records {
  my ($rec) = @_;
  my $zone = $MAIN_ZONE;
  $rec->begin_group('v1-records');
  my $show = sub { _get($rec, "zone file after: $_[0]", 'getzone', zone => $zone) };
  my $add  = sub {
    my ($label, @pairs) = @_;
    _post($rec, $label, 'addrecord', zone => $zone, @pairs);
    return $show->($label);
  };
  $add->('add a record', name => 'www2', type => 'A', data => '192.0.2.11');
  $add->(
    'add a record with a TTL and a comment',
    name    => 'www3',
    type    => 'A',
    data    => '192.0.2.13',
    ttl     => 120,
    comment => 'a comment'
  );
  $add->('add a record at the zone name', name => q{@}, type => 'TXT', data => '"added at apex"');
  $add->(
    'add a record with an absolute name',
    name => "abs.$zone.",
    type => 'A',
    data => '192.0.2.14'
  );
  $add->(
    'add a record with a full name and no dot',
    name => "nodot.$zone",
    type => 'A',
    data => '192.0.2.15'
  );
  $add->('add a second address for a name',     name => 'www2',  type => 'A', data => '192.0.2.12');
  $add->('add a record that exists',            name => 'www2',  type => 'A', data => '192.0.2.12');
  $add->('add a CNAME where an address exists', name => 'www2',  type => 'CNAME', data => "$zone.");
  $add->('add a record with a lower-case type', name => 'lower', type => 'a', data => '192.0.2.16');

  _post(
    $rec, 'replace the records of a name and type',
    'updaterecord',
    zone    => $zone,
    name    => 'www2',
    type    => 'A',
    data    => '192.0.2.20',
    ttl     => 600,
    comment => 'replaced'
  );
  $show->('replace');
  _post(
    $rec, 'replace records that do not exist', 'updaterecord',
    zone => $zone,
    name => 'new',
    type => 'A',
    data => '192.0.2.21'
  );
  $show->('replace nothing');

  _post(
    $rec, 'remove one record by its data',
    'removerecord',
    zone => $zone,
    name => 'www3',
    type => 'A',
    data => '192.0.2.13'
  );
  _post(
    $rec, 'remove every record of a name and type', 'removerecord',
    zone => $zone,
    name => 'www2',
    type => 'A'
  );
  _post(
    $rec, 'remove a record that does not exist',
    'removerecord',
    zone => $zone,
    name => 'nothing',
    type => 'A',
    data => '192.0.2.250'
  );
  _post($rec, 'remove without a type', 'removerecord', zone => $zone, name => 'new');
  $show->('removals');

  _post(
    $rec, 'add a record with bad data', 'addrecord',
    zone => $zone,
    name => 'bad',
    type => 'A',
    data => 'not-an-address'
  );
  _post($rec, 'add a record without data', 'addrecord', zone => $zone, name => 'bad', type => 'A');
  _post(
    $rec, 'add a record without a type', 'addrecord',
    zone => $zone,
    name => 'bad',
    data => '192.0.2.30'
  );
  _post(
    $rec, 'add a record with a bad TTL', 'addrecord',
    zone => $zone,
    name => 'bad',
    type => 'A',
    data => '192.0.2.30',
    ttl  => 'soon'
  );
  _post(
    $rec, 'add a record outside the zone', 'addrecord',
    zone => $zone,
    name => 'host.example.net.',
    type => 'A',
    data => '192.0.2.30'
  );
  _post(
    $rec, 'add a record to an unknown zone', 'addrecord',
    zone => $UNKNOWN,
    name => 'www',
    type => 'A',
    data => '192.0.2.30'
  );
  _post(
    $rec, 'add a record to a secondary zone',
    'addrecord',
    zone => $SECONDARY_ZONE,
    name => 'www',
    type => 'A',
    data => '192.0.2.30'
  );
  $show->('refused additions');
  return;
}

sub _record_types {
  my ($rec) = @_;
  $rec->begin_group('v1-record-types');
  for my $probe (record_type_probes()) {
    my ($type, $data) = @{$probe};
    _post(
      $rec, "add a $type record", 'addrecord',
      zone => $TYPES_ZONE,
      name => 'probe-' . lc $type,
      type => $type,
      data => $data
    );
  }
  _get($rec, 'zone file with every accepted type', 'getzone', zone => $TYPES_ZONE);
  return;
}

# A server accepts a zone file that has records it does not know, and what it does with
# them shows only when the file is read back, or after the next record command.
sub _zone_file_types {
  my ($rec) = @_;
  my $zone = $FILE_TYPES_ZONE;
  $rec->begin_group('v1-zone-file-types');
  _post(
    $rec, 'send a zone file with every type',
    'updatezone',
    zone => $zone,
    data => typed_zone_text($zone)
  );
  _get($rec, 'zone file with every type, as stored', 'getzone', zone => $zone);
  _post(
    $rec, 'add a record to that zone',
    'addrecord',
    zone => $zone,
    name => 'touch',
    type => 'A',
    data => '192.0.2.72'
  );
  _get($rec, 'zone file with every type, after a record command', 'getzone',    zone => $zone);
  _get($rec, "remove $zone",                                      'removezone', zone => $zone);
  return;
}

sub _update_host {
  my ($rec) = @_;
  my $host = "dyn.$MAIN_ZONE";
  $rec->begin_group('v1-updatehost');
  my $show = sub { _get($rec, "zone file after: $_[0]", 'getzone', zone => $MAIN_ZONE) };
  _get($rec, 'create a host', 'updatehost', host => $host, data => '192.0.2.77');
  $show->('create');
  _get(
    $rec, 'change a host to an IPv6 address', 'updatehost',
    host => $host,
    data => '2001:db8::77'
  );
  $show->('IPv6');
  _get(
    $rec, 'change a host, with a comment', 'updatehost',
    host    => $host,
    data    => '192.0.2.78',
    comment => 'dynamic'
  );
  $show->('comment');
  _get($rec, 'delete a host with empty data', 'updatehost', host => $host, data => q{});
  $show->('empty data');
  _get($rec, 'create a host again', 'updatehost', host => $host, data => '192.0.2.79');
  _get($rec, 'delete a host without data', 'updatehost', host => $host);
  $show->('no data');
  _get($rec, 'host in an unknown zone', 'updatehost', host => "dyn.$UNKNOWN", data => '192.0.2.77');

  # 9.1 build 117 drops the connection and stops listening on a bad address (seen through
  # the API v. 2), so it is spared here.
  _get($rec, 'host with a bad address', 'updatehost', host => $host, data => 'not-an-address')
    if $rec->product_version < 9;
  _get($rec, 'no host', 'updatehost', data => '192.0.2.77');
  return;
}

sub _suspend {
  my ($rec) = @_;
  $rec->begin_group('v1-suspend');
  _get($rec, 'suspend a zone',                              'suspendzone', zone     => $MAIN_ZONE);
  _get($rec, 'zone list as XML, one zone suspended',        'zonelist',    format   => 'xml');
  _get($rec, 'zone list as text, one zone suspended',       'zonelist',    format   => 'text');
  _get($rec, 'zone list, listtype=xml, one zone suspended', 'zonelist',    listtype => 'xml');
  _get($rec, 'zone list, listtype=extended, one zone suspended', 'zonelist',
    listtype => 'extended');
  _get($rec, 'status of a suspended zone',          'zonestatus',  zone => $MAIN_ZONE);
  _get($rec, 'zone file of a suspended zone',       'getzone',     zone => $MAIN_ZONE);
  _get($rec, 'suspend a suspended zone',            'suspendzone', zone => $MAIN_ZONE);
  _get($rec, 'resume a zone',                       'resumezone',  zone => $MAIN_ZONE);
  _get($rec, 'resume a zone that is not suspended', 'resumezone',  zone => $MAIN_ZONE);
  _get($rec, 'status of a resumed zone',            'zonestatus',  zone => $MAIN_ZONE);
  _get($rec, 'suspend an unknown zone',             'suspendzone', zone => $UNKNOWN);
  _get($rec, 'resume an unknown zone',              'resumezone',  zone => $UNKNOWN);
  _get($rec, 'suspend without a zone',              'suspendzone');
  return;
}

sub _aliases {
  my ($rec) = @_;
  $rec->begin_group('v1-aliases');
  _get($rec, 'add an alias zone', 'addaliaszone', zone => $ALIAS_ZONE, aliasfor => $MAIN_ZONE);
  _get($rec, 'alias zone list, default format', 'aliaszonelist', zone => $MAIN_ZONE);
  _get($rec, "alias zone list, format=$_",      'aliaszonelist', zone => $MAIN_ZONE, format => $_)
    for qw(text xml);
  _get(
    $rec, 'alias zone list, asked by the alias', 'aliaszonelist',
    zone   => $ALIAS_ZONE,
    format => 'xml'
  );
  _get($rec, 'zone list as XML, with an alias zone', 'zonelist',   format => 'xml');
  _get($rec, 'zone file of an alias zone',           'getzone',    zone   => $ALIAS_ZONE);
  _get($rec, 'status of an alias zone',              'zonestatus', zone   => $ALIAS_ZONE);
  _get(
    $rec, 'add an alias zone that exists', 'addaliaszone',
    zone     => $ALIAS_ZONE,
    aliasfor => $MAIN_ZONE
  );
  _get(
    $rec, 'add an alias for an unknown zone', 'addaliaszone',
    zone     => 'capture-bad.test',
    aliasfor => $UNKNOWN
  );
  _get($rec, 'alias zone list of an unknown zone', 'aliaszonelist', zone => $UNKNOWN);
  _get($rec, 'remove the alias zone',              'removezone',    zone => $ALIAS_ZONE);
  return;
}

sub _versions {
  my ($rec) = @_;
  $rec->begin_group('v1-versions');
  my $list    = _get($rec, 'stored versions of a zone', 'zoneversions', zone => $MAIN_ZONE);
  my @serials = $list->is_success ? ($list->decoded_content // q{}) =~ /\bserial="(\d+)"/gi : ();
  _get(
    $rec, 'an earlier version of a zone', 'getzoneversion',
    zone   => $MAIN_ZONE,
    serial => $serials[-1] // 2_026_010_101
  );
  _get($rec, 'a version that does not exist', 'getzoneversion', zone => $MAIN_ZONE, serial => 1);
  _get($rec, 'a version without a serial',         'getzoneversion', zone => $MAIN_ZONE);
  _get($rec, 'stored versions of an unknown zone', 'zoneversions',   zone => $UNKNOWN);
  return;
}

sub _misc {
  my ($rec) = @_;
  $rec->begin_group('v1-misc');
  _get($rec, 'clear the cache',                     'clearcache');
  _get($rec, 'reload every zone',                   'reloadall');
  _get($rec, 'reload one zone',                     'loadzone', zone => $MAIN_ZONE);
  _get($rec, 'reload an unknown zone',              'loadzone', zone => $UNKNOWN);
  _get($rec, 'configuration',                       'getconfig');
  _get($rec, 'plug-in state without a plug-in',     'pluginstate');
  _get($rec, 'state of an unknown plug-in',         'pluginstate',     name => 'No such plug-in');
  _get($rec, 'configuration of an unknown plug-in', 'getpluginconfig', name => 'No such plug-in');
  _get(
    $rec,              'configuration of an unknown plug-in id',
    'getpluginconfig', id => '00000000-0000-0000-0000-000000000000'
  );
  return;
}

# Which request shapes each version takes: 5.x documents GET for most commands and a form
# POST for those with data; 6.0 documents POST with the parameters in the URL.
#
# Only GET and POST are tried. An OPTIONS request made 5.3 build 104 drop the connection
# and stop listening until its service was restarted (5.0 and 5.2 answer 400 to OPTIONS,
# PUT and DELETE).
sub _methods {
  my ($rec) = @_;
  my $zone = $MAIN_ZONE;
  $rec->begin_group('v1-methods');
  $rec->request('POST without a body', 'POST', '/clearcache');
  $rec->request('POST with a form, for a list', 'POST', '/zonelist', form => [format => 'xml']);
  $rec->request('GET for a command with data',
    'GET', '/addrecord',
    query => [zone => $zone, name => 'viaget', type => 'A', data => '192.0.2.40']);
  $rec->request('POST with the parameters in the URL',
    'POST', '/addrecord',
    query => [zone => $zone, name => 'viaquery', type => 'A', data => '192.0.2.41']);
  $rec->request(
    'POST with parameters split between URL and form', 'POST', '/addrecord',
    query => [zone => $zone, name => 'viaboth'],
    form  => [type => 'A',   data => '192.0.2.42']
  );
  $rec->request(
    'zone data as a text body', 'POST', '/updatezone',
    query => [zone => $BODY_ZONE],
    text  => minimal_zone_text($BODY_ZONE)
  );
  _get($rec, 'zone file sent as a text body', 'getzone', zone => $BODY_ZONE);
  $rec->request(
    'zone data in the URL', 'GET',
    '/updatezone',          query => [zone => $BODY_ZONE, data => minimal_zone_text($BODY_ZONE)]
  );
  $rec->request('remove a zone with a form POST',
    'POST', '/removezone', form => [zone => $BODY_ZONE]);
  $rec->request('suspend with POST and URL parameters',
    'POST', '/suspendzone', query => [zone => $zone]);
  $rec->request('resume with a form POST',       'POST', '/resumezone', form => [zone => $zone]);
  $rec->request('command in upper case',         'GET',  '/ZONELIST');
  $rec->request('command with a trailing slash', 'GET',  '/zonelist/');
  _get($rec, 'zone file after the method checks', 'getzone', zone => $zone);
  return;
}

sub _errors {
  my ($rec) = @_;
  $rec->begin_group('v1-errors');
  _get($rec, 'zone file without a zone',          'getzone');
  _get($rec, 'zone file of an unknown zone',      'getzone',    zone => $UNKNOWN);
  _get($rec, 'zone file of a bad zone name',      'getzone',    zone => 'not a zone name!');
  _get($rec, 'status of an unknown zone',         'zonestatus', zone => $UNKNOWN);
  _get($rec, 'remove an unknown zone',            'removezone', zone => $UNKNOWN);
  _get($rec, 'remove without a zone',             'removezone');
  _get($rec, 'remove an unknown zone group',      'removezonegroup', id => 99_999);
  _get($rec, 'remove a zone group with a bad id', 'removezonegroup', id => 'first');
  _get($rec, 'a command that does not exist',     'nosuchcommand');
  return;
}

sub _recorded_clean_up {
  my ($rec, @group_ids) = @_;
  $rec->begin_group('v1-cleanup');
  _get($rec, "remove $_", 'removezone', zone => $_)
    for $MAIN_ZONE, $SECONDARY_ZONE, $IDN_ZONE, $TYPES_ZONE;
  _get($rec, 'remove a zone group that still has a zone', 'removezonegroup', id => $group_ids[0])
    if @group_ids;
  _get($rec, 'zone list after removing a group with a zone', 'zonelist',   format => 'xml');
  _get($rec, "remove $GROUP_ZONE",                           'removezone', zone   => $GROUP_ZONE);
  _get($rec, "remove zone group $_", 'removezonegroup', id => $_) for @group_ids[1 .. $#group_ids];
  _get($rec, 'zone list at the end',       'zonelist',      format => 'xml');
  _get($rec, 'zone group list at the end', 'zonegrouplist', format => 'xml');
  $rec->end_group;
  clean_up($rec);
  return;
}

1;
