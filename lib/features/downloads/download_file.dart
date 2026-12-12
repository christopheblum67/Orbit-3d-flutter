import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:orbit_3d_flutter/l10n/generated/app_localizations.dart';
import 'package:orbit_3d_flutter/models/download.dart';

bool downloadedFileAvailable(BuildContext context, DownloadTask task) {
  final l = AppLocalizations.of(context);
  if (!task.isCompleted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l.detailUnavailable)),
    );
    return false;
  }
  final file = File(task.localPath);
  if (file.existsSync()) return true;
  final message = file.parent.existsSync()
      ? l.downloadFileMissing(task.localPath, '')
      : l.downloadDirectoryMissing(file.parent.path);
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  return false;
}
