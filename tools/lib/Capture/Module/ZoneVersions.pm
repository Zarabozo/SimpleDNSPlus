package Capture::Module::ZoneVersions;

# What the module asks a server about the versions of a zone that it stores, and what it
# is answered. t/66-zone-versions.t makes the same calls in the same order against the
# recording, so a step that is added, removed or moved here has to be there too.

use 5.014;
use strict;
use warnings;

use Capture::Module ();

our $VERSION = '0.001';

my $ZONE    = 'capture-module-versions.test';
my $UNKNOWN = 'capture-module-noversions.test';
my @ZONES   = ($ZONE, $UNKNOWN);

# The zone as it is made and as it is left, with serial numbers that do not depend on the
# day. The one that the server gives it in between does.
my $FIRST_SERIAL = 2_026_010_101;
my $LAST_SERIAL  = 2_030_010_101;
my $NO_SERIAL    = 1;
my $SOA          = "ns1.$ZONE. hostmaster.$ZONE.";
my $FILE         = join q{}, map { "$_\r\n" } '$TTL 3600',
  "\@\tIN\tSOA\t$SOA ( $FIRST_SERIAL 7200 900 1209600 3600 )",
  "\@\tIN\tNS\tns1.$ZONE.", "ns1\tIN\tA\t192.0.2.1";

# Through the API v. 1, a server before 6.0 stores no versions: the module asks it nothing.
my $FIRST_WITH_VERSIONS = 6.0;

my %NUMBER = (v1 => 62, v2 => 63);

sub run {
  my ($rec, $api) = @_;
  return if $api eq 'v1' && $rec->product_version < $FIRST_WITH_VERSIONS;
  Capture::Module::remove_zones($rec, $api, @ZONES);

  $rec->begin_group("module-zone-versions-$api", $NUMBER{$api});
  my $module = Capture::Module->new($rec, $api);
  my $done   = eval { _steps($module); 1 };
  my $error  = $@;
  $rec->end_group;

  Capture::Module::remove_zones($rec, $api, @ZONES);
  die $error if !$done;    ## no critic (ErrorHandling::RequireCarping)
  return;
}

sub _steps {
  my ($module) = @_;
  my $step = sub { return $module->step(@_) };

  $step->('a zone',                           sub { $_[0]->set_zone_file($ZONE, $FILE) });
  $step->('the versions of a zone just made', sub { $_[0]->zone_versions($ZONE) });
  $step->(
    'add a record',
    sub { $_[0]->add_record($ZONE, Name => "www.$ZONE", Type => 'A', Data => '192.0.2.10') }
  );
  $step->(
    'give the zone a serial number',
    sub {
      $_[0]->replace_records(
        $ZONE,
        Name => $ZONE,
        Type => 'SOA',
        Data => "$SOA $LAST_SERIAL 7200 900 1209600 3600"
      );
    }
  );
  $step->('its versions', sub { $_[0]->zone_versions($ZONE) });
  $step->(
    'the records of its first version',
    sub { $_[0]->records($ZONE, version => $FIRST_SERIAL) }
  );
  $step->('the records of its last version',
    sub { $_[0]->records($ZONE, version => $LAST_SERIAL) });
  $step->('the records it has', sub { $_[0]->records($ZONE) });
  $step->(
    'the records of a version that is not there',
    sub { $_[0]->records($ZONE, version => $NO_SERIAL) }
  );
  $step->('the versions of a zone that is not there', sub { $_[0]->zone_versions($UNKNOWN) });
  $step->(
    'the records of a version of a zone that is not there',
    sub { $_[0]->records($UNKNOWN, version => $FIRST_SERIAL) }
  );
  $step->('suspend the zone',                 sub { $_[0]->suspend_zone($ZONE) });
  $step->('the versions of a suspended zone', sub { $_[0]->zone_versions($ZONE) });
  $step->('delete the zone',                  sub { $_[0]->delete_zone($ZONE) });
  return;
}

1;
