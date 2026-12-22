package Acme::Object::Fields;

use strictures 2;
use experimental qw( signatures postderef );
use Exporter 'import';
use List::Util 1.56 'mesh';

our $VERSION   = "0.001";
our @EXPORT_OK = qw( field_names field_classes field_refs fields );

require XSLoader;
XSLoader::load( __PACKAGE__, $VERSION );

=head1 NAME

Acme::Object::Fields - read the fields of objects made with perl's class feature

=head1 SYNOPSIS

    use Acme::Object::Fields qw( field_names field_refs fields );

    class Point { field $x :param; field @tags }
    class Point3D :isa(Point) { field $z :param }

    my $point = Point3D->new( x => 1, z => 3 );
    my @names = field_names $point;    # '$x', '@tags', '$z'
    my @refs  = field_refs $point;     # \1, [], \3
    my @pairs = fields $point;         # '$x' => \1, '@tags' => [], '$z' => \3

=head1 DESCRIPTION

Objects of classes made with C<use feature 'class'> keep their fields in
slots that perl code can't reach. This module reads them, for debugging,
dumping and comparing objects.

Every function takes a reference to such an object, and dies for anything
else. All return one entry per slot, in the order of the object's slots:
the fields of the base class come first, then those of each subclass, each
in the order of declaration. Call them in list context.

=head1 FUNCTIONS

=head2 field_names

Returns the names of the fields, with their sigils, such as C<$x> or
C<@tags>. A subclass may declare a field with the same name as one of its
base class, so names can repeat.

=head2 field_classes

Returns the name of the class that declared each field.

=head2 field_refs

Returns a reference to each field variable. These are the live variables
of the object, so changing a value through them changes the object.

=head2 fields

Returns the names and references as pairs, for example to fill a hash with
C<< my %fields = fields $object; >>, which keeps only the last of repeated
names.

=cut

sub fields ($object) { mesh [ field_names($object) ], [ field_refs($object) ] }

1;
