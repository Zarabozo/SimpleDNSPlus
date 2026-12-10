package Capture::Data;

# The test data both scenarios use, so that v1 and v2 answers describe the same zones.
# Every name is under .test and every address is a documentation address.

use 5.014;
use strict;
use warnings;

use Exporter qw(import);

our @EXPORT_OK = qw(
  $MAIN_ZONE $GROUP_ZONE $SECONDARY_ZONE $IDN_ZONE $TYPES_ZONE $FILE_TYPES_ZONE $STRAY_ZONE @ALL_ZONES
  $GROUP_NAME $SECOND_GROUP_NAME $RENAMED_GROUP_NAME $PRIMARY_IP
  zone_text minimal_zone_text typed_zone_text record_type_probes
);

our $MAIN_ZONE       = 'capture.test';
our $GROUP_ZONE      = 'capture-grp.test';
our $SECONDARY_ZONE  = 'capture-sec.test';
our $IDN_ZONE        = 'xn--caf-dma.test';
our $TYPES_ZONE      = 'capture-types.test';
our $FILE_TYPES_ZONE = 'capture-file.test';

# What v. 2 makes of the name "not a zone name!": it drops the spaces instead of refusing it.
our $STRAY_ZONE = 'notazonename!';

# Every zone a scenario may leave behind, for cleaning up before and after a run.
our @ALL_ZONES = (
  $MAIN_ZONE,            $GROUP_ZONE,          $SECONDARY_ZONE,      $IDN_ZONE,
  $TYPES_ZONE,           'capture-alias.test', 'capture-body.test',  'capture-bad.test',
  'capture-nodata.test', 'capture-json.test',  'capture-cross.test', $FILE_TYPES_ZONE,
  $STRAY_ZONE,
);

our $GROUP_NAME         = 'Capture group';
our $SECOND_GROUP_NAME  = 'Capture second';
our $RENAMED_GROUP_NAME = 'Capture renamed';
our $PRIMARY_IP         = '192.0.2.200';

# A zone file with the shapes a parser has to cope with: a multi-line SOA, relative and
# absolute names, an explicit TTL, a wildcard, an underscore name, a delegation with glue,
# a comment, and TXT data with a semicolon and escaped quotes.
sub zone_text {
  my ($zone) = @_;
  my @lines = (
    '$TTL 3600',
    "\@\tIN\tSOA\tns1.$zone. hostmaster.$zone. (",
    "\t\t2026010101 ; serial",
    "\t\t7200       ; refresh",
    "\t\t900        ; retry",
    "\t\t1209600    ; expire",
    "\t\t3600 )     ; minimum",
    "\@\tIN\tNS\tns1.$zone.",
    "\@\tIN\tNS\tns2.$zone.",
    "\@\tIN\tA\t192.0.2.10",
    "\@\tIN\tAAAA\t2001:db8::10",
    "\@\tIN\tMX\t10 mail.$zone.",
    "\@\tIN\tTXT\t\"v=spf1 mx -all\"",
    "ns1\tIN\tA\t192.0.2.1",
    "ns2\tIN\tA\t192.0.2.2",
    "mail\tIN\tA\t192.0.2.25 ; mail server",
    "www\t300\tIN\tCNAME\t$zone.",
    "*.wild\tIN\tA\t192.0.2.99",
    "_sip._tcp\tIN\tSRV\t10 60 5060 sip.$zone.",
    "sip\tIN\tA\t192.0.2.60",
    "quoted\tIN\tTXT\t\"text with ; semicolon\" \"and \\\"escaped\\\" quotes\"",
    "sub\tIN\tNS\tns.sub.$zone.",
    "ns.sub\tIN\tA\t192.0.2.53",
  );
  return join q{}, map { "$_\r\n" } @lines;
}

sub minimal_zone_text {
  my ($zone) = @_;
  my @lines = (
    '$TTL 3600', "\@\tIN\tSOA\tns1.$zone. hostmaster.$zone. ( 2026010101 7200 900 1209600 3600 )",
    "\@\tIN\tNS\tns1.$zone.", "ns1\tIN\tA\t192.0.2.1",
  );
  return join q{}, map { "$_\r\n" } @lines;
}

# The record type probes as a zone file, which is the other way a record reaches a server.
# It adds a record in the generic form of RFC 3597, and ends with an ordinary one to show
# whether a server keeps reading after a line it does not accept.
sub typed_zone_text {
  my ($zone) = @_;
  my @lines = map { 'probe-' . lc($_->[0]) . "\tIN\t$_->[0]\t$_->[1]" } record_type_probes();
  push @lines, "probe-generic\tIN\tTYPE65534\t\\# 4 0A000001", "probe-last\tIN\tA\t192.0.2.71";
  return minimal_zone_text($zone) . join q{}, map { "$_\r\n" } @lines;
}

# One record of each type worth knowing about, to learn which versions accept which types
# and how each stores the data. BOGUS is not a record type.
sub record_type_probes {
  my $hex40 = '123456789abcdef67890123456789abcdef67890';
  my $hex64 = '0123456789abcdef' x 4;
  return (
    [A     => '192.0.2.70'],
    [AAAA  => '2001:db8::70'],
    [AFSDB => '1 afs.example.net.'],
    [ALIAS => 'target.example.net.'],
    [CAA   => '0 issue "ca.example.net"'],
    [CNAME => 'target.example.net.'],
    [DNAME => 'target.example.net.'],
    [DS    => "12345 8 2 $hex64"],
    [HINFO => '"PC" "Windows"'],
    [HTTPS => '1 . alpn="h2"'],
    [LOC   => '51 30 12.748 N 0 7 39.611 W 0.00m 1m 10000m 10m'],
    [MX    => '20 mx.example.net.'],
    [NAPTR => '100 10 "u" "E2U+sip" "!^.*$!sip:info@example.net!" .'],
    [NS    => 'ns.example.net.'],
    [PTR   => 'host.example.net.'],
    [RP    => 'admin.example.net. info.example.net.'],
    [SPF   => '"v=spf1 -all"'],
    [SRV   => '0 5 443 server.example.net.'],
    [SSHFP => "1 1 $hex40"],
    [SVCB  => '1 svc.example.net.'],
    [TLSA  => "3 1 1 $hex64"],
    [TXT   => '"plain text"'],
    [URI   => '10 1 "https://example.net/"'],
    [BOGUS => 'data'],
  );
}

1;
