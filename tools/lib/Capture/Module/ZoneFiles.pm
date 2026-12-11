package Capture::Module::ZoneFiles;

# What the module asks a server to read and replace a zone as a zone file, and what it is
# answered. t/56-zone-files.t makes the same calls in the same order against the
# recording, so a step that is added, removed or moved here has to be there too.

use 5.014;
use strict;
use warnings;

use Capture::Module  ();
use Local::ZoneFiles ();

our $VERSION = '0.001';

my $ZONE           = 'capture-module-file.test';
my $SECONDARY_ZONE = 'capture-module-filesec.test';
my $UNKNOWN        = 'capture-module-nofile.test';
my @ZONES          = ($ZONE, $SECONDARY_ZONE, $UNKNOWN);
my $GROUP_NAME     = 'Capture module';
my $PRIMARY_IP     = '192.0.2.200';

# The zone files that are sent, which the test sends too.
my $FILES     = 'Local::ZoneFiles';
my $NO_SERIAL = 1;

# 5.0 has no zone groups to make, and takes any number for one. Nor does it suspend. A
# comment keeps the characters outside ASCII from 6.0 on.
my $GROUP_ON_5_0           = 7;
my $FIRST_WITH_GROUPS      = 5.2;
my $FIRST_WITH_ANY_COMMENT = 6.0;

my %NUMBER = (v1 => 52, v2 => 53);

sub run {
  my ($rec, $api) = @_;
  my $is_recent = $rec->product_version >= $FIRST_WITH_GROUPS;
  Capture::Module::remove_zones($rec, $api, @ZONES);
  my $group = $is_recent ? Capture::Module::group($rec, $api, $GROUP_NAME) : $GROUP_ON_5_0;

  $rec->begin_group("module-zone-files-$api", $NUMBER{$api});
  my $module = Capture::Module->new($rec, $api);
  my $keeps  = $rec->product_version >= $FIRST_WITH_ANY_COMMENT;
  my $done   = eval { _steps($module, $group, $is_recent, $keeps); 1 };
  my $error  = $@;
  $rec->end_group;

  Capture::Module::remove_zones($rec, $api, @ZONES);
  Capture::Module::remove_group($rec, $api, $group) if $is_recent;
  die $error                                        if !$done;       ## no critic (ErrorHandling::RequireCarping)
  return;
}

sub _steps {
  my ($module, $group, $is_recent, $keeps_any_comment) = @_;
  my $step = sub { return $module->step(@_) };
  my $read = sub { return $_[0]->zone_file($ZONE)->text };

  $step->('the zone file of a zone that is not there', sub { $_[0]->zone_file($UNKNOWN)->text });
  $step->(
    'make a zone of a zone file',
    sub { $_[0]->set_zone_file($ZONE, $FILES->written_by_hand($ZONE)) }
  );
  $step->('the zone file it has now', $read);
  $step->('the zone that it made',    sub { $_[0]->zone($ZONE) });

  $step->(
    'replace it with a zone file that was built',
    sub { $_[0]->set_zone_file($ZONE, $FILES->built($ZONE, 1, $keeps_any_comment)) }
  );
  $step->('the zone file after that', $read);
  $step->(
    'the version before it',
    sub { $_[0]->zone_file($ZONE, version => $FILES->first_serial)->text }
  );
  $step->(
    'a version that is not there',
    sub { $_[0]->zone_file($ZONE, version => $NO_SERIAL)->text }
  );

  $step->('put the zone in a group', sub { $_[0]->update_zone($ZONE, Group => $group) });
  $step->(
    'a zone file for the zone in a group',
    sub { $_[0]->set_zone_file($ZONE, $FILES->built($ZONE, 2)) }
  );
  $step->('the zone, still in its group', sub { $_[0]->zone($ZONE) });
  _suspended($step, $read) if $is_recent;

  $step->(
    'a zone file with a serial number that is not higher',
    sub { $_[0]->set_zone_file($ZONE, $FILES->built($ZONE, 0)) }
  );
  $step->('the zone file with the serial number it got', $read);

  _secondary($step, $group);
  $step->('delete the zones', sub { $_[0]->delete_zone($_) for $ZONE, $SECONDARY_ZONE });
  return;
}

sub _suspended {
  my ($step, $read) = @_;
  $step->('suspend the zone', sub { $_[0]->suspend_zone($ZONE) });
  $step->(
    'a zone file for a suspended zone',
    sub { $_[0]->set_zone_file($ZONE, $FILES->built($ZONE, 3)) }
  );
  $step->('the zone, still suspended',         sub { $_[0]->zone($ZONE) });
  $step->('the zone file of a suspended zone', $read);
  $step->('resume the zone',                   sub { $_[0]->resume_zone($ZONE) });
  return;
}

sub _secondary {
  my ($step, $group) = @_;
  my @settings = (Type => 'Secondary', PrimaryIP => $PRIMARY_IP, Group => $group);
  $step->('make a secondary zone', sub { $_[0]->create_zone($SECONDARY_ZONE, @settings) });
  $step->('the zone file of a secondary zone', sub { $_[0]->zone_file($SECONDARY_ZONE)->text });
  $step->(
    'a zone file for a secondary zone',
    sub { $_[0]->set_zone_file($SECONDARY_ZONE, $FILES->written_by_hand($SECONDARY_ZONE)) }
  );
  $step->('the secondary zone after that', sub { $_[0]->zone($SECONDARY_ZONE) });
  return;
}

1;
