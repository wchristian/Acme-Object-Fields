package Acme::Object::Fields;

use strictures 2;
use experimental qw( signatures postderef );
use Exporter 'import';
use Carp 'croak';
use List::Util 1.56 qw( mesh uniq );
use builtin qw( blessed refaddr reftype );

our $VERSION   = "0.001";
our @EXPORT_OK = qw( field_names field_classes field_lines field_files field_users field_refs
  fields field_value dump_object );

my %IS_ASPECT = map +( $_ => 1 ), qw( class file line slot user );
my $ASPECTS   = join ", ", sort keys %IS_ASPECT;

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

    use Acme::Object::Fields qw( field_value dump_object );
    my $z    = field_value $point, '$z';                      # 3
    my $x    = field_value $object, '$x', user => "move";     # the $x that move uses
    my $dump = dump_object $point;                            # plain data for a dumper

    # $dump holds the following. Its files and lines are undef, because the
    # fields above have no default value.
    {
        class  => "Point3D",
        fields => [
            {
                slot => 0, name => '$x', class => "Point",
                file => undef, line => undef, users => [], value => 1,
            },
            {
                slot => 1, name => '@tags', class => "Point",
                file => undef, line => undef, users => [], value => [],
            },
            {
                slot => 2, name => '$z', class => "Point3D",
                file => undef, line => undef, users => [], value => 3,
            },
        ],
    }

=head1 DESCRIPTION

Objects of classes made with C<use feature 'class'> keep their fields in
slots that perl code can't reach. This module reads them, for debugging,
dumping and comparing objects.

Every function takes a reference to such an object, and dies for anything
else.

=head1 FUNCTIONS FOR ALL FIELDS

These return one entry per slot, in the order of the object's slots: the
fields of the base class come first, then those of each subclass, each in
the order of declaration. Call them in list context.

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
the accessors made by C<:reader> and C<:writer>, and lexical methods
(C<my method>) under their own name. Anonymous methods (C<method { ... }>)
are listed as C<__ANON__ at line 12>, with the line of their first
statement. Only methods of the class that declared the field can use it.

Perl keeps no list of a class's methods, so C<field_users> looks through
everything perl holds in memory, which takes about 1.5 ms per million
values.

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

=head1 FUNCTIONS FOR DEBUGGING

=head2 field_value

    my $z    = field_value $point, '$z';
    my $tags = field_value $point, '@tags';
    my $x    = field_value $object, '$x', class => "Point", user => "move";

Returns the value of the field with the given name, which includes the
sigil. For an array or hash field, that is a reference to the object's live
array or hash.

An object can have several fields with the same name (see L</field_names>).
C<field_value> then dies with a list of them and of what tells them apart.
To pick one, add any of these after the name:

=over

=item class

The class that declared the field.

=item file, line

Where the field was declared, which perl only keeps for fields with a
default value.

=item user

A name that L</field_users> lists for the field: a method that uses it,
C<ADJUST>, or C<__ANON__ at line 12>.

=item slot

The position of the field in the object, counted from 0.

=back

It also dies when no field matches.

=cut

