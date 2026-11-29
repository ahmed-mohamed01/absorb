/// Read-only destinations from the same snapshot as the mapped libraries.
class ForkReadOnlyLibraries {
  final Set<String> _ids;

  ForkReadOnlyLibraries(Iterable<dynamic> libraries)
    : _ids = {
        for (final library in libraries.whereType<Map>())
          if (library['id'] != null && library['readOnly'] == true)
            '${library['id']}',
      };

  bool contains(Object? id) => _ids.contains(id?.toString());
}

bool forkDetailIsReadOnly(Map? detail) => detail?['libraryReadOnly'] == true;
