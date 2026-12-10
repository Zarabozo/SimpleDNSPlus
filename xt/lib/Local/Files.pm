package Local::Files;

# The files the author tests look at, in one place so that they all agree.

use 5.014;
use strict;
use warnings;

use Exporter   qw(import);
use File::Find qw(find);

our $VERSION   = '0.001';
our @EXPORT_OK = qw(perl_files module_files);

# Every Perl file of the repository. A directory may be missing in a checkout that has
# no tools yet, or in an unpacked distribution, which leaves them out.
sub perl_files {
  my @found = ('Makefile.PL');
  my @roots = grep { -d } qw(lib t tools xt);
  find(sub { push @found, $File::Find::name if /[.](?:pm|pl|t)\z/ }, @roots);
  my @sorted = sort @found;
  return @sorted;
}

sub module_files {
  my @found;
  find(sub { push @found, $File::Find::name if /[.]pm\z/ }, 'lib');
  my @sorted = sort @found;
  return @sorted;
}

1;
