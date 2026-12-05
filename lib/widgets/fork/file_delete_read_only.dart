import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../providers/library_provider.dart';
import '../../services/api_service.dart';
import '../overlay_toast.dart';

const _readOnlyMessage = 'This library is read-only.';

bool forkBookOrbitFileDeleteBlocked(
  BuildContext context,
  String? bookId,
  Object? libraryId,
) {
  if (forkCachedBookOrbitDetailIsReadOnly(bookId)) return true;
  final auth = context.read<AuthProvider?>();
  final library = context.read<LibraryProvider?>();
  return auth == null ||
      library == null ||
      !auth.forkCanDeleteIn(library.libraries, [libraryId]);
}

bool forkFileDeleteReadOnly(
  BuildContext context,
  int status,
  VoidCallback reset,
) {
  if (status != forkFileDeleteReadOnlyStatus) return false;
  reset();
  showOverlayToast(context, _readOnlyMessage, icon: Icons.lock_outline_rounded);
  return true;
}
