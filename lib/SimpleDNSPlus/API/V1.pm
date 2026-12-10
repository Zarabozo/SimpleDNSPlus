package SimpleDNSPlus::API::V1;

use 5.014;
use strict;
use warnings;

use SimpleDNSPlus::Error::Unsupported;
use SimpleDNSPlus::XML;

our $VERSION = '0.001';

sub new {
  my ($class, %args) = @_;
  return bless { transport => $args{transport}, server => $args{server} }, $class;
}

# The XML list says everything about each zone, so it is asked for whole and filtered
# here: the server's own filters give names alone, or leave the group out of the answer.
sub zones {
  my ($self, %filter) = @_;
  $self->_refuse_argument('zones', 'account') if defined $filter{account};

  # "listtype" is the one spelling that gives XML on every version; 5.0 ignores "format".
  my $list  = $self->_xml('/zonelist', listtype => 'xml');
  my @zones = grep { _is_wanted($_, \%filter) } map { _zone($_) } $list->children('zone');
  return @zones;
}

sub zone_groups {
  my ($self) = @_;
  my $list   = $self->_xml('/zonegrouplist', format => 'xml');
  my @groups = map { { ID => 0 + $_->attribute('id'), Name => $_->attribute('name') } }
    $list->children('zonegroup');
  return @groups;
}

sub _xml {
  my ($self, $path, @query) = @_;
  my $response = $self->{transport}->request(GET => $path, query => \@query);
  return SimpleDNSPlus::XML->parse($response->bytes);
}

# A zone as the API v. 2 would describe it.
sub _zone {
  my ($listed) = @_;

  # The list has "suspended" only on the zones that are.
  my $suspended = $listed->attribute('suspended') // 'false';
  my %zone      = (
    Name      => $listed->attribute('name'),
    Type      => $listed->attribute('type'),
    Group     => 0 + $listed->attribute('group'),
    Suspended => $suspended eq 'true' ? 1 : 0,
  );
  my $primary = $listed->attribute('primaryIP');
  $zone{PrimaryIP} = $primary if defined $primary;
  return \%zone;
}

sub _is_wanted {
  my ($zone, $filter) = @_;
  return 0 if defined $filter->{type}      && $zone->{Type} ne $filter->{type};
  return 0 if defined $filter->{group}     && $zone->{Group} != $filter->{group};
  return 0 if defined $filter->{suspended} && !$zone->{Suspended} != !$filter->{suspended};
  return 1;
}

sub _refuse_argument {
  my ($self, $operation, $argument) = @_;
  return SimpleDNSPlus::Error::Unsupported->throw(
    message        => "'$argument' of '$operation' needs the HTTP API v. 2 of Simple DNS Plus 8.0",
    operation      => $operation,
    server_version => $self->{server}->version,
  );
}

1;

__END__

=encoding UTF-8

=head1 NAME

SimpleDNSPlus::API::V1 - The operations, asked through the HTTP API v. 1

=head1 SYNOPSIS

  my $api   = SimpleDNSPlus::API::V1->new(transport => $transport, server => $server);
  my @zones = $api->zones(type => 'primary');

=head1 DESCRIPTION

How each operation of L<SimpleDNSPlus> is asked of a server through its HTTP API v. 1, the
command style one that Simple DNS Plus has had since 5.0, and how the plain text and XML it
answers are turned into what L<SimpleDNSPlus> returns. It is used by L<SimpleDNSPlus>,
which checks the arguments before they get here, and its methods take and return what the
methods of the same name there do. L<SimpleDNSPlus::API::V2> does the same through the
other API.

L<SimpleDNSPlus> describes its results in the vocabulary of the API v. 2, so this is where
the translating is done.

=head1 METHODS

=head2 new

  my $api = SimpleDNSPlus::API::V1->new(transport => $transport, server => $server);

Takes the L<SimpleDNSPlus::Transport> that reaches the server and the
L<SimpleDNSPlus::Server> that knows its version.

=head2 zones

See L<SimpleDNSPlus/zones>. The whole list is asked for and filtered here. The filter
C<account> is a L<SimpleDNSPlus::Error::Unsupported>: this API knows nothing of it.

=head2 zone_groups

See L<SimpleDNSPlus/zone_groups>.

=head1 SEE ALSO

L<SimpleDNSPlus>, where the author, copyright and license of this distribution are stated.

=cut
