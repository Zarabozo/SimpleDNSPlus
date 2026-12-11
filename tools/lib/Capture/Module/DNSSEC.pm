package Capture::Module::DNSSEC;

# What the module asks a server about the DNSSEC keys of a zone and its signing, and what
# it is answered. t/62-dnssec.t makes the same calls in the same order against the
# recording, so a step that is added, removed or moved here has to be there too.

use 5.014;
use strict;
use warnings;

use Capture::Module ();

our $VERSION = '0.001';

my $ZONE    = 'capture-module-dnssec.test';
my $UNKNOWN = 'capture-module-nodnssec.test';
my $KSK     = 'capture-module-ksk';
my $ZSK     = 'capture-module-zsk';
my $BOTH    = 'capture-module-both';
my $NO_KEY  = 'capture-module-nokey';
my $DAYS    = 30;
my $SHA_384 = 4;

# Only the API v. 2 has anything about DNSSEC, so there is nothing to record of the other.
my $NUMBER = 59;

sub run {
  my ($rec, $api) = @_;
  return if $api ne 'v2';
  Capture::Module::remove_zones($rec, $api, $ZONE, $UNKNOWN);

  $rec->begin_group("module-dnssec-$api", $NUMBER);
  my $module = Capture::Module->new($rec, $api);
  my $done   = eval { _steps($module); 1 };
  my $error  = $@;
  $rec->end_group;

  Capture::Module::remove_zones($rec, $api, $ZONE);
  die $error if !$done;    ## no critic (ErrorHandling::RequireCarping)
  return;
}

sub _steps {
  my ($module) = @_;
  my $step = sub { return $module->step(@_) };

  $step->('a zone',                           sub { $_[0]->create_zone($ZONE) });
  $step->('the keys of a zone that has none', sub { $_[0]->dnssec_keys($ZONE) });
  $step->('sign a zone that has no keys',     sub { $_[0]->sign_zone($ZONE, expire => $DAYS) });
  _keys($step);

  $step->('sign the zone',                  sub { $_[0]->sign_zone($ZONE, expire => $DAYS) });
  $step->('the DS records',                 sub { $_[0]->dnssec_ds($ZONE) });
  $step->('the DS records with SHA-384',    sub { $_[0]->dnssec_ds($ZONE, digest => $SHA_384) });
  $step->('delete a key',                   sub { $_[0]->delete_dnssec_key($ZONE, $ZSK) });
  $step->('delete a key that is not there', sub { $_[0]->delete_dnssec_key($ZONE, $NO_KEY) });
  $step->('the keys that are left',         sub { $_[0]->dnssec_keys($ZONE) });
  $step->('delete the other key',           sub { $_[0]->delete_dnssec_key($ZONE, $KSK) });
  $step->(
    'a key that signs both keys and the zone',
    sub { $_[0]->create_dnssec_key($ZONE, $BOTH, Type => 'simple') }
  );
  $step->('sign with that key alone', sub { $_[0]->sign_zone($ZONE, expire => $DAYS) });
  $step->(
    'the DS records, which are of that key and not of the ones that are gone',
    sub { $_[0]->dnssec_ds($ZONE) }
  );

  $step->('the keys of a zone that is not there', sub { $_[0]->dnssec_keys($UNKNOWN) });
  $step->('a key for a zone that is not there',   sub { $_[0]->create_dnssec_key($UNKNOWN, $KSK) });
  $step->('sign a zone that is not there', sub { $_[0]->sign_zone($UNKNOWN, expire => $DAYS) });
  $step->('the DS records of a zone that is not there', sub { $_[0]->dnssec_ds($UNKNOWN) });
  $step->('delete the zone',                            sub { $_[0]->delete_zone($ZONE) });
  return;
}

sub _keys {
  my ($step) = @_;
  $step->(
    'a key that signs keys',
    sub { $_[0]->create_dnssec_key($ZONE, $KSK, Type => 'KSK', Notes => 'capture') }
  );
  $step->(
    'a key that signs the zone, as the module makes one',
    sub { $_[0]->create_dnssec_key($ZONE, $ZSK) }
  );
  $step->(
    'a key whose ID is taken',
    sub { $_[0]->create_dnssec_key($ZONE, uc $ZSK, KeySize => 1024) }    ## no critic (ProhibitMagicNumbers)
  );
  $step->('the keys',                sub { $_[0]->dnssec_keys($ZONE) });
  $step->('one key',                 sub { $_[0]->dnssec_key($ZONE, $ZSK) });
  $step->('a key that is not there', sub { $_[0]->dnssec_key($ZONE, $NO_KEY) });

  $step->(
    'say of a key that it does not sign, with a note',
    sub { $_[0]->update_dnssec_key($ZONE, $ZSK, Notes => 'not yet', NoSign => 1) }
  );
  $step->('change the note alone', sub { $_[0]->update_dnssec_key($ZONE, $ZSK, Notes => 'soon') });
  $step->(
    'say that it signs, with no note',
    sub { $_[0]->update_dnssec_key($ZONE, $ZSK, Notes => q{}, NoSign => 0) }
  );
  $step->(
    'change a key that is not there',
    sub { $_[0]->update_dnssec_key($ZONE, $NO_KEY, Notes => 'none') }
  );
  return;
}

1;