sub field_value ( $object, $name, %wanted ) {
    my @unknown = grep !$IS_ASPECT{$_}, sort keys %wanted;
    croak "field_value can't pick fields by " . join( ", ", @unknown ) . ". It knows: $ASPECTS"
      if @unknown;

    my @named   = grep $_->{name} eq $name, _field_records($object);
    my @matches = grep _has_aspects( $_, %wanted ), @named;
    return _value( $matches[0] ) if @matches == 1;

    my $class = blessed $object;
    my $names = join ", ", uniq field_names($object);
    croak "The $class object has no field named $name. Its fields are: $names" if not @named;

    my ( $named, $matching ) = ( scalar @named, scalar @matches );
    my $wanted = join " and ", map "$_ " . ( $wanted{$_} // "undef" ), sort keys %wanted;
    my $list   = join "\n",    map _describe($_), @matches ? @matches : @named;
    croak "None of the $class object's $named fields named $name has $wanted:\n$list"
      if not @matches;
    my $with = $wanted ? " with $wanted" : "";
    croak "The $class object has $matching fields named $name$with."
      . " Pick one by adding one of these to the call: $ASPECTS\n$list";
}

sub _field_records ($object) {
    croak "Expected a reference to an object of a core class" if not _is_class_object($object);
    my @names   = field_names($object);
    my @classes = field_classes($object);
    my @files   = field_files($object);
    my @lines   = field_lines($object);
    my @users   = field_users($object);
    my @refs    = field_refs($object);
    return map +{
        slot  => $_,
        name  => $names[$_],
        class => $classes[$_],
        file  => $files[$_],
        line  => $lines[$_],
        users => $users[$_],
        ref   => $refs[$_],
      },
      0 .. $#names;
}

sub _has_aspects ( $field, %wanted ) {
    return not grep !_has_aspect( $field, $_, $wanted{$_} ), keys %wanted;
}

sub _has_aspect ( $field, $aspect, $wanted ) {
    return scalar grep $_ eq ( $wanted // "" ), $field->{users}->@* if $aspect eq "user";
    return ( $field->{$aspect} // "" ) eq ( $wanted // "" );
}

# A scalar field's value is the scalar itself, and an array or hash field's
# value is the reference to it.
sub _value ($field) {
    return $field->{ref} if not $field->{ref} or $field->{name} !~ /^\$/;
    return $field->{ref}->$*;
}

sub _describe ($field) {
    return "  slot $field->{slot}: " . join "; ", "class $field->{class}",
      ( defined $field->{line} ? "line $field->{line} of $field->{file}"        : () ),
      ( $field->{users}->@*    ? "used by " . join( ", ", $field->{users}->@* ) : () );
}

=head2 dump_object

Returns a snapshot of the object as plain data, for a dumper such as
L<Data::Dumper>, for comparing in tests, or for JSON:

    {
        class  => "Point3D",
        fields => [
            {
                slot  => 0,
                name  => '$x',
                class => "Point",
                file  => "point.pl",
                line  => 4,
                users => ["x"],
                value => 1,
            },
            ...
        ],
    }

Every field has the same keys. C<value> is a copy of what L</field_value>
returns for the field, and the other keys hold what C<field_value> can
pick fields by.

The values are copies, so that the snapshot stays the same when the object
changes later. Arrays, hashes and references in them are copied at any
depth, and objects of core classes in them are dumped in the same way.
Something that occurs in several places gets one copy that all the places
share, so an object that contains itself gives a dump that contains
itself. Everything else, such as objects of other kinds and code
references, is not copied.

=cut

sub dump_object ($object) { _dump( $object, {} ) }

# $seen maps the address of each original to its copy.
sub _dump ( $object, $seen ) {
    my @fields = _field_records($object);
    my $dump   = $seen->{ refaddr $object } = { class => blessed $object };
    $dump->{fields} = [ map _field_dump( $_, $seen ), @fields ];
    return $dump;
}

sub _field_dump ( $field, $seen ) {
    return {
        $field->%{qw( slot name class file line users )},
        value => _snapshot( _value($field), $seen ),
    };
}

sub _snapshot ( $value, $seen ) {
    return $value unless    #
      my $type = reftype $value;
    return $value
      if blessed $value ? !_is_class_object($value) : $type !~ /^(?:ARRAY|HASH|SCALAR|REF)$/;

    my $address = refaddr $value;
    return $seen->{$address}      if $seen->{$address};
    return _dump( $value, $seen ) if blessed $value;

    # Register each copy before filling it, so that a structure that
    # contains itself finds the copy instead of recursing forever.
    if ( $type eq "ARRAY" ) {
        my $copy = $seen->{$address} = [];
        push $copy->@*, _snapshot( $_, $seen ) for $value->@*;
        return $copy;
    }
    if ( $type eq "HASH" ) {
        my $copy = $seen->{$address} = {};
        $copy->{$_} = _snapshot( $value->{$_}, $seen ) for keys $value->%*;
        return $copy;
    }
    my $copy = $seen->{$address} = \my $target;
    $target = _snapshot( $value->$*, $seen );
    return $copy;
}

1;
