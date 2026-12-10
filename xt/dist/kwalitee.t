use 5.014;
use warnings;

use Module::CPANTS::Analyse;
use Test::More;

# Kwalitee is measured on a built distribution, which CI makes just before this runs.
my ($tarball) = sort glob 'SimpleDNSPlus-*.tar.gz';
plan skip_all => 'no SimpleDNSPlus-*.tar.gz here: run "make dist" first' if !defined $tarball;

my $analyser = Module::CPANTS::Analyse->new({ dist => $tarball });
$analyser->run;
my $passed = $analyser->d->{kwalitee};

# Experimental indicators come and go between releases of the analyser, and CPANTS does
# not count them either.
for my $indicator (grep { !$_->{is_experimental} } @{ $analyser->mck->get_indicators }) {
  my $name = $indicator->{name};
  ok($passed->{$name}, $name) or diag("$indicator->{error}\n$indicator->{remedy}");
}

done_testing;
