use 5.014;
use warnings;

use lib 'xt/lib';

use Local::Live;
use Test::More;
use URI;

# The transport against real servers: what the offline tests take from the recordings, and
# what no recording can show, which is authentication done by LWP over a real connection.

my $reason = Local::Live->missing;
plan skip_all => $reason if $reason;

my $ZONE = 'transport.sdnsplus-live.test';

# Text with characters of two and of three bytes in UTF-8, and what a server that keeps
# ASCII only makes of it.
my $WORDS = "\x{F1}and\x{FA} se\x{F1}al \x{20AC}";
my $ASCII = $WORDS =~ s/[^[:ascii:]]/?/gr;

my $FIRST_WITH_UNICODE_COMMENTS = 6;
my $LENGTH_REQUIRED             = 411;
my $RESTART_TRIES               = 20;

# 5.3 has Digest too, but stops altogether when its API is used to change how its API is
# reached: there the setting is changed in the program or in its configuration file.
my $FIRST_SWITCHED_BY_ITS_API = 6;

sub error_of {
  my ($code) = @_;
  my $error = eval { $code->(); 1 } ? undef : $@;
  return $error;
}

sub zone_file {
  my @lines = (
    '$TTL 3600', "\@\tIN\tSOA\tns1.$ZONE. hostmaster.$ZONE. ( 2026010101 7200 900 1209600 3600 )",
    "\@\tIN\tNS\tns1.$ZONE.", "ns1\tIN\tA\t192.0.2.1 ; $WORDS",
  );
  return join q{}, map { "$_\r\n" } @lines;
}

sub remove_zone {
  my ($dns, $has) = @_;
  $dns->request(GET => '/removezone', query => { zone => $ZONE }, any_status => 1) if $has->{v1};
  $dns->request(DELETE => ['v2', 'zones', $ZONE], any_status => 1) if $has->{v2};
  return;
}

sub answers_with_the_right_password {
  my ($server, $path) = @_;
  my $dns  = Local::Live->client($server);
  my $sent = Local::Live->authentication_log($dns);

  my $response = $dns->request(GET => $path);
  is($response->status, 200, "GET $path");
  like(
    $response->header('Server'),
    qr{\ASimple-DNS-Plus/\d+[.]\d+[.]\d+},
    'the Server header has the version'
  );
  is($sent->[0], 'none', 'the first request goes without a password');
  like($sent->[1], qr/\A(?:Basic|Digest)\z/, "and again after the challenge, with $sent->[1]");

  $dns->request(GET => $path);
  is(scalar @{$sent}, 3, 'the next request has it from the start');
  my ($major) = $response->header('Server') =~ m{/(\d+)};
  return $major;
}

sub refuses_other_passwords {
  my ($server, $path) = @_;
  my $wrong = Local::Live->client($server, password => 'not-the-password');
  my $error = error_of(sub { $wrong->request(GET => $path) });
  isa_ok($error, 'SimpleDNSPlus::Error::HTTP', 'a wrong password');
  like($error->message, qr/status 401: the server refused the user name and password\z/,
    'is refused');

  my $other_user = Local::Live->client($server, username => 'not-the-user');
  like(
    error_of(sub { $other_user->request(GET => $path) }),
    qr/status 401: the server refused/,
    'and a wrong user'
  );

  my $nobody = Local::Live->client($server, username => undef, password => undef);
  $error = error_of(sub { $nobody->request(GET => $path) });
  like(
    $error->message,
    qr/status 401: the server asks for a user name and password\z/,
    'no password is asked for one'
  );
  return;
}

# http.sys wants a length on these even when there is no body.
sub takes_requests_without_a_body {
  my ($dns, $has) = @_;
  is($dns->request(POST => '/zonelist')->status, 200, 'v1: a POST without a body') if $has->{v1};
  return                                                                           if !$has->{v2};
  for my $method (qw(POST PUT PATCH)) {
    my $response = $dns->request($method => ['v2', 'zones', $ZONE, 'suspend'], any_status => 1);
    isnt($response->status, $LENGTH_REQUIRED,
      "v2: a $method without a body gets " . $response->status);
  }
  return;
}

sub keeps_text_v1 {
  my ($dns, $kept) = @_;
  $dns->request(POST => '/updatezone', form => { zone => $ZONE, data => zone_file() });
  my $file = $dns->request(GET => '/getzone', query => { zone => $ZONE })->text;
  like($file, qr/;\s*\Q$kept\E/, 'v1: a comment sent in a form comes back in the zone file');
  return;
}

sub keeps_text_v2 {
  my ($dns, $kept) = @_;
  $dns->request(PUT => ['v2', 'zones', $ZONE, 'masterfile'], text => zone_file());
  my $file = $dns->request(GET => ['v2', 'zones', $ZONE, 'masterfile'])->text;
  like($file, qr/;\s*\Q$kept\E/, 'v2: a comment sent as text comes back in the zone file');

  my %txt = (Name => "txt.$ZONE", Type => 'TXT', TTL => 3600, Data => '"plain"', Comment => $WORDS);
  $dns->request(PATCH => ['v2', 'zones', $ZONE, 'records'], json => [\%txt]);
  my $records = $dns->request(GET => ['v2', 'zones', $ZONE, 'records'])->json;
  my ($back) = grep { $_->{Name} eq $txt{Name} } @{$records};
  is($back->{Comment}, $kept, 'v2: a comment sent as JSON comes back in the records');
  return;
}

