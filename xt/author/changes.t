use 5.014;
use warnings;

use SimpleDNSPlus;
use Test::More;

# Between releases the newest entry is {{NEXT}}; otherwise it must be this version, dated.
# make dist refuses {{NEXT}} too, through the same script, whose complaint shows above.
system $^X, 'tools/check-changes.pl', '--allow-next', $SimpleDNSPlus::VERSION, 'Changes';
is($?, 0, 'Changes starts with {{NEXT}} or this version and its date');

done_testing;
