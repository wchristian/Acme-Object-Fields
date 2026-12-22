package Acme::Object::Fields;

use strictures 2;
use experimental qw( signatures postderef );
use Exporter 'import';
use List::Util 1.56 qw( mesh uniq );

our $VERSION = "0.001";
our @EXPORT_OK =
  qw( field_names field_classes field_lines field_files field_users field_refs fields );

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

    # to tell apart fields with the same name
    use Acme::Object::Fields qw( field_lines field_users );
    my @lines = field_lines $object;    # the line of each field's declaration
    my @users = field_users $object;    # the methods that use each field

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
C<@tags>. Names can repeat: a subclass may declare a field with the same
name as one of its base class, and a class may declare several fields with
the same name in separate blocks. L</field_lines> and L</field_users> tell
such fields apart.

=head2 field_classes

Returns the name of the class that declared each field.

=head2 field_lines

Returns the line on which each field was declared. Perl only keeps the
line for fields with a default value, such as C<field $x = 1;>, so the
entry for a field without one is C<undef>.

=head2 field_files

Returns the file in which each field was declared, with the same limit as
L</field_lines>.

=head2 field_users

Returns an array reference per field, with the names of the methods that
use it, sorted, and C<ADJUST> if an C<ADJUST> block uses it. That includes
the accessors made by C<:reader> and C<:writer>. Only methods of the class
that declared the field can use it. Methods are found in the
class's symbol table, so lexical methods (C<my method>) and anonymous ones
(C<method { ... }>) are missing.

=cut

sub field_users ($object) {
    return map [ sort { $a cmp $b } uniq $_->@* ], _field_users($object);
}

# Register the XSUBs behind :reader and :writer, because perl 5.45.6 and later
# implement these accessors as XSUBs that keep the field's slot in the sub
# itself, and field_users can only recognise them by their C functions.
# Older perls compile accessors as ordinary methods, and don't all know the
# attributes, so the probe class is compiled only where it is needed.
_register_accessor($_) for _accessor_xsubs();

sub _accessor_xsubs {
    return if $] < 5.045006;
    die $@ unless    #
      eval q{
        use experimental 'class';
        class Acme::Object::Fields::AccessorProbe {
            field $scalar :reader :writer;
            field @array :reader;
            field %hash :reader;
        }
        1;
      };
    return map Acme::Object::Fields::AccessorProbe->can($_), qw( scalar set_scalar array hash );
}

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
