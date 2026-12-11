use 5.014;
use warnings;

use File::Find qw(find);
use Test::More;

# A link to a section that is not there still looks right in the source, and leads nowhere
# on a page. Every link from one page of this distribution to another, or to a section of
# its own page, is followed here.

my $OURS = qr/SimpleDNSPlus(?:::\w+)*/;

sub pages {
  my @files;
  find(sub { push @files, $File::Find::name if /[.]p(?:m|od)\z/ }, 'lib');
  my @sorted = sort @files;
  return @sorted;
}

sub pod_of {
  my ($file) = @_;
  open my $in, '<:encoding(UTF-8)', $file or die "Cannot read $file: $!\n";
  my $text = do { local $/ = undef; <$in> };
  close $in or die "Cannot close $file: $!\n";
  return $text =~ s/\A.*?^__END__\n//msr;
}

sub name_of {
  my ($file) = @_;
  return $file =~ s{\Alib/}{}r =~ s{[.]p(?:m|od)\z}{}r =~ s{/}{::}gr;
}

# A heading or an item as a link names it: without its formatting codes.
sub plain {
  my ($text) = @_;
  1 while $text =~ s/[[:upper:]]<<\s+(.*?)\s+>>/$1/g || $text =~ s/[[:upper:]]<([^<>]*)>/$1/g;
  return $text =~ s/\s+/ /gr =~ s/\A | \z//gr;
}

sub sections_of {
  my ($pod) = @_;
  my %is_section = map { plain($_) => 1 } $pod =~ /^=(?:head\d|item)[ \t]+(.+)$/mg;
  return \%is_section;
}

# The links of a page as [$page, $section], either of which may be missing. A link with a
# text of its own, L<text|target>, is taken by its target.
sub links_of {
  my ($pod) = @_;
  my @links;
  for my $target ($pod =~ /L<+\s*((?:[^<>]|[[:upper:]]<[^<>]*>)*?)\s*>+/g) {
    $target =~ s/\A.*[|]//s;
    next if $target =~ m{\A\w+://} || $target =~ /\Amailto:/;
    my ($page, $section) = split m{/}, $target, 2;
    push @links, [$page, defined $section ? plain($section =~ s/\A"|"\z//gr) : undef];
  }
  return @links;
}

my %pod      = map { name_of($_) => pod_of($_) } pages();
my %sections = map { $_          => sections_of($pod{$_}) } keys %pod;

for my $name (sort keys %pod) {
  my @broken;
  for my $link (links_of($pod{$name})) {
    my ($page, $section) = @{$link};
    $page = $name if !length $page;
    next if $page !~ /\A$OURS\z/;
    if (!$pod{$page}) {
      push @broken, "$page is not a page of this distribution";
      next;
    }
    push @broken, "$page has no section '$section'"
      if defined $section && !$sections{$page}{$section};
  }
  is_deeply(\@broken, [], "the links of $name lead somewhere");
}

done_testing;
