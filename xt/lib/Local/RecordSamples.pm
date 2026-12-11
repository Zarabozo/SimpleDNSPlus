package Local::RecordSamples;

# A record of each type that some version of Simple DNS Plus keeps, for the tests that send
# them to real servers: the data of each as it was sent when the table of
# SimpleDNSPlus::RecordTypes was made.

use 5.014;
use strict;
use warnings;

our $VERSION = '0.001';

my $BASE64 = 'AwEAAaGVzdGtleWRhdGFoZXJlMTIzNDU2Nzg5MA==';
my $HEX64  = '0123456789abcdef' x 4;

# The data of a record of each type, by type, for a zone: some of it names the zone.
sub of_zone {
  my ($class, $zone) = @_;
  return (
    A          => '192.0.2.70',
    A6         => '0 2001:db8::1',
    AAAA       => '2001:db8::70',
    AFSDB      => '1 afs.example.net.',
    ATMA       => '+358.400.1234567',
    CAA        => '0 issue "ca.example.net"',
    CERT       => "1 12345 8 $BASE64",
    CNAME      => 'target.example.net.',
    DHCID      => 'AAIBY2/AuCccgoJbsaxcQc9TUapptP69lOjxfNuVAA2kjEA=',
    DLV        => "12345 8 2 $HEX64",
    DNAME      => 'target.example.net.',
    DNSKEY     => "256 3 8 $BASE64",
    DS         => "12345 8 2 $HEX64",
    HINFO      => '"PC" "Windows"',
    HTTPS      => '1 . alpn="h2"',
    LOC        => '51 30 12.748 N 0 7 39.611 W 0.00m 1m 10000m 10m',
    MB         => 'mbox.example.net.',
    MG         => 'mgroup.example.net.',
    MINFO      => 'a.example.net. b.example.net.',
    MR         => 'mrename.example.net.',
    MX         => '20 mx.example.net.',
    NAPTR      => '100 10 "u" "E2U+sip" "!^.*$!sip:info@example.net!" .',
    NS         => 'ns.example.net.',
    NSAP       => '0x47.0005.80.005a00.0000.0001.e133.ffffff000161.00',
    NSEC       => "probe-nsec3.$zone. A RRSIG NSEC",
    NSEC3      => '1 0 10 AABBCCDD 2T7B4G4VSA5SMI47K61MV5BV1A22BOJR A RRSIG',
    NSEC3PARAM => '1 0 10 AABBCCDD',
    PTR        => 'host.example.net.',
    RP         => 'admin.example.net. info.example.net.',
    RRSIG      => "A 8 2 3600 20270109033729 20261210023729 12345 $zone. $BASE64",
    RT         => '10 relay.example.net.',
    SPF        => '"v=spf1 -all"',
    SRV        => '0 5 443 server.example.net.',
    SVCB       => '1 svc.example.net.',
    TLSA       => "3 1 1 $HEX64",
    TXT        => '"plain text"',
    X25        => '"311061700956"',
  );
}

1;
