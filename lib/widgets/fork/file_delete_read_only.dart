import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../overlay_toast.dart';

const _readOnlyMessage = 'This library is read-only.';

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
