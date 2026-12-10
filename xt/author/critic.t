use 5.014;
use warnings;

use lib 'xt/lib';

use Local::Files qw(perl_files);
use Perl::Critic;
use Test::More;

my $critic = Perl::Critic->new(-profile => '.perlcriticrc');

for my $file (perl_files()) {
  my @violations = map { "$_" } $critic->critique($file);
  is_deeply(\@violations, [], $file);
}

done_testing;
