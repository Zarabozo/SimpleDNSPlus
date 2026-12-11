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

1;
