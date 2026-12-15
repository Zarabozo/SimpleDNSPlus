package Capture::Recorder;

# Sends requests to one Simple DNS Plus server and keeps every exchange, sanitized,
# so it can be written out as fixture files grouped by topic.

use 5.014;
use strict;
use warnings;

use Carp           qw(croak);
use Encode         ();
use File::Path     qw(make_path);
use HTTP::Request  ();
use JSON::PP       ();
use LWP::UserAgent ();
use MIME::Base64   qw(encode_base64);
use URI            ();

our $VERSION = '0.001';

# Only these response headers say something about the API; the rest (Date, Content-Length,
# Connection) would only add noise to the fixtures.
my @KEPT_HEADERS = qw(Allow Content-Encoding Content-Type Location Server WWW-Authenticate);

# ASCII output keeps invisible characters, such as a byte order mark, visible in the fixtures.
my $JSON = JSON::PP->new->canonical->pretty->ascii;

sub new {
  my ($class, %arg) = @_;
  for my $required (qw(name base user pass out)) {
    croak "Missing argument '$required'" if !defined $arg{$required};
  }
  my $base = $arg{base} =~ s{/+\z}{}r;
  my $host = URI->new($base)->host;
  my $ua   = LWP::UserAgent->new(
    agent   => 'SimpleDNSPlus-capture/' . $VERSION,
    timeout => $arg{timeout} // 30,
  );
  my $self = {
    name      => $arg{name},
    base      => $base,
    host      => $host,
    user      => $arg{user},
    pass      => $arg{pass},
    out       => $arg{out},
    ua        => $ua,
    group     => undef,
    groups    => 0,
    exchanges => [],
    verbose   => $arg{verbose},
    recover   => $arg{recover} // 0,
    hidden    => $arg{hidden}  // [],
  };
  return bless $self, $class;
}

sub name    { my ($self) = @_; return $self->{name} }
sub verbose { my ($self) = @_; return $self->{verbose} }

# What a client of the module needs to reach the same server.
sub client_arguments {
  my ($self) = @_;
  return (url => $self->{base}, username => $self->{user}, password => $self->{pass});
}

# Starts a new fixture file; the exchanges recorded so far are written to the previous one.
# Files are numbered in the order their groups begin. A group given a number of its own
# takes that one and leaves the count alone, so it can be recorded again by itself later
# without moving the others.
sub begin_group {
  my ($self, $group, $number) = @_;
  $self->end_group;
  $self->{group}  = $group;
  $self->{number} = $number // ++$self->{groups};
  return;
}

sub end_group {
  my ($self) = @_;
  return if !defined $self->{group};
  my $file = sprintf '%02d-%s.json', $self->{number}, $self->{group};
  my $data = { server => $self->{name}, group => $self->{group}, exchanges => $self->{exchanges} };
  $self->_write($file, $JSON->encode($data));
  $self->{exchanges} = [];
  $self->{group}     = undef;
  return;
}

