#!/usr/bin/env perl

# Records what the HTTP API of a Simple DNS Plus server answers, as fixture files.
#
#   perl tools/capture.pl --target 5.0=http://192.0.2.31:8053 --target 9.1=http://192.0.2.36:8053
#
# It creates, changes and deletes zones and zone groups whose names start with "capture",
# and on servers with the API v. 2 it switches the v. 1 compatibility option on and off
# (and puts it back). Run it against test servers only.
#
# The user name and password come from SDNSPLUS_TEST_USER and SDNSPLUS_TEST_PASS.
#
# LAN addresses and stored passwords are never recorded. What else a server says of where it
# is, such as its name or its folders, is replaced with --hide TEXT=REPLACEMENT.
#
# Some versions crash on requests they do not expect. A server that stops answering ends
# its run, unless --recover says how many seconds to wait for its service to be restarted.

use 5.014;
use strict;
use warnings;

use FindBin qw($Bin);
use lib "$Bin/lib", "$Bin/../lib", "$Bin/../t/lib";

use Getopt::Long qw(GetOptions);
use IO::Handle   ();

use Capture::Module::ZoneFiles    ();
use Capture::Module::DNSSEC       ();
use Capture::Module::Hosts        ();
use Capture::Module::Records      ();
use Capture::Module::Server       ();
use Capture::Module::ZoneGroups   ();
use Capture::Module::ZoneVersions ();
use Capture::Module::Zones        ();
use Capture::Recorder             ();
use Capture::ScenarioV1           ();
use Capture::ScenarioV2           ();

our $VERSION = '0.001';

# The scenario that records the module at work on each area of the server.
my %MODULE_AREA = (
  'zone-files'    => \&Capture::Module::ZoneFiles::run,
  'dnssec'        => \&Capture::Module::DNSSEC::run,
  'hosts'         => \&Capture::Module::Hosts::run,
  'records'       => \&Capture::Module::Records::run,
  'server'        => \&Capture::Module::Server::run,
  'zone-groups'   => \&Capture::Module::ZoneGroups::run,
  'zone-versions' => \&Capture::Module::ZoneVersions::run,
  'zones'         => \&Capture::Module::Zones::run,
);

STDOUT->autoflush(1);
exit main();

sub main {
  my %option = (out => "$Bin/../t/fixtures/capture", target => [], hide => [], only => 'all');
  GetOptions(\%option, 'target=s@', 'out=s', 'only=s', 'hide=s@', 'recover=i', 'verbose!')
    or die
    "Usage: $0 --target NAME=URL [--target ...] [--out DIR] [--only v1|v2|layout|detect|module|module-AREA]"
    . " [--hide TEXT=REPLACEMENT ...] [--recover SECONDS] [--verbose]\n";
  die "Give at least one --target NAME=URL\n" if !@{ $option{target} };
  my $user = $ENV{SDNSPLUS_TEST_USER} // die "Set SDNSPLUS_TEST_USER\n";
  my $pass = $ENV{SDNSPLUS_TEST_PASS} // die "Set SDNSPLUS_TEST_PASS\n";

  my @hidden = map { _pair_to_hide($_) } @{ $option{hide} };

  for my $target (@{ $option{target} }) {
    my ($name, $base) = $target =~ /\A([^=]+)=(.+)\z/
      or die "Bad --target '$target': expected NAME=URL\n";
    my $recorder = sub {
      my ($suffix) = @_;
      return Capture::Recorder->new(
        name    => $name . $suffix,
        base    => $base,
        user    => $user,
        pass    => $pass,
        out     => $option{out},
        verbose => $option{verbose},
        recover => $option{recover},
        hidden  => \@hidden,
      );
    };
    eval { capture_server($recorder, $option{only}); 1 } or warn "$name: stopped: $@\n";
  }
  return 0;
}

sub _pair_to_hide {
  my ($given) = @_;
  my ($text, $replacement) = $given =~ /\A([^=]+)=(.+)\z/
    or die "Bad --hide '$given': expected TEXT=REPLACEMENT\n";
  return [$text, $replacement];
}

