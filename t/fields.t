# Tests Acme::Object::Fields, which reads the fields of objects made with perl's class feature.
use strictures 2;
use Test2::V0;
use experimental qw( signatures postderef class );
use Acme::Object::Fields qw( field_names field_classes field_lines field_files field_users
  field_refs fields field_value dump_object );

run();
done_testing;

sub run {

    # Collect warnings, because strictures 2 leaves perl's internal warnings
    # non-fatal, and those are the ones that reference counting errors in the
    # XS code cause.
    my @warnings;
    local $SIG{__WARN__} = sub ($warning) { push @warnings, $warning; warn $warning };

    test_names_and_classes();
    test_lines_and_files();
    test_users();
    test_refs();
    test_field_value();
    test_dump_object();
    is \@warnings, [], "Acme::Object::Fields causes no warnings in any of these tests";
    return;
}

sub test_names_and_classes {
    my $point3d = Point3D->new( x => 1, y => 2, z => 3 );

    is [ field_names +Point->new ], [qw( $x $y @tags )],
      "field_names lists a class's fields in declaration order";
    is [ field_names $point3d ], [qw( $x $y @tags $z %meta )],
      "field_names lists the base class's fields before the subclass's";
    is [ field_names +Shadow->new ], [qw( $x $y @tags $x )],
      "field_names lists both fields when a subclass repeats a base class field's name";
    is [ field_names +EmptyChild->new ], [qw( $x $y @tags )],
      "field_names lists the base class's fields for a subclass without fields of its own";
    is [ field_names +Empty->new ], [], "field_names returns nothing for a class without fields";
    like dies { field_names( bless {}, "Plain" ) },
      at_this_file("Expected a reference to an object of a core class"),
      "field_names dies for an object that isn't made with the class feature";

    is [ field_classes $point3d ], [qw( Point Point Point Point3D Point3D )],
      "field_classes names the class that declared each field";
    return;
}

sub at_this_file ($message) {
    my $file = __FILE__;
    return qr/^\Q$message\E at \Q$file\E line \d+\.$/;
}

sub test_lines_and_files {
    my $lines = Lines->new;
    my ( $first_line, undef, undef, $last_line ) = field_refs $lines;
    is [ field_lines $lines ], [ $first_line->$*, undef, undef, $last_line->$* ],
      "field_lines gives the line of each field with a default, and undef for the others";
    is [ field_files $lines ], [ __FILE__, undef, undef, __FILE__ ],
      "field_files gives the file of each field with a default, and undef for the others";

    my $lines_child = LinesChild->new;
    my $child_line  = ( field_refs $lines_child )[4];
    is [ field_lines $lines_child ],
      [ $first_line->$*, undef, undef, $last_line->$*, $child_line->$* ],
      "field_lines gives the lines of base class fields before the subclass's";
    return;
}

sub test_users {
    is [ field_users +Nested->new ], [ ["meep"], [qw( marp moop )], [qw( ADJUST get_y )] ],
      "field_users tells apart fields with the same name by the methods that use them";
    is [ field_users +Point3D->new ], [ ["x"], [], [], [], [] ],
      "field_users lists :reader methods, and nothing for fields that no method uses";
    is [ field_users +Derived->new ], [ ["ADJUST"], ["get_derived"] ],
      "field_users lists the methods of the class that declared each field";

    my $anonymous = Anonymous->new;
    my ( undef, $default_line ) = $anonymous->getter->($anonymous);
    my ( undef, $made_line )    = $anonymous->maker->($anonymous);
    is [ field_users $anonymous ],
      [ ["__ANON__ at line $default_line"], [ "__ANON__ at line $made_line", "maker" ],
        ["getter"] ],
      "field_users lists anonymous methods with the line of their first statement";

    # perl knows :writer and lexical methods from 5.42 on.
    return if $] < 5.042;
    die $@ unless    #
      eval q{ class Written { field $first = 1; field $w :reader :writer; } 1 };
    is [ field_users +Written->new ], [ [], [qw( set_w w )] ], "field_users lists :writer methods";
    die $@ unless    #
      eval q{ class Lexical { field $secret = 1; my method peek { $secret } } 1 };
    is [ field_users +Lexical->new ], [ ["peek"] ],
      "field_users lists lexical methods by their name";
    return;
}

sub test_refs {
    is [ field_refs +Point3D->new( x => 1, y => 2, z => 3 ) ],
      [ \1, \2, [qw( a b )], \3, { k => "v" } ],
      "field_refs returns references to the values of all fields";

    my $point = Point->new( x => 1, y => 2 );
    my ($x_ref) = field_refs $point;
    $x_ref->$* = 42;
    is $point->x, 42, "field_refs returns the object's live field variables";

    is [ fields $point ], [ '$x' => \42, '$y' => \2, '@tags' => [qw( a b )] ],
      "fields pairs each field's name with its reference";
    return;
}

