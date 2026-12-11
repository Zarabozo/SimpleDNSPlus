package SimpleDNSPlus::Operations::ZoneGroups;

use 5.014;
use strict;
use warnings;

use SimpleDNSPlus::Operations;

our $VERSION = '0.001';

SimpleDNSPlus::Operations->declare(zone_groups => { v1 => '5.2', v2 => '8.0' });

sub zone_groups {
  my ($self) = @_;
  return $self->_perform('zone_groups');
}

sub _v1_zone_groups {
  my ($self) = @_;
  my $list   = $self->_v1->xml('zonegrouplist', format => 'xml');
  my @groups = map { { ID => 0 + $_->attribute('id'), Name => $_->attribute('name') } }
    $list->children('zonegroup');
  return @groups;
}

sub _v2_zone_groups {
  my ($self) = @_;
  my @groups = $self->_v2->list(['zonegroups']);
  return @groups;
}

1;

__END__

=encoding UTF-8

=head1 NAME

SimpleDNSPlus::Operations::ZoneGroups - The zone groups of a server

=head1 SYNOPSIS

  use SimpleDNSPlus;

  my $dns = SimpleDNSPlus->new(url => 'http://dns.example.net:8053');

  for my $group ($dns->zone_groups) {
    say "$group->{ID}: $group->{Name}";
  }

=head1 DESCRIPTION

The methods of L<SimpleDNSPlus> that deal with zone groups, which are how Simple DNS Plus
keeps zones together that belong together. They are part of that class: this is not a
class to make objects of, and its methods are called on a L<SimpleDNSPlus> object, as
above.

What L<SimpleDNSPlus/OPERATIONS> says of every operation applies to these.

=head1 OPERATIONS

=head2 zone_groups

  my @groups = $dns->zone_groups;

The zone groups of the server, each as a hash reference:

  { ID => 5, Name => 'Customers' }

Simple DNS Plus 5.2 and later. Version 5.3 writes the names in lower case.

=head1 SEE ALSO

L<SimpleDNSPlus>, where the author, copyright and license of this distribution are stated.

=cut