# Sends one request and records it. Options:
#   query => [name => value, ...]   URL query, in this order
#   form  => [name => value, ...]   application/x-www-form-urlencoded body
#   json  => $data | $string        JSON body; a string is sent as is, to send broken JSON
#   text  => $string, type => ...   body with a content type of its own (default text/plain)
#   headers => [name => value, ...] extra request headers
#   auth  => 'none' | 'bad'         leave credentials out, or send a wrong password
#   save_as => $file                keep the answer's body in a file of its own
#   body  => 'omit'                 record the answer without its body
#   record => 0                     send without recording (set-up and clean-up)
#   tolerate => 1                   carry on when the server does not answer
#
# A server that stops answering ends the run for that server: some versions crash on
# requests they do not expect, and whatever came after would record nothing but timeouts.
sub request {
  my ($self, $label, $method, $path, %opt) = @_;
  my $uri = URI->new($self->{base} . $path);
  $uri->query_form($opt{query}) if $opt{query};
  my $request = HTTP::Request->new($method, $uri);
  my $auth    = $opt{auth} // 'ok';
  if ($auth ne 'none') {
    $request->authorization_basic($self->{user}, $auth eq 'bad' ? 'wrong-password' : $self->{pass});
  }
  my ($type, $body) = _request_body(%opt);
  if (defined $body) {
    $request->content_type($type);
    $request->content(Encode::encode('UTF-8', $body));
  }
  if (!length($body // q{}) && $method =~ /\A(?:POST|PUT|PATCH)\z/) {

    # The Windows HTTP Server API answers 411 to a body-less POST without a length.
    $request->header('Content-Length' => 0);
  }
  $request->header(@{ $opt{headers} }) if $opt{headers};

  # simple_request leaves redirects alone: where the server sends us is part of the record.
  my $response = $self->{ua}->simple_request($request);
  say sprintf '  %-4s %-6s %-60s %s', $self->{name}, $method, $uri->path_query, $response->code
    if $self->{verbose};
  my $gone = $response->header('Client-Warning') && !$opt{tolerate};
  if (defined $opt{record} && !$opt{record}) {
    $self->_server_gone($method, $uri, $response) if $gone;
    return $response;
  }

  my %sent = (method => $method, target => $self->_sanitize($uri->path_query));
  $sent{auth} = $auth if $auth ne 'ok';
  if (defined $body) {
    $sent{type} = $type;
    $sent{body} = $self->_sanitize($body);
  }
  $sent{headers} = { @{ $opt{headers} } } if $opt{headers};
  my $answer = $self->_response_record($response, %opt);
  push @{ $self->{exchanges} }, { label => $label, request => \%sent, response => $answer };
  $self->_server_gone($method, $uri, $response, $answer) if $gone;
  return $response;
}

# Keeps an exchange that something else had with the server: the module itself, when it is
# what the module asks that is being recorded.
sub keep {
  my ($self, $label, $request, $response) = @_;
  my $uri = $request->uri;
  say sprintf '  %-4s %-6s %-60s %s', $self->{name}, $request->method, $uri->path_query,
    $response->code
    if $self->{verbose};
  my %sent = (method => $request->method, target => $self->_sanitize($uri->path_query));
  my $body = $request->content;
  if (length $body) {
    $sent{type} = scalar $request->content_type;
    $sent{body} = $self->_sanitize(Encode::decode('UTF-8', $body));
  }
  my $answer = $self->_response_record($response);
  push @{ $self->{exchanges} }, { label => $label, request => \%sent, response => $answer };
  return;
}

# With a recovery time, waits for the service to be restarted (by hand, or by the Windows
# service recovery settings) and carries on, noting in the record how long it took.
sub _server_gone {
  my ($self, $method, $uri, $response, $answer) = @_;
  my $what = sprintf '%s did not answer %s %s: %s', $self->{name}, $method, $uri->path_query,
    $response->message;
  say "  $what" if $self->{verbose};
  my $started = time;
  while (time - $started < $self->{recover}) {
    sleep 3;
    my $probe = $self->{ua}->simple_request(HTTP::Request->new(GET => "$self->{base}/"));
    next if $probe->header('Client-Warning');

    # The listener answers before every zone is loaded again.
    sleep 5;
    $answer->{recovered_after_seconds} = time - $started if $answer;
    return;
  }
  croak $what;
}

# The product version as "major.minor", from the Server header. The home page of the newer
# versions is a redirect without it, so the API definition is asked as well.
sub product_version {
  my ($self) = @_;
  return $self->{product_version} if defined $self->{product_version};
  for my $path (q{/}, '/swagger.json', '/v2/swagger.json') {
    my $response = $self->request('version', 'GET', $path, record => 0);
    my ($version) = ($response->header('Server') // q{}) =~ m{Simple-DNS-Plus/(\d+[.]\d+)};
    return $self->{product_version} = $version if defined $version;
  }
  return $self->{product_version} = 0;
}

sub _request_body {
  my (%opt) = @_;
  if ($opt{form}) {
    my $encoder = URI->new('http:');
    $encoder->query_form($opt{form});
    return ('application/x-www-form-urlencoded', $encoder->query // q{});
  }
  if (exists $opt{json}) {
    my $body = ref $opt{json} ? JSON::PP->new->canonical->encode($opt{json}) : $opt{json};
    return ('application/json', $body);
  }
  if (defined $opt{text}) {
    return ($opt{type} // 'text/plain', $opt{text});
  }
  return;
}

sub _response_record {
  my ($self, $response, %opt) = @_;
  my %answer = (status => $response->code + 0);
  if ($response->header('Client-Warning')) {

    # LWP made this answer up: the server never replied.
    $answer{client_error} = $self->_sanitize($response->message);
    return \%answer;
  }
  for my $name (@KEPT_HEADERS) {
    my $value = $response->header($name);
    $answer{headers}{$name} = $self->_sanitize($value) if defined $value;
  }
  my $bytes = $response->content // q{};
  if (($opt{body} // q{}) eq 'omit') {
    $answer{body_omitted} = length $bytes;
    return \%answer;
  }
  my $text = eval { Encode::decode('UTF-8', $bytes, Encode::FB_CROAK | Encode::LEAVE_SRC) };
  if (!defined $text) {
    $answer{body_base64} = encode_base64($bytes, q{});
    return \%answer;
  }
  $text = $self->_sanitize($text);
  if ($opt{save_as}) {
    $self->_write($opt{save_as}, $text);
    $answer{body_file} = $opt{save_as};
  }
  else {
    $answer{body} = $text;
  }
  return \%answer;
}

# Fixtures are published, so nothing that identifies the test network or opens a server
# may stay in them: LAN addresses become documentation addresses (RFC 5737), and stored
# passwords, which the API returns in a reversible form, are blanked. Whoever makes the
# recording says what else is to be replaced. It is replaced in the requests as well, or a
# replay would not find them: the module sends the name of the server back in a new zone.
sub _sanitize {
  my ($self, $text) = @_;
  return $text if !defined $text;
  $text =~ s/\Q$_->[0]\E/$_->[1]/gi for @{ $self->{hidden} };

  # The address also turns up inside URL-encoded links, right after an escape like %2f.
  my $address_start = qr/(?<![.\d])|(?<=%[[:xdigit:]]{2})/;
  $text =~ s/(?:$address_start)192[.]168[.]\d{1,3}[.](\d{1,3})(?!\d)/192.0.2.$1/g;
  $text =~ s/("[\w]*Password"\s*:\s*)"[^"]*"/$1"REDACTED"/g;
  $text =~ s/(\bPassword=)"[^"]*"/$1"REDACTED"/g;
  return $text;
}

sub _write {
  my ($self, $file, $content) = @_;
  my $dir = "$self->{out}/$self->{name}";
  make_path($dir);

  # A raw handle keeps the line endings the server sent; Windows Perl would add CRs.
  open my $handle, '>:raw', "$dir/$file" or croak "Cannot write $dir/$file: $!";
  print {$handle} Encode::encode('UTF-8', $content) or croak "Cannot write $dir/$file: $!";
  close $handle                                     or croak "Cannot close $dir/$file: $!";
  return;
}

1;
