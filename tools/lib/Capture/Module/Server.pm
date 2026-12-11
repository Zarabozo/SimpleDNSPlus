package Capture::Module::Server;

# What the module asks a server about itself, and to change in how it is set up, and what
# it is answered. t/60-server.t makes the same calls in the same order against the
# recording, so a step that is added, removed or moved here has to be there too.
#
# Nothing is left changed: an option and a setting of the IP blocking are given another
# value and then the one they had, and the rest is sent as it is. No option that begins
# with HTTPAPI_ is touched, since that cuts the connection.

use 5.014;
use strict;
use warnings;

use Capture::Module ();

our $VERSION = '0.001';

my $NUMBER_OPTION  = 'Log_ActiveLog_Lines';
my $BOOLEAN_OPTION = 'General_TrayBar';
my $NO_SUCH_OPTION = 'No_Such_Option';
my $NO_SUCH_PLUGIN = '00000000-0000-0000-0000-000000000000';

my %NUMBER = (v1 => 56, v2 => 57);

sub run {
  my ($rec, $api) = @_;
  $rec->begin_group("module-server-$api", $NUMBER{$api});
  my $module = Capture::Module->new($rec, $api);
  my $done   = eval { _steps($module, $api); 1 };
  my $error  = $@;
  $rec->end_group;
  die $error if !$done;    ## no critic (ErrorHandling::RequireCarping)
  return;
}

sub _steps {
  my ($module, $api) = @_;
  $module->step('the statistics',  sub { $_[0]->statistics });
  $module->step('clear the cache', sub { $_[0]->clear_cache });
  return if $api eq 'v1';

  _options($module);
  _ip_block($module);
  _plugins($module);
  return;
}

sub _options {
  my ($module) = @_;
  my $step     = sub { return $module->step(@_) };
  my $options  = $step->('the options', sub { $_[0]->options });
  my $lines    = $options->{$NUMBER_OPTION};
  my $shown    = $options->{$BOOLEAN_OPTION};

  $step->('change an option',            sub { $_[0]->set_options($NUMBER_OPTION => $lines + 1) });
  $step->('the options with the change', sub { $_[0]->options });
  $step->(
    'change it back, and say again what another is',
    sub { $_[0]->set_options($NUMBER_OPTION => "$lines", $BOOLEAN_OPTION => $shown) }
  );
  $step->('the options as they were',    sub { $_[0]->options });
  $step->('an option that is not there', sub { $_[0]->set_options($NO_SUCH_OPTION => 1) });
  return;
}

sub _ip_block {
  my ($module) = @_;
  my $step     = sub { return $module->step(@_) };
  my $blocking = $step->('the IP blocking', sub { $_[0]->ip_block });
  my $requests = $blocking->{AutoBlock}{MaxReqs};
  my $enabled  = $blocking->{AutoBlock}{Enabled};

  $step->(
    'change a setting of the IP blocking',
    sub { $_[0]->set_ip_block(AutoBlock => { MaxReqs => $requests + 1 }) }
  );
  $step->('the IP blocking with the change', sub { $_[0]->ip_block });
  $step->(
    'change it back, and say again whether it is on',
    sub { $_[0]->set_ip_block(AutoBlock => { MaxReqs => $requests, Enabled => $enabled }) }
  );
  $step->('the IP blocking as it was', sub { $_[0]->ip_block });
  return;
}

sub _plugins {
  my ($module) = @_;
  my $step     = sub { return $module->step(@_) };
  my $plugins  = $step->('the plug-ins', sub { $_[0]->plugins });
  $step->(
    'send the plug-ins as they are',
    sub { $_[0]->set_plugins(Instances => $plugins->{Instances}) }
  );
  $step->('the state of a plug-in that is not there', sub { $_[0]->plugin_state($NO_SUCH_PLUGIN) });
  return;
}

1;
