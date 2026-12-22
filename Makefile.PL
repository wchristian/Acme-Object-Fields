use strictures 2;
use ExtUtils::MakeMaker;

WriteMakefile(
    NAME               => "Acme::Object::Fields",
    VERSION_FROM       => "lib/Acme/Object/Fields.pm",
    ABSTRACT_FROM      => "lib/Acme/Object/Fields.pm",
    AUTHOR             => "Christian Walde (Mithaldu)",
    LICENSE            => "perl_5",
    MIN_PERL_VERSION   => "5.040",
    CONFIGURE_REQUIRES => { "ExtUtils::MakeMaker" => 0, strictures => 2 },
    PREREQ_PM          => { experimental => 0, "List::Util" => "1.56", strictures => 2 },
    TEST_REQUIRES      => { "Test2::V0"  => 0 },
);
