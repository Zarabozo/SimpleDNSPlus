package Capture::Module::Zones;

# What the module asks a server for its operations on zones, and what it is answered.
# t/54-zone-settings.t makes the same calls in the same order against the recording, so a
# step that is added, removed or moved here has to be there too.

use 5.014;
use strict;
use warnings;

use JSON::PP ();

use Capture::Module ();

our $VERSION = '0.001';

my $ZONE           = 'capture-module.test';
my $GROUP_ZONE     = 'capture-module-grp.test';
my $SECONDARY_ZONE = 'capture-module-sec.test';
my $UNKNOWN        = 'capture-module-none.test';
my @ZONES          = ($ZONE, $GROUP_ZONE, $SECONDARY_ZONE, $UNKNOWN);
my $GROUP_NAME     = 'Capture module';
my $PRIMARY_IP     = '192.0.2.200';
my $OTHER_IP       = '192.0.2.201';
my $NO_SUCH_GROUP  = 99_999;
my $NEW_TTL        = 7200;

# 5.0 has no zone groups to make, and takes any number for one.
my $GROUP_ON_5_0      = 7;
my $FIRST_WITH_GROUPS = 5.2;

# The day the module is told it is, so that a zone it makes is the same on any day.
my $DAY    = '20260101';
my %NUMBER = (v1 => 50, v2 => 51);

sub run {
  my ($rec, $api) = @_;
  my $is_recent = $rec->product_version >= $FIRST_WITH_GROUPS;
  _remove_zones($rec, $api);
  my $group = $is_recent ? _group($rec, $api) : $GROUP_ON_5_0;

  $rec->begin_group("module-zones-$api", $NUMBER{$api});
  my $module = Capture::Module->new($rec, $api);
  $module->dns->{today} = $DAY;
  my $done  = eval { _steps($module, $api, $group, $is_recent); 1 };
  my $error = $@;
  $rec->end_group;

  _remove_zones($rec, $api);
  _remove_group($rec, $api, $group) if $is_recent;
  die $error                        if !$done;       ## no critic (ErrorHandling::RequireCarping)
  return;
}

sub _steps {
  my ($module, $api, $group, $is_recent) = @_;
  my $step = sub { return $module->step(@_) };

  _zone_that_is_not_there($step, $group, $is_recent);
  _new_zones($step, $api, $group, $is_recent);
  _changes($step, $api, $group, $is_recent);
  _default_ttl($step, $group) if $api eq 'v2';
  _suspending($step)          if $is_recent;

  $step->(
    'a zone in a group that is not there',
    sub { $_[0]->create_zone($UNKNOWN, Group => $NO_SUCH_GROUP) }
  );
  $step->('what that made', sub { $_[0]->zone($UNKNOWN) });

  $step->('delete a zone',        sub { $_[0]->delete_zone($ZONE) });
  $step->('the deleted zone',     sub { $_[0]->zone($ZONE) });
  $step->('delete the others',    sub { $_[0]->delete_zone($_) for $GROUP_ZONE, $SECONDARY_ZONE });
  $step->('the zones at the end', sub { $_[0]->zones });
  return;
}

sub _zone_that_is_not_there {
  my ($step, $group, $is_recent) = @_;
  $step->('a zone that is not there',        sub { $_[0]->zone($UNKNOWN) });
  $step->('change a zone that is not there', sub { $_[0]->update_zone($UNKNOWN, Group => $group) });
  $step->('delete a zone that is not there', sub { $_[0]->delete_zone($UNKNOWN) });
  return if !$is_recent;
  $step->('the state of a zone that is not there', sub { $_[0]->zone_state($UNKNOWN) });
  $step->('suspend a zone that is not there',      sub { $_[0]->suspend_zone($UNKNOWN) });
  $step->('resume a zone that is not there',       sub { $_[0]->resume_zone($UNKNOWN) });
  return;
}

