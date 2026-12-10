package SimpleDNSPlus::API::V2;

use 5.014;
use strict;
use warnings;

use JSON::PP ();

use SimpleDNSPlus::Error::Parse;

our $VERSION = '0.001';

# Every server that has this API has it under this prefix, wherever else it may be.
my $PREFIX = 'v2';

sub new {
  my ($class, %args) = @_;
  return bless { transport => $args{transport} }, $class;
}

sub zones {
  my ($self, %filter) = @_;
  my %query = map { $_ => $filter{$_} } grep { defined $filter{$_} } qw(type group account);
  $query{suspended} = $filter{suspended} ? 'true' : 'false' if defined $filter{suspended};

  my @zones = map { _zone($_) } $self->_list(['zones'], \%query);
  return @zones;
}

sub zone_groups {
  my ($self) = @_;
  my @groups = $self->_list(['zonegroups']);
  return @groups;
}

# The server leaves Suspended out of a zone that is not.
sub _zone {
  my ($listed) = @_;
  return { Suspended => 0, %{$listed} };
}

sub _list {
  my ($self, $path, $query) = @_;
  my $response = $self->{transport}->request(GET => [$PREFIX, @{$path}], query => $query);
  my $items    = $response->json;
  return @{ _plain($items) } if ref $items eq 'ARRAY';
  return SimpleDNSPlus::Error::Parse->throw(
    message => 'The answer to GET /' . join(q{/}, $PREFIX, @{$path}) . ' is not a list');
}

# JSON's true and false become 1 and 0 all the way down: the other API has no such values,
# and what the module returns must not depend on which of the two it came through.
sub _plain {
  my ($data) = @_;
  return $data ? 1 : 0                 if JSON::PP::is_bool($data);
  return [map { _plain($_) } @{$data}] if ref $data eq 'ARRAY';
  return $data                         if ref $data ne 'HASH';
  my %plain = map { $_ => _plain($data->{$_}) } keys %{$data};
  return \%plain;
}

1;

__END__

=encoding UTF-8

=head1 NAME

SimpleDNSPlus::API::V2 - The operations, asked through the HTTP API v. 2

=head1 SYNOPSIS

  my $api   = SimpleDNSPlus::API::V2->new(transport => $transport);
  my @zones = $api->zones(type => 'primary');

=head1 DESCRIPTION

How each operation of L<SimpleDNSPlus> is asked of a server through its HTTP API v. 2, the
REST and JSON one of Simple DNS Plus 8.0 and later. It is used by L<SimpleDNSPlus>, which
checks the arguments before they get here, and its methods take and return what the methods
of the same name there do. L<SimpleDNSPlus::API::V1> does the same through the other API.

The module speaks this API's vocabulary, so there is little to translate here. One thing
is: what JSON writes as C<true> or C<false> is returned as C<1> or C<0>, in every answer and
at any depth, because the other API has no such values.

=head1 METHODS

=head2 new

  my $api = SimpleDNSPlus::API::V2->new(transport => $transport);

Takes the L<SimpleDNSPlus::Transport> that reaches the server.

=head2 zones

See L<SimpleDNSPlus/zones>. C<Suspended> is added to the zones the server leaves it out of.

=head2 zone_groups

See L<SimpleDNSPlus/zone_groups>.

=head1 SEE ALSO

L<SimpleDNSPlus>, where the author, copyright and license of this distribution are stated.

=cut
