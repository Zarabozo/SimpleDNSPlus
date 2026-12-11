use 5.014;
use warnings;

use File::Find qw(find);

# Writes the version of the distribution in every place that has it: each module carries
# its own $VERSION, since each can be asked for it, and the main page names it in words.
# t/00-load.t fails when they disagree. What is not in the distribution keeps its own.
#
#   perl tools/set-version.pl VERSION
#
# VERSION has two decimals, as in 4.00. The version of a trial release ends in an
# underscore and two more digits, as in 3.99_01: that is what makes CPAN treat it as one.

my $MAIN_PAGE = 'lib/SimpleDNSPlus.pm';

my ($version) = @ARGV;
die "Usage: $0 VERSION, as in 4.00, or 3.99_01 for a trial release\n"
  if !defined $version || $version !~ /\A\d+[.]\d{2}(?:_\d{2})?\z/;

for my $file (files_with_a_version()) {
  my $text  = contents_of($file);
  my $found = $text =~ s/^our \$VERSION = '[^']*';$/our \$VERSION = '$version';/m;
  $found &&= $text =~ s/^(=head1 VERSION\n\n)Version \S+[.]$/$1Version $version./m
    if $file eq $MAIN_PAGE;
  die "$file does not say its version as the others do\n" if !$found;
  write_to($file, $text);
}
say "The version is $version. Changes needs the same, with the date of the release.";

sub files_with_a_version {
  my @files;
  find({ no_chdir => 1, wanted => sub { push @files, $_ if /[.]pm\z/ } }, 'lib');
  my @sorted = sort @files;
  return @sorted;
}

# Read and written as they are: the files of the repository end their lines the same way on
# every platform.
sub contents_of {
  my ($file) = @_;
  open my $handle, '<:raw', $file or die "Cannot read $file: $!\n";
  my $text = do { local $/ = undef; <$handle> };
  close $handle or die "Cannot read $file: $!\n";
  return $text;
}

sub write_to {
  my ($file, $text) = @_;
  open my $handle, '>:raw', $file or die "Cannot write $file: $!\n";
  print {$handle} $text or die "Cannot write $file: $!\n";
  close $handle         or die "Cannot write $file: $!\n";
  return;
}
