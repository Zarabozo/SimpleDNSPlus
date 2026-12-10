use 5.014;
use warnings;

use File::Find qw(find);
use Test::More;

# Found on disk instead of listed here, so that a new module cannot be left out.
my @modules;
find(
  sub {
    return if !/[.]pm\z/;
    push @modules, ($File::Find::name =~ s{\Alib/}{}r =~ s{[.]pm\z}{}r =~ s{/}{::}gr);
  },
  'lib'
);
@modules = sort @modules;

ok(scalar(grep { $_ eq 'SimpleDNSPlus' } @modules), 'the modules were found');

for my $module (@modules) {
  use_ok($module) or BAIL_OUT("$module failed to load");
  is($module->VERSION, SimpleDNSPlus->VERSION, "$module has the version of the distribution");
}

like(SimpleDNSPlus->VERSION, qr/\A\d+[.]\d{3}\z/, 'version uses the three-decimal format');

diag("Testing SimpleDNSPlus $SimpleDNSPlus::VERSION on Perl $] ($^O)");

done_testing;
