package Capture::Module::Hosts;

# What the module asks a server to set and remove the addresses of a host, and what it is
# answered. t/68-hosts.t makes the same calls in the same order against the recording, so
# a step that is added, removed or moved here has to be there too.

use 5.014;
use strict;
use warnings;

use Capture::Module ();

our $VERSION = '0.001';

my $ZONE      = 'capture-module-host.test';
my $INNER     = "inner.$ZONE";
my $SECONDARY = 'capture-module-hostsec.test';
my $UNKNOWN   = 'capture-module-nohost.test';
my @ZONES     = ($INNER, $ZONE, $SECONDARY, $UNKNOWN);

my $HOST       = "home.$ZONE";
my $PRIMARY_IP = '192.0.2.200';

# The host begins with an IPv6 address and a record that is not an address, and another
# name is a CNAME, which can have no address.
my $FILE = _zone_file($ZONE, "home\tIN\tAAAA\t2001:db8::1", "home\tIN\tTXT\t\"stays\"",
  "alias\tIN\tCNAME\thome.$ZONE.");
my $INNER_FILE = _zone_file($INNER);

# 5.0 keeps no comment that comes with an address, and suspends no zone.
my $FIRST_RECENT = 5.2;

# The day the module is told it is, so that a zone it makes is the same on any day.
my $DAY    = '20260101';
my %NUMBER = (v1 => 64, v2 => 65);

sub run {
  my ($rec, $api) = @_;
  Capture::Module::remove_zones($rec, $api, @ZONES);

  $rec->begin_group("module-hosts-$api", $NUMBER{$api});
  my $module = Capture::Module->new($rec, $api);
  $module->dns->{today} = $DAY;
  my $done  = eval { _steps($module, $rec->product_version >= $FIRST_RECENT); 1 };
  my $error = $@;
  $rec->end_group;

  Capture::Module::remove_zones($rec, $api, @ZONES);
  die $error if !$done;    ## no critic (ErrorHandling::RequireCarping)
  return;
}

sub _zone_file {
  my ($zone, @more) = @_;
  return join q{}, map { "$_\r\n" } '$TTL 3600',
    "\@\tIN\tSOA\tns1.$zone. hostmaster.$zone. ( 2026010101 7200 900 1209600 3600 )",
    "\@\tIN\tNS\tns1.$zone.", "ns1\tIN\tA\t192.0.2.1", @more;
}

sub _steps {
  my ($module, $is_recent) = @_;
  my $step = sub { return $module->step(@_) };

  $step->('a zone',           sub { $_[0]->set_zone_file($ZONE,  $FILE) });
  $step->('a zone inside it', sub { $_[0]->set_zone_file($INNER, $INNER_FILE) });
  _addresses($step, $is_recent);
  _other_names($step);
  _removal($step);
  _other_zones($step, $is_recent);

  $step->('delete the zones', sub { $_[0]->delete_zone($_) for $INNER, $ZONE, $SECONDARY });
  return;
}

sub _addresses {
  my ($step, $is_recent) = @_;
  $step->('one address for a host', sub { $_[0]->update_host($HOST, '192.0.2.10') });
  $step->('the records after that', sub { $_[0]->records($ZONE) });

  my @several = ('192.0.2.11', '2001:db8::11', '192.0.2.12');
  my @comment = $is_recent ? (comment => 'set by a test') : ();
  $step->(
    'several addresses, with a TTL',
    sub { $_[0]->update_host($HOST, \@several, ttl => 120, @comment) }
  );
  $step->('the records with them', sub { $_[0]->records($ZONE) });

  $step->(
    'IPv6 addresses alone',
    sub { $_[0]->update_host($HOST, ['2001:db8::12', '2001:db8::13']) }
  );
  $step->('the records with those', sub { $_[0]->records($ZONE) });

  $step->(
    'one address again, with a TTL',
    sub { $_[0]->update_host("$HOST.", '192.0.2.13', ttl => 300) }
  );
  $step->('the records at the end', sub { $_[0]->records($ZONE) });
  return;
}

sub _other_names {
  my ($step) = @_;
  $step->('an address for the zone itself', sub { $_[0]->update_host($ZONE,        '192.0.2.20') });
  $step->('a host of the zone inside',      sub { $_[0]->update_host("www.$INNER", '192.0.2.30') });
  $step->('the records of the zone',        sub { $_[0]->records($ZONE) });
  $step->('the records of the zone inside', sub { $_[0]->records($INNER) });
  $step->('a host that is a CNAME', sub { $_[0]->update_host("alias.$ZONE",   '192.0.2.40') });
  $step->('a host of no zone',      sub { $_[0]->update_host("home.$UNKNOWN", '192.0.2.50') });
  return;
}

sub _removal {
  my ($step) = @_;
  $step->('remove the addresses of a host',    sub { $_[0]->remove_host($HOST) });
  $step->('the records without them',          sub { $_[0]->records($ZONE) });
  $step->('remove them again',                 sub { $_[0]->remove_host($HOST) });
  $step->('remove those of a host of no zone', sub { $_[0]->remove_host("home.$UNKNOWN") });
  return;
}

sub _other_zones {
  my ($step, $is_recent) = @_;
  my @secondary = (Type => 'secondary', PrimaryIP => $PRIMARY_IP);
  $step->('a secondary zone', sub { $_[0]->create_zone($SECONDARY, @secondary) });
  $step->('a host of a secondary zone',
    sub { $_[0]->update_host("home.$SECONDARY", '192.0.2.60') });
  return if !$is_recent;
  $step->('suspend the zone',                  sub { $_[0]->suspend_zone($ZONE) });
  $step->('a host of a suspended zone',        sub { $_[0]->update_host($HOST, '192.0.2.70') });
  $step->('the records of the suspended zone', sub { $_[0]->records($ZONE) });
  return;
}

1;
