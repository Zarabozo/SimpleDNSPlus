use 5.014;
use warnings;
use utf8;

use lib 'xt/lib';

use Local::Live;
use Test::More;

# Adding, renaming and removing zone groups on real servers, through each API a server
# has. What a group ends up as must not depend on the version or on the API.

my $reason = Local::Live->missing;
plan skip_all => $reason if $reason;

my $ZONE              = 'groups.sdnsplus-live.test';
my $NAME              = 'sdnsplus-live Groups First';
my $SECOND_NAME       = 'sdnsplus-live Groups Second';
my $RENAMED           = 'sdnsplus-live Groups Renamed';
my $OTHER_LETTERS     = ' sdnsplus-live señales ';
my @NAMES             = ($NAME, $SECOND_NAME, $RENAMED, $OTHER_LETTERS);
my $FAR_AWAY          = 1000;
my $FIRST_WITH_GROUPS = 5.2;

sub error_of {
  my ($code) = @_;
  my $error = eval { $code->(); 1 } ? undef : $@;
  return $error;
}

sub is_refused {
  my ($code, $argument, $what) = @_;
  my $error = error_of($code);
  ok(ref $error && $error->isa('SimpleDNSPlus::Error::Invalid') && $error->argument eq $argument,
    $what)
    or diag(defined $error ? "it died with: $error" : 'it did not die');
  return;
}

# The name of each group by its number.
sub names_of {
  my ($dns) = @_;
  return { map { $_->{ID} => $_->{Name} } $dns->zone_groups };
}

# Whether or not they are there. The zone goes first: a group with a zone is not removed.
sub clean {
  my ($dns) = @_;
  error_of(sub { $dns->delete_zone($ZONE) });
  my %is_ours = map { lc $_ => 1 } @NAMES;
  $dns->remove_zone_group($_->{ID}) for grep { $is_ours{ lc $_->{Name} } } $dns->zone_groups;
  return;
}

sub has_no_groups_to_change {
  my ($dns) = @_;
  my %change = (
    add_zone_group    => sub { $dns->add_zone_group($NAME) },
    rename_zone_group => sub { $dns->rename_zone_group(1, $NAME) },
    remove_zone_group => sub { $dns->remove_zone_group(1) },
  );
  for my $operation (sort keys %change) {
    ok(!$dns->supports($operation), "$operation is not supported");
    isa_ok(error_of($change{$operation}), 'SimpleDNSPlus::Error::Unsupported', 'and asking anyway');
  }
  return;
}

sub adds_groups {
  my ($dns, $before) = @_;
  my $first = $dns->add_zone_group($NAME);
  like($first, qr/\A[1-9]\d*\z/, 'a zone group that is added has a number');
  ok(!exists $before->{$first}, 'which no group had');
  my $other = $dns->add_zone_group($SECOND_NAME);
  isnt($other, $first, 'another one has another number');
  is_deeply(
    names_of($dns),
    { %{$before}, $first => $NAME, $other => $SECOND_NAME },
    'the server has both, with the names as they were written'
  );

  is_refused(sub { $dns->add_zone_group(uc $NAME) }, 'name', 'a name that is taken is refused');
  is_deeply(
    names_of($dns),
    { %{$before}, $first => $NAME, $other => $SECOND_NAME },
    'and changes nothing'
  );
  return ($first, $other);
}

sub renames_a_group {
  my ($dns, $first, $other) = @_;
  is($dns->rename_zone_group($other, $RENAMED), undef,    'a zone group is renamed');
  is(names_of($dns)->{$other},                  $RENAMED, 'and has its new name');
  is_refused(sub { $dns->rename_zone_group($other, lc $NAME) },
    'name', 'the name of another group is refused');
  is($dns->rename_zone_group($other, $RENAMED),    undef, 'the name it has is fine');
  is($dns->rename_zone_group($other, uc $RENAMED), undef, 'and so is that name in other letters');
  my $names = names_of($dns);
  is($names->{$other}, uc $RENAMED, 'which the server keeps as they were written');
  is($names->{$first}, $NAME,       'the other group is as it was');

  my ($highest) = sort { $b <=> $a } keys %{$names};
  is_refused(sub { $dns->rename_zone_group($highest + $FAR_AWAY, $SECOND_NAME) },
    'id', 'a group that is not there is not renamed');
  return;
}

sub keeps_any_name {
  my ($dns) = @_;
  my $third = $dns->add_zone_group($OTHER_LETTERS);
  is(names_of($dns)->{$third},
    $OTHER_LETTERS, 'a name with letters outside ASCII and spaces around it is kept');
  is($dns->remove_zone_group($third), undef, 'a zone group is removed');
  ok(!exists names_of($dns)->{$third}, 'and is gone');
  return;
}

sub keeps_a_group_with_zones {
  my ($dns, $first) = @_;
  $dns->create_zone($ZONE, Group => $first);
  is_refused(sub { $dns->remove_zone_group($first) }, 'id', 'a group with a zone is not removed');
  is(names_of($dns)->{$first},   $NAME,  'so it is there');
  is($dns->zone($ZONE)->{Group}, $first, 'and so is its zone, in it');
  $dns->delete_zone($ZONE);
  is($dns->remove_zone_group($first), undef, 'once the zone is deleted, the group is removed');
  is_refused(sub { $dns->remove_zone_group($first) }, 'id', 'and is not there to remove again');
  return;
}

sub check_api {
  my ($server, $api) = @_;
  my $dns = Local::Live->client($server, api => $api);
  my ($number) = $dns->server_version =~ /\A(\d+[.]\d+)/;
  return has_no_groups_to_change($dns) if $number < $FIRST_WITH_GROUPS;

  clean($dns);
  my $before = names_of($dns);
  my $error  = error_of(
    sub {
      my ($first, $other) = adds_groups($dns, $before);
      renames_a_group($dns, $first, $other);
      keeps_any_name($dns);
      keeps_a_group_with_zones($dns, $first);
      $dns->remove_zone_group($other);
    }
  );
  clean($dns);
  is($error, undef, 'nothing failed on the way');
  is_deeply(names_of($dns), $before, 'the server has the groups it had');
  return;
}

for my $server (Local::Live->servers) {
  my %has = Local::Live->apis(Local::Live->client($server));
  for my $api (grep { $has{$_} } sort keys %has) {
    subtest "server $server->{name}, through the API $api" => sub { check_api($server, $api) };
  }
}

done_testing;
