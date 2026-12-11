package Capture::Module;

# Records the module itself at work: a client of SimpleDNSPlus made here talks to the real
# server, and every request it sends goes into the recording with its answer. What the
# tests replay is then what the module asks, and not a guess at it.

use 5.014;
use strict;
use warnings;

use JSON::PP ();

use SimpleDNSPlus ();

our $VERSION = '0.001';

my $UNAUTHORIZED = 401;
my $TIMEOUT      = 30;
my $JSON         = JSON::PP->new->canonical->allow_nonref->allow_blessed;

sub new {
  my ($class, $rec, $api) = @_;
  my $self = bless { label => 'not in a step', verbose => $rec->verbose }, $class;
  my $dns  = SimpleDNSPlus->new($rec->client_arguments, api => $api, timeout => $TIMEOUT);
  $dns->user_agent->add_handler(
    response_done => sub {
      my ($response) = @_;

      # The answer that asks for the password is how HTTP works, not what the module asks.
      $rec->keep($self->{label}, $response->request, $response)
        if $response->code != $UNAUTHORIZED;
      return;
    }
  );
  $self->{dns} = $dns;
  return $self;
}

sub dns { my ($self) = @_; return $self->{dns} }

# Runs one call of the module, given as code that takes the client. Its requests are
# recorded under the label. A call that dies is part of the record like any other, so the
# error is not passed on: with verbose it is shown, like the result of one that does not.
sub step {
  my ($self, $label, $code) = @_;
  $self->{label} = $label;
  my @result = eval { $code->($self->{dns}) };
  my $error  = $@;
  if ($self->{verbose}) {
    my $outcome = $error ? 'DIED ' . ref($error) . ": $error" : $JSON->encode(\@result) . "\n";
    print "    $label => $outcome" or die "Cannot print: $!\n";
  }
  return wantarray ? @result : $result[0];
}

#
# Getting the server ready and leaving it as it was, neither of which is recorded.
#

sub remove_zones {
  my ($rec, $api, @zones) = @_;
  for my $zone (@zones) {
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
sub group {
  my ($rec, $api, $name) = @_;
  return _v2_group($rec, $name) if $api eq 'v2';
  my $list = $rec->request('groups', 'GET', '/zonegrouplist', record => 0)->decoded_content;
  my ($existing) = $list =~ /^(\d+)\s+\Q$name\E\s*$/mi;
  return $existing if defined $existing;
  my $made = $rec->request('group', 'GET', '/addzonegroup', query => [name => $name], record => 0);
  my ($number) = $made->decoded_content =~ /(\d+)/;
  return $number // die "Could not make a zone group\n";
}

sub _v2_group {
  my ($rec, $name) = @_;
  my $groups = _v2_groups($rec);
  my ($existing) = grep { lc $_->{Name} eq lc $name } @{$groups};
  return $existing->{ID} if $existing;
  my ($highest) = sort { $b <=> $a } 0, map { $_->{ID} } @{$groups};
  my $new       = { ID => $highest + 1, Name => $name };
  $rec->request('group', 'PUT', '/v2/zonegroups', json => [@{$groups}, $new], record => 0);
  return $new->{ID};
}

sub _v2_groups {
  my ($rec) = @_;
  my $answer = $rec->request('groups', 'GET', '/v2/zonegroups', record => 0);
  return JSON::PP->new->utf8->decode($answer->content);
}

# Removes the zone groups with these names, in whatever case, where they are there.
sub remove_groups_named {
  my ($rec, $api, @names) = @_;
  my %is_wanted = map { lc $_ => 1 } @names;
  if ($api eq 'v2') {
    my @kept = grep { !$is_wanted{ lc $_->{Name} } } @{ _v2_groups($rec) };
    $rec->request('clean', 'PUT', '/v2/zonegroups', json => \@kept, record => 0);
    return;
  }
  my $list = $rec->request('groups', 'GET', '/zonegrouplist', record => 0)->decoded_content;
  for my $line (split /\r?\n/, $list) {
    my ($id, $name) = $line =~ /\A(\d+)\s+(.*?)\s*\z/ or next;
    remove_group($rec, $api, $id) if $is_wanted{ lc $name };
  }
  return;
}

sub remove_group {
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
