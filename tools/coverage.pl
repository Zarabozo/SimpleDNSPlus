use 5.014;
use warnings;

# Measures how much of the code in lib/ the tests run, and fails when it is less than asked.
#
#   perl tools/coverage.pl [--min PERCENT] [TEST FILES]
#
# It needs Devel::Cover. Without test files it runs everything in t/. For each module it
# prints the percentage of statements, branches, conditions and subroutines that were run,
# and --min is the least that each of those must reach over all the modules together.
#
# A module that no test loads has nothing run, whatever the numbers of the others say, so
# that is an error of its own.

use File::Find   qw(find);
use File::Temp   qw(tempdir);
use Getopt::Long qw(GetOptions);

my @CRITERIA = qw(statement branch condition subroutine);

# Each run has a database of its own, away from the repository: one that an earlier run
# left behind would be added to this one's numbers.
my $DATABASE = tempdir(CLEANUP => 1);

# Only lib/ is measured: it is selected, and every other file is ignored. The options go in
# the environment and not on the command line of each test, where the shell of some systems
# reads the "^".
my $OPTIONS = "-db,$DATABASE,-silent,1,-select,^lib/,+ignore,.";
my $PROVE   = 'my $prove = App::Prove->new; $prove->process_args(@ARGV); exit($prove->run ? 0 : 1)';

my $least = 0;
GetOptions('min=f' => \$least) or die "Usage: $0 [--min PERCENT] [TEST FILES]\n";
my @tests = @ARGV ? @ARGV : ('t');

die "$0 needs Devel::Cover, which is not installed\n" if !eval { require Devel::Cover::DB; 1 };

run_tests(@tests) or die "The tests fail, so what they cover means nothing\n";
my %total = report();

my @low = grep { $total{$_} < $least } @CRITERIA;
die "Less than $least% is covered: " . join(', ', map { "$_ $total{$_}%" } @low) . "\n" if @low;
exit 0;

sub run_tests {
  my (@files) = @_;
  local $ENV{DEVEL_COVER_OPTIONS}   = $OPTIONS;
  local $ENV{HARNESS_PERL_SWITCHES} = '-MDevel::Cover';
  return system($^X, '-MApp::Prove', '-e', $PROVE, '--', '-lr', @files) == 0;
}

# Prints the table and returns the percentage of each criterion over all the modules.
sub report {
  my $database = Devel::Cover::DB->new(db => $DATABASE)->merge_runs;
  $database->calculate_summary(map { $_ => 1 } @CRITERIA);

  my @modules = sort grep { m{\Alib/} } $database->cover->items;
  die "Devel::Cover recorded nothing about lib/\n" if !@modules;
  my %is_measured = map  { $_ => 1 } @modules;
  my @unloaded    = grep { !$is_measured{$_} } module_files();
  die "No test loads @unloaded\n" if @unloaded;

  my $format = "%-40s %9s %9s %9s %10s\n";
  printf $format, 'File', @CRITERIA;
  for my $file (@modules, 'Total') {
    printf $format, $file, map { percentage($database, $file, $_) // 'none' } @CRITERIA;
  }

  # A criterion with nothing to measure, such as no condition anywhere, is fully covered.
  my $all = '100.0';
  return map { $_ => percentage($database, 'Total', $_) // $all } @CRITERIA;
}

sub module_files {
  my @found;
  find({ no_chdir => 1, wanted => sub { push @found, $_ if /[.]pm\z/ } }, 'lib');
  my @sorted = sort @found;
  return @sorted;
}

sub percentage {
  my ($database, $file, $criterion) = @_;
  my $percentage = $database->summary($file, $criterion, 'percentage');
  return defined $percentage ? sprintf '%.1f', $percentage : undef;
}
