bool forkCanDeleteBooks({
  required bool permitted,
  required bool bookOrbit,
  required Object? account,
  required Iterable<dynamic> libraries,
  required Iterable<Object?> libraryIds,
}) {
  if (!permitted || !bookOrbit) return permitted;
  if (account is Map && account['isSuperuser'] == true) return true;
  final selected = libraryIds.toSet();
  return !libraries.any((library) {
    if (library is! Map || !selected.contains(library['id'])) return false;
    final access = library['accessLevel'];
    return access != null && access != 'editor' && access != 'owner';
  });
}
