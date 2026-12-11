package SimpleDNSPlus::Operations::Zones;

use 5.014;
use strict;
use warnings;

use SimpleDNSPlus::Arguments;
use SimpleDNSPlus::Operations;

our $VERSION = '0.001';

SimpleDNSPlus::Operations->declare(zones => { v1 => '5.0', v2 => '8.0' });

my $CHECK = 'SimpleDNSPlus::Arguments';

my $NEEDS_V2 = 'the HTTP API v. 2 of Simple DNS Plus 8.0';

my %IS_ZONE_FILTER = map { $_ => 1 } qw(type group suspended account);
my %TYPE_NAME      = (primary => 'Primary', secondary => 'Secondary');

sub zones {
  my ($self, %filter) = @_;
  $CHECK->refuse_unknown(\%filter, \%IS_ZONE_FILTER);

  my ($type, $group) = @filter{qw(type group)};
  $CHECK->refuse('type', "'type' must be 'primary' or 'secondary': '$type'")
    if defined $type && !$TYPE_NAME{ lc $type };
  $CHECK->number(group => $group, 'the number of a zone group') if defined $group;
  $filter{type} = lc $type                                      if defined $type;

  return $self->_perform('zones', %filter);
}

#
# Through the API v. 1
#

# The XML list says everything about each zone, so it is asked for whole and filtered
# here: the server's own filters give names alone, or leave the group out of the answer.
sub _v1_zones {
  my ($self, %filter) = @_;
  $self->_refuse_unsupported('zones', 'account', $NEEDS_V2) if defined $filter{account};

  # "listtype" is the one spelling that gives XML on every version; 5.0 ignores "format".
  my $list  = $self->_v1->xml('zonelist', listtype => 'xml');
  my @zones = map { { Name => $_->attribute('name'), _described($_) } } $list->children('zone');
  return grep { _is_wanted($_, \%filter) } @zones;
}

# What the list says of a zone, in the words of the API v. 2.
sub _described {
  my ($element) = @_;

  # The list has "suspended" only on the zones that are.
  my $suspended = $element->attribute('suspended') // 'false';
  my %zone      = (
    Type      => $element->attribute('type'),
    Group     => 0 + $element->attribute('group'),
    Suspended => $suspended eq 'true' ? 1 : 0,
  );
  my $primary = $element->attribute('primaryIP');
  $zone{PrimaryIP} = $primary if defined $primary;
  return %zone;
}

sub _is_wanted {
  my ($zone, $filter) = @_;
  return 0 if defined $filter->{type}      && $zone->{Type} ne $filter->{type};
  return 0 if defined $filter->{group}     && $zone->{Group} != $filter->{group};
  return 0 if defined $filter->{suspended} && !$zone->{Suspended} != !$filter->{suspended};
  return 1;
}

#
# Through the API v. 2
#

sub _v2_zones {
  my ($self, %filter) = @_;
  my %query = map { $_ => $filter{$_} } grep { defined $filter{$_} } qw(type group account);
  $query{suspended} = $filter{suspended} ? 'true' : 'false' if defined $filter{suspended};

  # The server leaves Suspended out of a zone that is not.
  my @zones = map { { Suspended => 0, %{$_} } } $self->_v2->list(['zones'], %query);
  return @zones;
}

1;

__END__

=encoding UTF-8

=head1 NAME

SimpleDNSPlus::Operations::Zones - The zones of a server

=head1 SYNOPSIS

  use SimpleDNSPlus;

  my $dns = SimpleDNSPlus->new(url => 'http://dns.example.net:8053');

  for my $zone ($dns->zones(type => 'primary')) {
    say $zone->{Name}, $zone->{Suspended} ? ' (suspended)' : q{};
  }

=head1 DESCRIPTION

The methods of L<SimpleDNSPlus> that deal with zones as a whole. They are part of that
class: this is not a class to make objects of, and its methods are called on a
L<SimpleDNSPlus> object, as above.

What L<SimpleDNSPlus/OPERATIONS> says of every operation applies to these: they work the
same on every server version that has them, and say how they fail in the same way.

=head1 OPERATIONS

=head2 zones

  my @zones = $dns->zones;
  my @zones = $dns->zones(type => 'secondary', group => 5, suspended => 0);

The zones of the server, each as a hash reference:

  { Name => 'example.com', Type => 'primary', Suspended => 0 }

C<Name>, C<Type> (C<primary> or C<secondary>) and C<Suspended> (C<1> or C<0>) are always
there. The rest is what the server's own list says about a zone, which depends on its API:
through v. 2, C<IDN> for a zone whose name has characters outside ASCII (C<Name> is then
its C<xn--> form); through v. 1, C<Group>, the number of its zone group or C<0>, and
C<PrimaryIP> for a secondary zone.

Without arguments it is every zone. Each argument given leaves only the zones that match:

=over

=item type

C<primary> or C<secondary>.

=item group

The number of a zone group, or C<0> for the zones in none.

=item suspended

True for the suspended zones only, false for the others only.

=item account

The zones of an account. Only through the API v. 2: on an earlier server it is a
L<SimpleDNSPlus::Error::Unsupported>.

=back

Every version has this operation. Versions before 5.2 cannot suspend a zone, so none is.

=head1 SEE ALSO

L<SimpleDNSPlus>, where the author, copyright and license of this distribution are stated.

=cut
