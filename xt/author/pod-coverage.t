use 5.014;
use warnings;

use lib 'xt/lib';

use Local::Files qw(module_files);
use Pod::Coverage;
use Test::More;

for my $file (module_files()) {
  my $module = ($file =~ s{\Alib/}{}r =~ s{[.]pm\z}{}r =~ s{/}{::}gr);
  require_ok($module);

  my $coverage = Pod::Coverage->new(package => $module, pod_from => $file);
  my $rating   = $coverage->coverage;

  my @naked = $coverage->naked;
  ok(!@naked, "$module is documented") or diag("Not documented: @naked");

  # A module with nothing public to document has no rating, and that is not a failure.
  ok(defined $rating || $coverage->why_unrated =~ /no public symbols/, "$module can be rated")
    or diag($coverage->why_unrated);
}

done_testing;
