use 5.014;
use warnings;

use Test::More;

my @modules = qw(
  SimpleDNSPlus
);

use_ok($_) or BAIL_OUT("$_ failed to load") for @modules;

like(SimpleDNSPlus->VERSION, qr/\A\d+[.]\d{3}\z/, 'version uses the three-decimal format');

diag("Testing SimpleDNSPlus $SimpleDNSPlus::VERSION on Perl $] ($^O)");

done_testing;
