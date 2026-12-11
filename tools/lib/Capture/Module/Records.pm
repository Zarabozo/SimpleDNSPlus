package Capture::Module::Records;

# What the module asks a server to read and change the records of a zone, and what it is
# answered. t/64-records.t makes the same calls in the same order against the recording,
# so a step that is added, removed or moved here has to be there too.

use 5.014;
use strict;
use warnings;

use Capture::Module ();

our $VERSION = '0.001';

my $ZONE    = 'capture-module-records.test';
my $UNKNOWN = 'capture-module-norecords.test';
my @ZONES   = ($ZONE, $UNKNOWN);

# The zone as it is made, with a serial number that does not depend on the day.
my $SOA  = "ns1.$ZONE. hostmaster.$ZONE.";
my $FILE = join q{}, map { "$_\r\n" } '$TTL 3600',
  "\@\tIN\tSOA\t$SOA ( 2026010101 7200 900 1209600 3600 )",
  "\@\tIN\tNS\tns1.$ZONE.", "ns1\tIN\tA\t192.0.2.1";
my $NEW_SOA = "$SOA 2030010101 7200 900 1209600 3600";

# 5.0 does not keep the comment of a record that is sent in a command, and suspends no
# zone.
my $FIRST_WITH_MORE = 5.2;

my %NUMBER = (v1 => 60, v2 => 61);

sub run {
  my ($rec, $api) = @_;
  Capture::Module::remove_zones($rec, $api, @ZONES);

  $rec->begin_group("module-records-$api", $NUMBER{$api});
  my $module = Capture::Module->new($rec, $api);
  my $done   = eval { _steps($module, $rec->product_version >= $FIRST_WITH_MORE); 1 };
  my $error  = $@;
  $rec->end_group;

  Capture::Module::remove_zones($rec, $api, @ZONES);
  die $error if !$done;    ## no critic (ErrorHandling::RequireCarping)
  return;
}

sub _steps {
  my ($module, $has_more) = @_;
  my $step = sub { return $module->step(@_) };

  $step->('a zone',      sub { $_[0]->set_zone_file($ZONE, $FILE) });
  $step->('its records', sub { $_[0]->records($ZONE) });
  _additions($step);
  _replacements($step, $has_more);
  _changes($step);
  _removals($step);
  _all_at_once($step);

  $step->('the records of a zone that is not there', sub { $_[0]->records($UNKNOWN) });
  $step->(
    'add a record to a zone that is not there',
    sub { $_[0]->add_record($UNKNOWN, Name => "www.$UNKNOWN", Type => 'A', Data => '192.0.2.1') }
  );
  _suspended($step) if $has_more;
  $step->('delete the zone', sub { $_[0]->delete_zone($ZONE) });
  return;
}

sub _additions {
  my ($step) = @_;
  $step->(
    'add a record',
    sub { $_[0]->add_record($ZONE, Name => "www.$ZONE", Type => 'a', Data => '192.0.2.10') }
  );

  # 5.0 is not sent this one: the module knows that it would lose the comment.
  # It has no TTL of its own, as the record that its name has already: the records of one
  # name and type are served with one TTL, and a zone file from 6.0 on says only one.
  $step->(
    'add a record with a comment',
    sub {
      $_[0]->add_record(
        $ZONE,
        Name    => "www.$ZONE.",
        Type    => 'A',
        Data    => '192.0.2.11',
        Comment => 'second'
      );
    }
  );
  $step->(
    'add a record with a TTL',
    sub {
      $_[0]->add_record($ZONE, Name => "ttl.$ZONE", Type => 'A', Data => '192.0.2.12', TTL => 120);
    }
  );
  $step->(
    'add a record at the name of the zone',
    sub { $_[0]->add_record($ZONE, Name => $ZONE, Type => 'TXT', Data => '"at the top"') }
  );
  $step->(
    'add a record that is there',
    sub { $_[0]->add_record($ZONE, Name => "www.$ZONE", Type => 'A', Data => '192.0.2.10') }
  );
  $step->(
    'add a record with data that cannot be',
    sub { $_[0]->add_record($ZONE, Name => "bad.$ZONE", Type => 'A', Data => 'nothing') }
  );
  $step->('the records after adding', sub { $_[0]->records($ZONE) });
  return;
}

