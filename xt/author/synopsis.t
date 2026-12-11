use 5.014;
use warnings;

use File::Find qw(find);
use File::Spec;
use HTTP::Response;
use Scalar::Util qw(blessed);
use Test::More;

use SimpleDNSPlus;

# The SYNOPSIS of each module is run, so that an example cannot name a method that is not
# there, or give it arguments it does not take. There is no server: every request gets no
# answer, and what a server would have returned is a stand-in. So an example is followed as
# far as the module goes before it talks to a server, which is where it checks what it was
# given, and through everything that needs no server at all.

# The version the examples are run against: the one that has every operation.
my $VERSION_WITH_EVERYTHING = '9.1';

my $URL = 'http://dns.example.net:8053';

my $ZONE_FILE = join q{},
  map { "$_\n" } '$TTL 3600',
  '@ IN SOA ns1.example.com. hostmaster.example.com. 2026010101 7200 900 1209600 3600',
  '@ IN NS ns1.example.com.',
  'ns1 IN A 192.0.2.1 ; the first name server';

my $CONFIGURATION =
    '<?xml version="1.0"?><config Version="8.0.110.0"><DNS><ResponseFiltering>'
  . '<Trusted><ip>192.0.2.1</ip></Trusted></ResponseFiltering></DNS></config>';

my $ZONE_LIST = '<?xml version="1.0"?><zones><zone name="example.com" type="primary" /></zones>';

sub an_error {
  my ($kind, %fields) = @_;
  my $fields = join ', ', map { "$_ => '$fields{$_}'" } sort keys %fields;
  return "my \$error = SimpleDNSPlus::Error::$kind->new(message => 'An example', $fields);";
}

# What an example uses without saying where it comes from, as the code that makes it.
my $TEXT      = "my \$text = q{$ZONE_FILE};";
my $CLIENT    = "my \$dns = SimpleDNSPlus->new(url => '$URL');";
my $TRANSPORT = "my \$transport = SimpleDNSPlus::Transport->new(url => '$URL');";
my %GIVEN     = (
  'lib/SimpleDNSPlus.pm'           => $TEXT,
  'lib/SimpleDNSPlus.pm ERRORS'    => $CLIENT,
  'lib/SimpleDNSPlus/API/V1.pm'    => $TRANSPORT,
  'lib/SimpleDNSPlus/API/V2.pm'    => $TRANSPORT,
  'lib/SimpleDNSPlus/Arguments.pm' =>
    q{my ($name, $given, $is_wrong, %settings) = ('example.com', '192.0.2.53', 0, Type => 'Primary');},
  'lib/SimpleDNSPlus/Error.pm'      => $CLIENT,
  'lib/SimpleDNSPlus/Error/HTTP.pm' =>
    an_error('HTTP', status => 404, method => 'GET', url => $URL),
  'lib/SimpleDNSPlus/Error/Invalid.pm'     => an_error('Invalid',   argument    => 'zone'),
  'lib/SimpleDNSPlus/Error/Parse.pm'       => an_error('Parse',     line_number => 3),
  'lib/SimpleDNSPlus/Error/Transport.pm'   => an_error('Transport', method => 'GET', url => $URL),
  'lib/SimpleDNSPlus/Error/Unsupported.pm' =>
    an_error('Unsupported', operation => 'zone_groups', server_version => '5.0.125.0'),
  'lib/SimpleDNSPlus/Operations/ZoneFiles.pm' =>
    "$TEXT open my \$backup, '>', File::Spec->devnull or die;",
  'lib/SimpleDNSPlus/Response.pm' => $CLIENT,
  'lib/SimpleDNSPlus/Server.pm'   => $TRANSPORT,
  'lib/SimpleDNSPlus/Settings.pm' =>
    q{my $has = { Enabled => JSON::PP::false(), AutoBlock => { Enabled => JSON::PP::false() } };},
  'lib/SimpleDNSPlus/UserAgent.pm' => $CLIENT,
  'lib/SimpleDNSPlus/XML.pm'       =>
    "my \$response = SimpleDNSPlus::Response->new(status => 200, bytes => q{$ZONE_LIST});",
  'lib/SimpleDNSPlus/XML/Element.pm'    => "my \$bytes = q{$CONFIGURATION};",
  'lib/SimpleDNSPlus/ZoneFile.pm'       => $TEXT,
  'lib/SimpleDNSPlus/ZoneFile/Lexer.pm' => $TEXT,
);

# The sections with an example of their own, besides the SYNOPSIS that every module has.
my %MORE_EXAMPLES = ('lib/SimpleDNSPlus.pm' => ['ERRORS']);

# The methods that talk to a server, by class. One that gets no answer has done its part.
my %ASKS_THE_SERVER = (
  'SimpleDNSPlus' => [SimpleDNSPlus::Operations->names, qw(request server_version api supports)],
  'SimpleDNSPlus::Transport' => [qw(request)],
  'SimpleDNSPlus::API::V1'   => [qw(ask look_up xml change)],
  'SimpleDNSPlus::API::V2'   => [qw(request data look_up list exact_list object exact_object put)],
  'SimpleDNSPlus::Server'    => [qw(version api at_least)],
);

# What stands for the answer of a method that returns an object of this distribution, so
# that the example goes on with the real thing.
my %STAND_IN = (
  request => sub {
    return SimpleDNSPlus::Response->new(
      status  => 200,
      reason  => 'OK',
      headers => { 'Content-Type' => 'application/json', Server => 'Simple-DNS-Plus/9.1.117' },
      bytes   => '[]',
      method  => 'GET',
      url     => $URL,
    );
  },
  zone_file =>
    sub { return SimpleDNSPlus::ZoneFile->parse(zone => 'example.com', text => $ZONE_FILE) },

  # The number of the new group, which the module takes as a number and as nothing else.
  add_zone_group => sub { return 7 },

  # Answers whose lists an example goes through.
  statistics => sub { return { Sections => [] } },
  ip_block   => sub { return { Blocked  => [] } },
);

