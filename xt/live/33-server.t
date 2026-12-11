use 5.014;
use warnings;

use lib 'xt/lib';

use Local::Live;
use Test::More;

# What real servers say of themselves, and changes to how they are set up, through each
# API a server has. Every change is undone, and no option that begins with HTTPAPI_ is
# touched: changing one cuts the connection, and can leave the server out of reach.

my $reason = Local::Live->missing;
plan skip_all => $reason if $reason;

my $NUMBER_OPTION  = 'Log_ActiveLog_Lines';
my $NO_SUCH_OPTION = 'No_Such_Option';
my $NO_SUCH_PLUGIN = '00000000-0000-0000-0000-000000000000';
my @V2_ONLY        = qw(ip_block options plugin_state plugins set_ip_block set_options set_plugins);

sub error_of {
  my ($code) = @_;
  my $error = eval { $code->(); 1 } ? undef : $@;
  return $error;
}

sub says_what_it_is_doing {
  my ($dns)      = @_;
  my $statistics = $dns->statistics;
  my %section    = map { $_->{ID} => $_ } @{ $statistics->{Sections} };
  ok($section{general} && $section{InReq}, 'the statistics have their sections');
  my %item = map { $_->{ID} => $_ } @{ $section{general}{Items} };
  is($item{state}{ValueText}, 'Running', 'the server says that it is running');
  like($item{uptime}{Value}, qr/\A\d+\z/, 'and for how many seconds');
  is($dns->clear_cache, undef, 'the cache is cleared');
  return;
}

sub has_one_api_only {
  my ($dns) = @_;
  for my $operation (@V2_ONLY) {
    ok(!$dns->supports($operation), "$operation is not supported through the API v. 1");
  }
  isa_ok(error_of(sub { $dns->options }), 'SimpleDNSPlus::Error::Unsupported', 'and asking anyway');
  return;
}

sub changes_an_option {
  my ($dns)   = @_;
  my $options = $dns->options;
  my $lines   = $options->{$NUMBER_OPTION};
  like($lines, qr/\A\d+\z/, 'the options have the one this test changes');
  ok(exists $options->{General_Name}, 'and the name of the server');

  my $error = error_of(
    sub {
      is($dns->set_options($NUMBER_OPTION => $lines + 1), undef,      'an option is changed');
      is($dns->options->{$NUMBER_OPTION},                 $lines + 1, 'and has its new value');
    }
  );
  $dns->set_options($NUMBER_OPTION => "$lines");
  is($error, undef, 'nothing failed on the way');
  is_deeply($dns->options, $options, 'the options are as they were');

  $error = error_of(sub { $dns->set_options($NO_SUCH_OPTION => 1) });
  isa_ok($error, 'SimpleDNSPlus::Error::Invalid', 'an option the server does not have');
  ok(!exists $dns->options->{$NO_SUCH_OPTION}, 'which is not there afterwards either');
  return;
}

sub changes_the_ip_blocking {
  my ($dns)    = @_;
  my $blocking = $dns->ip_block;
  my $requests = $blocking->{AutoBlock}{MaxReqs};
  like($requests, qr/\A\d+\z/, 'the IP blocking has the setting this test changes');

  my $error = error_of(
    sub {
      is($dns->set_ip_block(AutoBlock => { MaxReqs => $requests + 1 }),
        undef, 'a setting is changed');
      my $changed = $dns->ip_block;
      is($changed->{AutoBlock}{MaxReqs}, $requests + 1, 'and has its new value');
      $changed->{AutoBlock}{MaxReqs} = $requests;
      is_deeply($changed, $blocking, 'with everything else as it was');
    }
  );
  $dns->set_ip_block(
    AutoBlock => { MaxReqs => $requests, Enabled => $blocking->{AutoBlock}{Enabled} });
  is($error, undef, 'nothing failed on the way');
  is_deeply($dns->ip_block, $blocking, 'the IP blocking is as it was');
  return;
}

sub keeps_its_plugins {
  my ($dns) = @_;
  my $plugins = $dns->plugins;
  is(ref $plugins->{Instances}, 'ARRAY', 'the plug-ins have their list of instances');
  is($dns->set_plugins(Instances => $plugins->{Instances}), undef, 'which is sent as it is');
  is_deeply($dns->plugins, $plugins, 'and changes nothing');

  my $error = error_of(sub { $dns->plugin_state($NO_SUCH_PLUGIN) });
  ok(ref $error && $error->isa('SimpleDNSPlus::Error::HTTP') && $error->status == 404,
    'the state of a plug-in that is not there is not found');
  return;
}

sub check_api {
  my ($server, $api) = @_;
  my $dns = Local::Live->client($server, api => $api);
  says_what_it_is_doing($dns);
  return has_one_api_only($dns) if $api eq 'v1';

  changes_an_option($dns);
  changes_the_ip_blocking($dns);
  keeps_its_plugins($dns);
  return;
}

for my $server (Local::Live->servers) {
  my %has = Local::Live->apis(Local::Live->client($server));
  for my $api (grep { $has{$_} } sort keys %has) {
    subtest "server $server->{name}, through the API $api" => sub { check_api($server, $api) };
  }
}

done_testing;