sub _replacements {
  my ($step, $has_comments) = @_;
  my @comment = $has_comments ? (Comment => 'only') : ();
  $step->(
    'replace the records of a name and type',
    sub {
      $_[0]->replace_records(
        $ZONE,
        Name => "www.$ZONE",
        Type => 'A',
        Data => '192.0.2.20',
        TTL  => 300,
        @comment
      );
    }
  );
  $step->(
    'replace records that are not there',
    sub {
      $_[0]->replace_records($ZONE, Name => "new.$ZONE", Type => 'AAAA', Data => '2001:db8::1');
    }
  );
  $step->(
    'give the zone another SOA record',
    sub {
      $_[0]->replace_records($ZONE, Name => $ZONE, Type => 'SOA', Data => $NEW_SOA, TTL => 3600);
    }
  );
  $step->('the records after replacing', sub { $_[0]->records($ZONE) });
  return;
}

sub _changes {
  my ($step) = @_;
  $step->(
    'several changes',
    sub {
      $_[0]->change_records(
        $ZONE,
        { Name   => "a.$ZONE", Type => 'A',         Data => '192.0.2.31' },
        { Name   => "a.$ZONE", Type => 'AAAA',      Data => '2001:db8::31' },
        { Name   => "a.$ZONE", Type => 'TXT',       Data => '"a"' },
        { Remove => 1,         Name => "new.$ZONE", Type => 'AAAA' },
      );
    }
  );
  $step->(
    'a good change and a bad one',
    sub {
      $_[0]->change_records(
        $ZONE,
        { Name => "good.$ZONE", Type => 'A', Data => '192.0.2.40' },
        { Name => "bad.$ZONE",  Type => 'A', Data => 'nothing' },
      );
    }
  );
  $step->('the records after changing', sub { $_[0]->records($ZONE) });
  return;
}

sub _removals {
  my ($step) = @_;
  $step->(
    'remove a record by its data',
    sub { $_[0]->remove_records($ZONE, Name => "a.$ZONE", Type => 'A', Data => '192.0.2.31') }
  );
  $step->('remove every record of a name', sub { $_[0]->remove_records($ZONE, Name => "A.$ZONE") });
  $step->(
    'remove the records of a name that has none',
    sub { $_[0]->remove_records($ZONE, Name => "none.$ZONE") }
  );
  $step->(
    'remove every record of a name and type',
    sub { $_[0]->remove_records($ZONE, Name => $ZONE, Type => 'txt') }
  );
  $step->(
    'remove a record that is not there',
    sub { $_[0]->remove_records($ZONE, Name => "none.$ZONE", Type => 'A', Data => '192.0.2.250') }
  );
  $step->('the records after removing', sub { $_[0]->records($ZONE) });
  return;
}

# Every record of the zone but the ones of "www" and "good", and one more.
sub _all_at_once {
  my ($step) = @_;
  $step->(
    'every record at once',
    sub {
      my ($dns) = @_;
      my @kept = grep { $_->{Name} !~ /\A(?:www|good)[.]/ } $dns->records($ZONE);
      $dns->set_records($ZONE, @kept, { Name => "set.$ZONE", Type => 'A', Data => '192.0.2.50' });
    }
  );
  $step->('the records after setting them', sub { $_[0]->records($ZONE) });
  return;
}

sub _suspended {
  my ($step) = @_;
  $step->('suspend the zone',                sub { $_[0]->suspend_zone($ZONE) });
  $step->('the records of a suspended zone', sub { $_[0]->records($ZONE) });
  $step->(
    'add a record to a suspended zone',
    sub { $_[0]->add_record($ZONE, Name => "idle.$ZONE", Type => 'A', Data => '192.0.2.60') }
  );
  $step->('the records of a suspended zone, after adding', sub { $_[0]->records($ZONE) });
  return;
}

1;
