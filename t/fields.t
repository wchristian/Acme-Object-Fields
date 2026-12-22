# Tests Acme::Object::Fields, which reads the fields of objects made with perl's class feature.
use strictures 2;
use Test2::V0;
use experimental qw( signatures postderef class );
use Acme::Object::Fields
  qw( field_names field_classes field_lines field_files field_users field_refs fields );

run();
done_testing;

sub run {
    test_names_and_classes();
    test_lines_and_files();
    test_users();
    test_refs();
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

    # perl knows :writer from 5.42 on.
    return if $] < 5.042;
    die $@ unless    #
      eval q{ class Written { field $first = 1; field $w :reader :writer; } 1 };
    is [ field_users +Written->new ], [ [], [qw( set_w w )] ], "field_users lists :writer methods";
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
