# Acme::Object::Fields To-Dos

- [ ] **Run the tests on perl 5.40**, the minimum that `Makefile.PL` declares. So far they ran on Strawberry Perl 5.42.3, Cygwin's perl 5.44.0 and blead 5.45.6.
- [x] **Give the repository a remote:** it is at https://github.com/wchristian/Acme-Object-Fields since 2026-12-22.
- [x] **Decide whether `dump_object` should use Data::Visitor::Callback** instead of its own copying in `_snapshot`: it stays with its own copying, decided on 2026-12-22. Data::Visitor::Callback is the closest library, but it depends on Moose, and it would need its private `_register_mapping` so that an object that contains itself doesn't recurse forever. Data::Dmap doesn't fit, because it walks into objects of every kind as if they were plain data.
- [ ] **`field_users` misses lexical and anonymous methods** (`my method`, `method { ... }`), because it finds methods through the class's symbol table. Perl keeps no list of a class's methods, so this needs another way to find their CVs.
- [ ] **`field_lines` and `field_files` give `undef` for fields without a default value**, because perl keeps the position only on the statement op of the default expression. Check whether the field's pad name carries anything usable (`COP_SEQ_RANGE_LOW` is a sequence number, not a line).
- [ ] **Before a CPAN release:** add a `MANIFEST` or `MANIFEST.SKIP` (which should leave out this file), a license file and a change log.