sub _new_zones {
  my ($step, $api, $group, $is_recent) = @_;
  $step->('create a primary zone', sub { $_[0]->create_zone($ZONE) });
  $step->('the new zone',          sub { $_[0]->zone($ZONE) });
  $step->('its state',             sub { $_[0]->zone_state($ZONE) }) if $is_recent;
  $step->('its records',           sub { _zone_file($_[0], $api, $ZONE) });
  $step->('the zones',             sub { $_[0]->zones });
  $step->('create it again',       sub { $_[0]->create_zone($ZONE, Group => $group) });
  $step->('the zone after that',   sub { $_[0]->zone($ZONE) });
  $step->('the zone groups',       sub { $_[0]->zone_groups }) if $is_recent;

  my @suspended = $is_recent ? (Suspended => 1) : ();
  $step->(
    'create a zone in a group',
    sub { $_[0]->create_zone($GROUP_ZONE, Group => $group, @suspended) }
  );
  $step->('the zone in a group', sub { $_[0]->zone($GROUP_ZONE) });

  my @secondary = (Type => 'secondary', PrimaryIP => $PRIMARY_IP, Group => $group);
  $step->('create a secondary zone', sub { $_[0]->create_zone($SECONDARY_ZONE, @secondary) });
  $step->('the secondary zone',      sub { $_[0]->zone($SECONDARY_ZONE) });
  $step->('the state of the secondary zone', sub { $_[0]->zone_state($SECONDARY_ZONE) })
    if $is_recent;
  return;
}

sub _changes {
  my ($step, $api, $group, $is_recent) = @_;
  $step->('put the zone in a group',  sub { $_[0]->update_zone($ZONE, Group => $group) });
  $step->('the zone in its group',    sub { $_[0]->zone($ZONE) });
  $step->('its records in the group', sub { _zone_file($_[0], $api, $ZONE) });
  $step->('its state in the group',   sub { $_[0]->zone_state($ZONE) }) if $is_recent;

  if ($is_recent) {
    $step->('suspend it by its settings', sub { $_[0]->update_zone($ZONE, Suspended => 1) });
    $step->('the zone, suspended',        sub { $_[0]->zone($ZONE) });
  }
  $step->('take the zone out of the group', sub { $_[0]->update_zone($ZONE, Group => 0) });
  $step->('the zone out of the group',      sub { $_[0]->zone($ZONE) });
  if ($is_recent) {
    $step->('resume it by its settings', sub { $_[0]->update_zone($ZONE, Suspended => 0) });
    $step->('the zone, resumed',         sub { $_[0]->zone($ZONE) });
  }
  $step->('a change that changes nothing', sub { $_[0]->update_zone($ZONE, Group => 0) });
  $step->(
    'an address for a primary zone',
    sub { $_[0]->update_zone($ZONE, PrimaryIP => $OTHER_IP) }
  );

  $step->(
    'another address for the secondary zone',
    sub { $_[0]->update_zone($SECONDARY_ZONE, PrimaryIP => $OTHER_IP) }
  );
  $step->('the secondary zone with it', sub { $_[0]->zone($SECONDARY_ZONE) });
  return if !$is_recent;
  $step->(
    'the secondary zone out of the group, suspended',
    sub { $_[0]->update_zone($SECONDARY_ZONE, Group => 0, Suspended => 1) }
  );
  $step->('the secondary zone, suspended', sub { $_[0]->zone($SECONDARY_ZONE) });
  $step->(
    'the suspended secondary zone back in the group',
    sub { $_[0]->update_zone($SECONDARY_ZONE, Group => $group) }
  );
  $step->('the secondary zone, still suspended', sub { $_[0]->zone($SECONDARY_ZONE) });
  return;
}