sub test_field_value {
    my $point3d = Point3D->new( x => 1, y => 2, z => 3 );
    my $nested  = Nested->new;
    my $shadow  = Shadow->new;
    my $file    = __FILE__;
    my @lines   = field_lines $nested;

    is field_value( $point3d, '$z' ), 3, "field_value returns the value of a scalar field";
    ref_is field_value( $point3d, '@tags' ), ( field_refs $point3d )[2],
      "field_value returns the object's live array for an array field";
    ref_is field_value( $point3d, '%meta' ), ( field_refs $point3d )[4],
      "field_value returns the object's live hash for a hash field";

    is field_value( $nested, '$x', user => "marp" ), 2,
      "field_value picks a field by a method that uses it";
    is field_value( $nested, '$x', line  => $lines[0] ), 1, "field_value picks a field by its line";
    is field_value( $nested, '$x', slot  => 1 ),         2, "field_value picks a field by its slot";
    is field_value( $shadow, '$x', class => "Shadow" ), "shadow",
      "field_value picks a field by the class that declared it";
    is field_value( $shadow, '$x', class => "Point", file => $file ), 0,
      "field_value picks a field by several aspects";

    my $candidates = "  slot 0: class Nested; line $lines[0] of $file; used by meep\n"
      . "  slot 1: class Nested; line $lines[1] of $file; used by marp, moop";
    my $several = 'The Nested object has 2 fields named $x.'
      . " Pick one by adding one of these to the call: class, file, line, slot, user\n$candidates";
    like dies { field_value $nested, '$x' }, at_this_file($several),
      "field_value dies with a list of the fields when several have the name";
    my $none =
      q{None of the Nested object's 2 fields named $x has slot 0 and user none:} . "\n$candidates";
    like dies { field_value $nested, '$x', user => "none", slot => 0 }, at_this_file($none),
      "field_value dies with a list of the fields when none of that name matches";
    my $missing =
      'The Point3D object has no field named $nope. Its fields are: $x, $y, @tags, $z, %meta';
    like dies { field_value $point3d, '$nope' }, at_this_file($missing),
      "field_value dies with the names of all fields when none has the name";
    like dies { field_value $point3d, '$x', method => "x" },
      at_this_file(
        "field_value can't pick fields by method. It knows: class, file, line, slot, user"),
      "field_value dies when asked to pick by something it doesn't know";
    return;
}

sub test_dump_object {
    my $outer = Outer->new( inner => Inner->new( id => 7 ) );
    my $line  = $outer->line;
    my %here  = ( class => "Outer", file => __FILE__, users => [] );
    my %inner = ( slot  => 0, name => '$id', class => "Inner", file => undef, line => undef );
    my $dump  = dump_object $outer;
    is $dump,
      {
        class  => "Outer",
        fields => [
            { %here, slot => 0, name => '$line', line => $line, value => $line, users => ["line"] },
            { %here, slot => 1, name => '@list', line => $line + 1, value => [ 1, [2] ] },
            { %here, slot => 2, name => '%map',  line => $line + 2, value => { k => "v" } },
            {
                %here,
                slot  => 3,
                name  => '$inner',
                file  => undef,
                line  => undef,
                value => { class => "Inner", fields => [ { %inner, users => [], value => 7 } ] },
            },
        ],
      },
      "dump_object gives the class and every field, and dumps objects in fields the same way";

    push field_value( $outer, '@list' )->@*, 3;
    field_value( $outer, '@list' )->[1][0] = 9;
    is $dump->{fields}[1]{value}, [ 1, [2] ],
      "dump_object copies arrays at any depth, so the dump stays the same when the object changes";

    my ( $first, $second ) = ( Node->new, Node->new );
    $first->link($second);
    $second->link($first);
    my $cycle = dump_object $first;
    ref_is $cycle->{fields}[0]{value}{fields}[0]{value}, $cycle,
      "dump_object gives an object that contains itself a dump that contains itself";

    my $shared = [1];
    my $pair   = dump_object +Pair->new( left => $shared, right => $shared );
    ref_is $pair->{fields}[0]{value}, $pair->{fields}[1]{value},
      "dump_object gives an array that occurs in two fields one copy for both";

    my $plain = bless {}, "Plain";
    my $code  = sub { };
    my $kept  = dump_object +Pair->new( left => $plain, right => $code );
    ref_is $kept->{fields}[0]{value}, $plain,
      "dump_object keeps objects of other kinds as they are";
    ref_is $kept->{fields}[1]{value}, $code, "dump_object keeps code references as they are";

    like dies { dump_object( {} ) },
      at_this_file("Expected a reference to an object of a core class"),
      "dump_object dies for something that isn't made with the class feature";
    return;
}

class Point {
    field $x : param : reader = 0;
    field $y : param = 0;
    field @tags = qw( a b );
}

class Point3D : isa(Point) {
    field $z : param = 0;
    field %meta = ( k => "v" );
}

class Shadow : isa(Point) {
    field $x = "shadow";
}

class Empty { }

class EmptyChild : isa(Point) { }

class Lines {
    field $first = __LINE__;
    field $without_default;
    field @list;
    field $last = __LINE__;
}

class LinesChild : isa(Lines) {
    field $child = __LINE__;
}

class Nested {
    {
        field $x = 1;
        method meep { $x }
    }
    {
        field $x = 2;
        method marp { $x }

        method moop {
            sub { $x }
        }
    }
    field $y = 3;
    ADJUST { $y++ }
    method get_y { $y }
    method none  { 1 }
}

class Base {
    field $base = 1;
    ADJUST { $base++ }
}

class Derived : isa(Base) {
    field $derived = 2;
    method get_derived { $derived }
}

class Anonymous {
    field $in_default      = 1;
    field $in_made         = 2;
    field $getter : reader = method { ( $in_default, __LINE__ ) };

    method maker {
        method { ( $in_made, __LINE__ ) }
    }
}

class Inner {
    field $id : param;
}

class Outer {
    field $line = __LINE__;
    field @list = ( 1, [2] );
    field %map  = ( k => "v" );
    field $inner : param;
    method line { $line }
}

class Node {
    field $next;
    method link ($node) { $next = $node }
}

class Pair {
    field $left  : param;
    field $right : param;
}