sub capture_server {
  my ($recorder, $only) = @_;
  my $rec    = $recorder->(q{});
  my $has_v1 = answers($rec, '/zonelist');
  my $prefix = answers($rec, '/v2/swagger.json') ? '/v2' : undef;
  say sprintf '%s: v1 %s, v2 %s', $rec->name, $has_v1 ? 'yes' : 'no',
    defined $prefix ? "under $prefix" : 'no';

  my $done = eval {
    record_detection($rec)         if $only            =~ /\A(?:all|detect)\z/;
    Capture::ScenarioV1::run($rec) if $has_v1 && $only =~ /\A(?:all|v1)\z/;
    record_module($rec, $only, v1 => $has_v1, v2 => defined $prefix)
      if $only =~ /\A(?:all|module\b)/;
    if (defined $prefix) {
      Capture::ScenarioV2::run($rec, $prefix) if $only =~ /\A(?:all|v2)\z/;
      Capture::ScenarioV2::run_side_by_side($rec, $prefix)
        if $has_v1 && $only =~ /\A(?:all|v2)\z/;
      capture_other_layout($recorder, $prefix, $has_v1) if $only =~ /\A(?:all|layout)\z/;
    }
    1;
  };
  my $error = $@;

  # What was recorded before a failure is still worth keeping.
  $rec->end_group;
  die $error if !$done;    ## no critic (ErrorHandling::RequireCarping) - passing an error on
  return;
}

# A server with the API v. 2 serves it at different paths depending on the v. 1
# compatibility option. This records the layout with the option the other way round, and
# what is left of v. 1 on a server that normally has it off.
sub capture_other_layout {
  my ($recorder, $prefix, $has_v1) = @_;
  my $rec  = $recorder->($has_v1 ? '-v1-off' : '-v1-on');
  my $name = $rec->name;
  Capture::ScenarioV2::record_layout($rec, 'layout-before');
  my $switched = Capture::ScenarioV2::set_v1_compatibility($rec, $prefix, $has_v1 ? 0 : 1);
  if (!$switched) {
    $rec->end_group;
    warn "$name: could not switch the v. 1 compatibility option\n";
    return;
  }
  my $done = eval {
    Capture::ScenarioV2::record_layout($rec, 'layout-switched');
    Capture::ScenarioV1::run($rec) if !$has_v1;
    1;
  };
  my $error = $@;
  Capture::ScenarioV2::set_v1_compatibility($rec, undef, $has_v1 ? 1 : 0)
    or warn "$name: could not restore the v. 1 compatibility option\n";
  Capture::ScenarioV2::record_layout($rec, 'layout-restored');
  $rec->end_group;
  die $error if !$done;    ## no critic (ErrorHandling::RequireCarping) - passing an error on
  return;
}

# The one request the module sends to find out what it is talking to: every version answers
# it with its product version in the Server header, and only those with the API v. 2 have
# what it asks for. The second is what it asks when that header did not say, behind a proxy
# that replaces it. They are file 00 on every server, whatever else is recorded.
sub record_detection {
  my ($rec) = @_;
  $rec->begin_group('detect', 0);
  $rec->request('what the module asks first',          'GET', '/v2/statistics');
  $rec->request('what it asks when no header says it', 'GET', '/getconfig');
  return;
}

# What the module itself asks for each of its operations, through each API the server has,
# and what it is answered. The tests of the operations run on these.
# "module" records every area, and "module-zone-files" that one alone.
sub record_module {
  my ($rec, $only, %has) = @_;
  my ($wanted) = $only =~ /\Amodule-(.+)\z/;
  my @areas = grep { !defined $wanted || $_ eq $wanted } sort keys %MODULE_AREA;
  die "There is no '$wanted' among the areas of the module: @{[sort keys %MODULE_AREA]}\n"
    if !@areas;
  for my $api (grep { $has{$_} } qw(v1 v2)) {
    $MODULE_AREA{$_}->($rec, $api) for @areas;
  }
  return;
}

sub answers {
  my ($rec, $path) = @_;
  return $rec->request('probe', 'GET', $path, record => 0)->code == 200;
}
