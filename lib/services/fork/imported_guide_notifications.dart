part of '../server_notifications.dart';

const _forkImportedGuideMeta = {
  'story_guides_imported': ('storyGuides', NotificationSeverity.success),
  'story_guides_imported_needs_review': (
    'storyGuides',
    NotificationSeverity.warning,
  ),
};

const _importedGuidesPath = '/jobs/imported-guides';
const _importedGuidesLink = NotificationLink(
  NotificationLinkKind.importedGuides,
);

Uri? forkImportedGuidesUri(String serverUrl) {
  final base = Uri.tryParse(serverUrl);
  if (base == null ||
      base.host.isEmpty ||
      !const {'http', 'https'}.contains(base.scheme)) {
    return null;
  }
  final prefix = base.path.replaceFirst(RegExp(r'/+$'), '');
  return Uri(
    scheme: base.scheme,
    host: base.host,
    port: base.hasPort ? base.port : null,
    path: '$prefix$_importedGuidesPath',
  );
}