# What only the API v. 2 has. Its other gift, the change of a zone's type, is left alone:
# turning a secondary zone back into a primary one stopped the service of 8.0.110.
sub _default_ttl {
  my ($step, $group) = @_;
  $step->('a default TTL',               sub { $_[0]->update_zone($ZONE, DefaultTTL => $NEW_TTL) });
  $step->('the zone with a default TTL', sub { $_[0]->zone($ZONE) });
  $step->('a group for the zone with one', sub { $_[0]->update_zone($ZONE, Group => $group) });
  $step->('the zone with both',            sub { $_[0]->zone($ZONE) });
  $step->('out of the group again',        sub { $_[0]->update_zone($ZONE, Group => 0) });
  return;
}

sub _suspending {
  my ($step) = @_;
  $step->('suspend a zone',            sub { $_[0]->suspend_zone($ZONE) });
  $step->('the suspended zones',       sub { $_[0]->zones(suspended => 1) });
  $step->('suspend it again',          sub { $_[0]->suspend_zone($ZONE) });
  $step->('the zone, suspended twice', sub { $_[0]->zone($ZONE) });
  $step->('resume the zone',           sub { $_[0]->resume_zone($ZONE) });
  $step->('resume it again',           sub { $_[0]->resume_zone($ZONE) });
  $step->('the zone, resumed twice',   sub { $_[0]->zone($ZONE) });
  return;
}

# The module has no operation for this yet, so it is asked for as any other request.
sub _zone_file {
  my ($dns, $api, $zone) = @_;
  return $dns->request(GET => '/getzone', query => { zone => $zone })->text if $api eq 'v1';
  return $dns->request(GET => ['v2', 'zones', $zone, 'masterfile'])->text;
}

#
# Getting the server ready and leaving it as it was, neither of which is recorded.
#

sub _remove_zones {
  my ($rec, $api) = @_;
  for my $zone (@ZONES) {
    if ($api eq 'v1') {
      $rec->request('clean', 'GET', '/removezone', query => [zone => $zone], record => 0);
    }
    else {
      $rec->request('clean', 'DELETE', "/v2/zones/$zone", record => 0);
    }
  }
  return;
}

# The number of the zone group for the recording, made when it is not there. 5.3 writes
# the names of its groups in lower case.
sub _group {
  my ($rec, $api) = @_;
  return _v2_group($rec) if $api eq 'v2';
  my $list = $rec->request('groups', 'GET', '/zonegrouplist', record => 0)->decoded_content;
  my ($existing) = $list =~ /^(\d+)\s+\Q$GROUP_NAME\E\s*$/mi;
  return $existing if defined $existing;
  my $made =
    $rec->request('group', 'GET', '/addzonegroup', query => [name => $GROUP_NAME], record => 0);
  my ($number) = $made->decoded_content =~ /(\d+)/;
  return $number // die "Could not make a zone group\n";
}

sub _v2_group {
  my ($rec)      = @_;
  my $groups     = _v2_groups($rec);
  my ($existing) = grep { lc $_->{Name} eq lc $GROUP_NAME } @{$groups};
  return $existing->{ID} if $existing;
  my ($highest) = sort { $b <=> $a } 0, map { $_->{ID} } @{$groups};
  my $new       = { ID => $highest + 1, Name => $GROUP_NAME };
  $rec->request('group', 'PUT', '/v2/zonegroups', json => [@{$groups}, $new], record => 0);
  return $new->{ID};
}

sub _v2_groups {
  my ($rec) = @_;
  my $answer = $rec->request('groups', 'GET', '/v2/zonegroups', record => 0);
  return JSON::PP->new->utf8->decode($answer->content);
}

sub _remove_group {
  my ($rec, $api, $group) = @_;
  if ($api eq 'v1') {
    $rec->request('clean', 'GET', '/removezonegroup', query => [id => $group], record => 0);
    return;
  }
  my @kept = grep { $_->{ID} != $group } @{ _v2_groups($rec) };
  $rec->request('clean', 'PUT', '/v2/zonegroups', json => \@kept, record => 0);
  return;
}

1;
