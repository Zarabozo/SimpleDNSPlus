package SimpleDNSPlus::Operations;

use 5.014;
use strict;
use warnings;

our $VERSION = '0.001';

# Where each operation can be asked for: the first version of the server that has it in
# each API. The APIs themselves say the rest: SimpleDNSPlus::API::V1 and ::V2 have a method
# of the same name for every operation their column has here.
#
# A server does not say that it lacks a command. In v1 the answer is a 404, the same as for
# a zone that does not exist, so this table is the only way to tell the two apart. It
# comes from docs/api-by-version.md, which comes from the servers.
my %FIRST_VERSION = (
  zone_groups => { v1 => '5.2', v2 => '8.0' },
  zones       => { v1 => '5.0', v2 => '8.0' },
);

# The first version of the server that has each API at all.
my %FIRST_WITH_API = (v1 => '5.0', v2 => '8.0');

sub names {
  my @names = sort keys %FIRST_VERSION;
  return @names;
}

sub is_known {
  my ($class, $operation) = @_;
  return exists $FIRST_VERSION{$operation} ? 1 : 0;
}

# The version a server must be for an operation to be there in an API, or nothing when
# every server with that API has it, which spares finding out the version.
sub needed_version {
  my ($class, $operation, $api) = @_;
  my $first = $FIRST_VERSION{$operation}{$api};
  return $first eq $FIRST_WITH_API{$api} ? undef : $first;
}

1;

__END__

=encoding UTF-8

=head1 NAME

SimpleDNSPlus::Operations - Which server versions have each operation

=head1 SYNOPSIS

  my @operations = SimpleDNSPlus::Operations->names;

  my $needed = SimpleDNSPlus::Operations->needed_version('zone_groups', 'v1');    # 5.2

=head1 DESCRIPTION

The table behind L<SimpleDNSPlus/supports>: for each operation of L<SimpleDNSPlus>, the
first version of Simple DNS Plus that has it in each of its two HTTP APIs. It is data, made
from what the servers themselves answered, and asks nothing of a server.

=head1 METHODS

=head2 names

The names of the operations, sorted. Each is also the name of a method of
L<SimpleDNSPlus>.

=head2 is_known

  SimpleDNSPlus::Operations->is_known('zones');    # 1

True when that is the name of an operation.

=head2 needed_version

  my $needed = SimpleDNSPlus::Operations->needed_version($operation, $api);

The first version of the server that has the operation in that API (C<v1> or C<v2>), or
C<undef> when every server with that API has it. The operation must be a known one.

=head1 SEE ALSO

L<SimpleDNSPlus>, where the author, copyright and license of this distribution are stated.

=cut
