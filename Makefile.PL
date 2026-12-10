use 5.014;
use warnings;

use ExtUtils::MakeMaker 6.64;

WriteMakefile(
  NAME               => 'SimpleDNSPlus',
  AUTHOR             => 'Francisco Zarabozo <zarabozo@cpan.org>',
  VERSION_FROM       => 'lib/SimpleDNSPlus.pm',
  ABSTRACT_FROM      => 'lib/SimpleDNSPlus.pm',
  LICENSE            => 'perl_5',
  MIN_PERL_VERSION   => '5.014',
  CONFIGURE_REQUIRES => { 'ExtUtils::MakeMaker' => '6.64' },
  TEST_REQUIRES      => {
    'Carp'           => '0',
    'Digest::MD5'    => '0',
    'File::Find'     => '0',
    'HTTP::Response' => '0',
    'MIME::Base64'   => '0',
    'Test::More'     => '0.98',
  },
  PREREQ_PM => {
    'Carp'           => '0',
    'Encode'         => '0',
    'HTTP::Request'  => '0',
    'HTTP::Status'   => '0',
    'JSON::PP'       => '2',
    'LWP::UserAgent' => '6',
    'URI'            => '0',
  },
  test  => { RECURSIVE_TEST_FILES => 1 },
  clean => { FILES                => 'SimpleDNSPlus-* cover_db' },

  # GNU tar options: on Windows every file would otherwise go in as executable, and with
  # the local owner's name. Under nmake, cmd reads a "/" after a word as a switch, so the
  # script's path takes DFSEP.
  dist => {
    TARFLAGS => '--owner=0 --group=0 --mode=a-x,u=rwX,go=rX -cvf',
    PREOP    => '$(PERL) tools$(DFSEP)check-changes.pl $(VERSION) $(DISTVNAME)$(DFSEP)Changes',
  },
  META_MERGE => {
    'meta-spec'    => { version => 2 },
    dynamic_config => 0,
    prereqs        => {
      develop => {
        requires => {
          'Devel::Cover'            => '0',
          'Module::CPANTS::Analyse' => '1.00',
          'Perl::Critic'            => '0',
          'Perl::Tidy'              => '20260826',
          'Test::Pod'               => '1.52',
          'Test::Pod::Coverage'     => '1.10',
        },
      },
    },
    resources => {
      license    => ['https://dev.perl.org/licenses/'],
      homepage   => 'https://github.com/Zarabozo/SimpleDNSPlus',
      bugtracker => { web => 'https://github.com/Zarabozo/SimpleDNSPlus/issues' },
      repository => {
        type => 'git',
        url  => 'https://github.com/Zarabozo/SimpleDNSPlus.git',
        web  => 'https://github.com/Zarabozo/SimpleDNSPlus',
      },
    },
  },
);
