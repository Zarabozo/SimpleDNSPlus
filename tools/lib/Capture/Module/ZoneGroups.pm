package Capture::Module::ZoneGroups;

# What the module asks a server to add, rename and remove zone groups, and what it is
# answered. t/58-zone-group-changes.t makes the same calls in the same order against the
# recording, so a step that is added, removed or moved here has to be there too.

use 5.014;
use strict;
use warnings;
use utf8;

use Capture::Module ();

our $VERSION = '0.001';

my $ZONE          = 'capture-module-ingroup.test';
my $NAME          = 'Capture module first';
my $SECOND_NAME   = 'Capture module second';
my $RENAMED       = 'Capture module renamed';
my $OTHER_LETTERS = 'Grupo de señales';
my @NAMES         = ($NAME, $SECOND_NAME, $RENAMED, $OTHER_LETTERS);
my $NO_SUCH_GROUP = 99_999;

# The day a new zone is made on, which the API v. 1 is sent in its serial number. The test
# says the same, so the recording is found on any other day.
my $DAY = '20260101';

# 5.0 has no zone groups to change: every one of these operations is refused there before
# anything is asked, so there is nothing to record.
my $FIRST_WITH_GROUPS = 5.2;

my %NUMBER = (v1 => 54, v2 => 55);

sub run {
  my ($rec, $api) = @_;
  return if $rec->product_version < $FIRST_WITH_GROUPS;
  _clean($rec, $api);

  $rec->begin_group("module-zone-groups-$api", $NUMBER{$api});
  my $module = Capture::Module->new($rec, $api);
  $module->dns->{today} = $DAY;
  my $done  = eval { _steps($module); 1 };
  my $error = $@;
  $rec->end_group;

  _clean($rec, $api);
  die $error if !$done;    ## no critic (ErrorHandling::RequireCarping)
  return;
}

sub _steps {
  my ($module) = @_;
  my $step = sub { return $module->step(@_) };

  $step->('the zone groups before', sub { $_[0]->zone_groups });
  my $first = $step->('add a zone group', sub { $_[0]->add_zone_group($NAME) });
  my $other = $step->('add another',      sub { $_[0]->add_zone_group($SECOND_NAME) });
  $step->('the zone groups with both',   sub { $_[0]->zone_groups });
  $step->('add one whose name is taken', sub { $_[0]->add_zone_group(uc $NAME) });

  $step->('rename a zone group',               sub { $_[0]->rename_zone_group($other, $RENAMED) });
  $step->('rename it to a name that is taken', sub { $_[0]->rename_zone_group($other, lc $NAME) });
  $step->('rename it to the name it has',      sub { $_[0]->rename_zone_group($other, $RENAMED) });
  $step->(
    'rename it to its name in other letters',
    sub { $_[0]->rename_zone_group($other, uc $RENAMED) }
  );
  $step->(
    'rename one that is not there',
    sub { $_[0]->rename_zone_group($NO_SUCH_GROUP, $SECOND_NAME) }
  );
  $step->('the zone groups after renaming', sub { $_[0]->zone_groups });

  my $third =
    $step->('add one with a name outside ASCII', sub { $_[0]->add_zone_group($OTHER_LETTERS) });
  $step->('the zone groups with it', sub { $_[0]->zone_groups });
  $step->('remove it',               sub { $_[0]->remove_zone_group($third) });

  $step->('a zone in the first group',      sub { $_[0]->create_zone($ZONE, Group => $first) });
  $step->('remove a group that has a zone', sub { $_[0]->remove_zone_group($first) });
  $step->('the zone that was in it',        sub { $_[0]->zone($ZONE) });
  $step->('delete the zone',                sub { $_[0]->delete_zone($ZONE) });
  $step->('remove the group',               sub { $_[0]->remove_zone_group($first) });
  $step->('remove it again',                sub { $_[0]->remove_zone_group($first) });
  $step->('remove the other',               sub { $_[0]->remove_zone_group($other) });
  $step->('the zone groups at the end',     sub { $_[0]->zone_groups });
  return;
}

# Before and after, and not recorded: the zone goes first, since a group that is removed
# through the API v. 1 takes its zones with it.
sub _clean {
  my ($rec, $api) = @_;
  Capture::Module::remove_zones($rec, $api, $ZONE);
  Capture::Module::remove_groups_named($rec, $api, @NAMES);
  return;
}

1;