# Requests are read as UTF-8 by every version, and answers are UTF-8. What shows it is a
# comment: 6.0 and later keep it, and the older ones keep one "?" for each character,
# not one for each byte.
sub keeps_text {
  my ($dns, $has, $major) = @_;
  my $kept = $major >= $FIRST_WITH_UNICODE_COMMENTS ? $WORDS : $ASCII;
  for my $api (grep { $has->{$_} } qw(v1 v2)) {
    remove_zone($dns, $has);
    my $error =
      error_of(sub { $api eq 'v1' ? keeps_text_v1($dns, $kept) : keeps_text_v2($dns, $kept) });
    remove_zone($dns, $has);
    is($error, undef, "$api: every request of the round trip was accepted");
  }
  return;
}

# Where a server keeps the kind of authentication it asks for: an option of v2, and on a
# server with v1 alone an attribute of the configuration that getconfig gives and
# updateconfig takes. 1 is Basic and 2 is Digest in both.
sub authentication {
  my ($dns, $has) = @_;
  return $dns->request(GET => '/v2/options')->json->{HTTPAPI_Auth} if $has->{v2};
  my ($kind) = $dns->request(GET => '/getconfig')->text =~ /<HTTPAPI\s[^>]*\bAuth="(\d+)"/;
  return $kind;
}

# The server restarts its listener when the kind of authentication changes, and the request
# that asks for the change gets no answer, so its failure says nothing and is not looked at.
sub set_authentication {
  my ($dns, $has, $kind) = @_;
  my $ignored = error_of(
    sub {
      return $dns->request(PATCH => '/v2/options', json => { HTTPAPI_Auth => $kind }) if $has->{v2};
      my $config = $dns->request(GET => '/getconfig')->text;
      $config =~ s/(<HTTPAPI\s[^>]*\bAuth=")\d+/$1$kind/;
      return $dns->request(POST => '/updateconfig', form => { data => $config });
    }
  );
  return;
}

# A new client, once the listener is back, with the list of how it authenticated.
sub client_after_restart {
  my ($server, $path) = @_;
  for my $try (1 .. $RESTART_TRIES) {
    my $dns  = Local::Live->client($server);
    my $sent = Local::Live->authentication_log($dns);
    return ($dns, $sent) if eval { $dns->request(GET => $path) };
    sleep 1;
  }
  BAIL_OUT("$server->{name} does not answer after its authentication was changed");
  return;
}

# Only when asked for, since it changes how the server is reached.
sub answers_a_digest_challenge {
  my ($server, $has, $path) = @_;
  my %kind_of = (Basic => 1, Digest => 2);
  my ($dns) = client_after_restart($server, $path);
  is(authentication($dns, $has), $kind_of{Basic}, 'the server asks for Basic') or return;

  set_authentication($dns, $has, $kind_of{Digest});
  my $error = error_of(
    sub {
      my ($digest, $sent) = client_after_restart($server, $path);
      is_deeply($sent, [qw(none Digest)],
        'after the change, the challenge is Digest and the answer is accepted');
      my $wrong = Local::Live->client($server, password => 'not-the-password');
      like(
        error_of(sub { $wrong->request(GET => $path) }),
        qr/status 401: the server refused/,
        'a wrong password is not'
      );
      $dns = $digest;
    }
  );
  set_authentication($dns, $has, $kind_of{Basic});
  is($error, undef, 'nothing failed while the server asked for Digest');

  my ($basic, $sent) = client_after_restart($server, $path);
  is_deeply($sent, [qw(none Basic)], 'the server is back to Basic');
  is(authentication($basic, $has), $kind_of{Basic}, 'and its settings say so');
  return;
}

sub check_server {
  my ($server) = @_;
  my $dns      = Local::Live->client($server);
  my %has      = Local::Live->apis($dns);
  ok($has{v1} || $has{v2}, 'has ' . join ' and ', grep { $has{$_} } sort keys %has) or return;
  my $path = $has{v1} ? '/zonelist' : '/v2/zones';

  my $major = answers_with_the_right_password($server, $path);
  refuses_other_passwords($server, $path);
  takes_requests_without_a_body($dns, \%has);
  keeps_text($dns, \%has, $major);
  answers_a_digest_challenge($server, \%has, $path)
    if $major >= $FIRST_SWITCHED_BY_ITS_API && $ENV{SDNSPLUS_TEST_SWITCH_AUTH};
  return;
}

my @servers = Local::Live->servers;
for my $server (@servers) {
  subtest "server $server->{name}" => sub { check_server($server) };
}

subtest 'a port where nothing listens' => sub {
  my $url = URI->new($servers[0]{url});
  $url->port(1);
  my $dns   = SimpleDNSPlus->new(url => "$url", timeout => 5);
  my $error = error_of(sub { $dns->request(GET => '/zonelist') });
  isa_ok($error, 'SimpleDNSPlus::Error::Transport');
  like($error->message, qr/\ANo answer to GET \Q$url\E/, 'says which request got no answer');
};

done_testing;