# And for every other answer: something that can be used as a hash, a list, a text, a
# number or an object.
package Local::Blank {
  use overload
    '%{}'    => sub { return {} },
    '@{}'    => sub { return [] },
    'bool'   => sub { return 1 },
    q{""}    => sub { return '1' },
    '0+'     => sub { return 1 },
    fallback => 1;

  sub new { my $nothing; return bless \$nothing, shift }
  our $AUTOLOAD;

  sub AUTOLOAD {    ## no critic (ClassHierarchies::ProhibitAutoloading)
    my ($self) = @_;
    return if $AUTOLOAD =~ /::DESTROY\z/;
    return wantarray ? () : $self;
  }
}

sub no_answer {
  my $made_up = HTTP::Response->new(500, 'the examples have no server');    ## no critic (ProhibitMagicNumbers)
  $made_up->header('Client-Warning' => 'Internal response');
  return $made_up;
}

sub replace {
  my ($class, $name, $code) = @_;
  no strict 'refs';                                                         ## no critic (TestingAndDebugging::ProhibitNoStrict)
  no warnings 'redefine';                                                   ## no critic (TestingAndDebugging::ProhibitNoWarnings)
  *{"${class}::$name"} = $code;
  return;
}

# Every client an example makes is of the version that has everything, and nothing that
# this distribution sends reaches a network.
sub cut_off_the_network {
  my $new_agent = SimpleDNSPlus::UserAgent->can('new');
  replace(
    'SimpleDNSPlus::UserAgent',
    'new',
    sub {
      my $agent = $new_agent->(@_);
      $agent->add_handler(request_send => \&no_answer);
      return $agent;
    }
  );
  my $new_client = SimpleDNSPlus->can('new');
  replace(
    'SimpleDNSPlus',
    'new',
    sub {
      my ($class, %arguments) = @_;
      return $new_client->($class, server_version => $VERSION_WITH_EVERYTHING, %arguments);
    }
  );
  return;
}

# Only the call that the example makes returns a stand-in, and not the ones that the
# distribution makes within it, which see the error as they would.
our $DEPTH = 0;

sub answer_with_stand_ins {
  for my $class (sort keys %ASKS_THE_SERVER) {
    for my $name (@{ $ASKS_THE_SERVER{$class} }) {
      my $real = $class->can($name) or die "$class has no $name\n";
      replace(
        $class, $name,
        sub {
          my @arguments = @_;
          local $DEPTH = $DEPTH + 1;
          my $wants_list = wantarray;
          my @returned;
          my $done = eval {
            @returned = $wants_list ? $real->(@arguments) : scalar $real->(@arguments);
            1;
          };
          return $wants_list ? @returned : $returned[0] if $done;
          my $is_no_answer = blessed $@ && $@->isa('SimpleDNSPlus::Error::Transport');
          die $@                      if $DEPTH > 1 || !$is_no_answer;    ## no critic (ErrorHandling::RequireCarping)
          return $STAND_IN{$name}->() if $STAND_IN{$name};
          return $wants_list ? () : Local::Blank->new;
        }
      );
    }
  }
  return;
}

sub modules {
  my @files;
  find(sub { push @files, $File::Find::name if /[.]pm\z/ }, 'lib');
  my @sorted = sort @files;
  return @sorted;
}

# The verbatim paragraphs of a section of a file, as one piece of code.
sub example_of {
  my ($file, $title) = @_;
  open my $in, '<:encoding(UTF-8)', $file or die "Cannot read $file: $!\n";
  my $pod = do { local $/ = undef; <$in> };
  close $in or die "Cannot close $file: $!\n";
  my ($section) = $pod =~ /^=head1 \Q$title\E\n(.*?)(?=^=head1 )/ms;
  return if !defined $section;
  return join "\n", grep { /\A[ \t]/ } split /\n{2,}/, $section =~ s/\A\n+//r;
}

# Runs the code with what it prints thrown away, and returns what went wrong or nothing: the
# error it died with, or the warnings of Perl itself, which name a line of the example as
# the ones an example gives on purpose do not.
sub error_of_running {
  my ($file, $title, $code) = @_;
  my $given   = $GIVEN{"$file $title"} // $GIVEN{$file} // q{};
  my $package = 'Local::Example::' . ("$file $title" =~ s/\W/_/gr);
  my $program =
    "package $package; use 5.014; use warnings; $given\n#line 1 \"the example\"\n$code\n; 1";
  my @warnings;
  local $SIG{__WARN__} = sub {
    push @warnings, grep { / at the example line \d+[.]$/ } @_;
  };

  # The test itself writes through a copy of STDOUT that Test::More keeps.
  local *STDOUT;                     ## no critic (Variables::RequireInitializationForLocalVars)
  open STDOUT, '>', File::Spec->devnull or die "Cannot write to nowhere: $!\n";
  my $ran   = eval $program;         ## no critic (BuiltinFunctions::ProhibitStringyEval)
  my $error = $ran ? undef : "$@";
  close STDOUT or die "Cannot close nowhere: $!\n";
  $error //= join q{}, @warnings if @warnings;
  return $error;
}

cut_off_the_network();
answer_with_stand_ins();

for my $file (modules()) {
  for my $title ('SYNOPSIS', @{ $MORE_EXAMPLES{$file} // [] }) {
    my $code = example_of($file, $title);
    if (!defined $code) {
      fail("$file has no $title");
      next;
    }
    is(error_of_running($file, $title, $code), undef, "the example of $title in $file runs");
  }
}

done_testing;
