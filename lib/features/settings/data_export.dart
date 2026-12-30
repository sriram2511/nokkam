import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/utils/date_utils.dart';
import '../../data/providers.dart';
import 'providers/settings_providers.dart';

/// Builds the JSON export, writes it to the app's temporary folder, and opens
/// the system share sheet with that one file. Nothing is uploaded by NOKKAM.
/// The file stays in the app cache until the system clears it.
///
/// Throws when the export cannot be built or written. Nothing is shared then.
Future<void> exportPersonalData(WidgetRef ref) async {
  final info = await ref.read(appInfoProvider.future);
  final json = await ref
      .read(personalDataRepositoryProvider)
      .exportJson(appVersion: info.version);

  final dir = await getTemporaryDirectory();
  final now = DateTime.now();
  final stamp =
      '${dayKey(now)}-'
      '${now.hour.toString().padLeft(2, '0')}'
      '${now.minute.toString().padLeft(2, '0')}';
  final file = File(p.join(dir.path, 'nokkam-export-$stamp.json'));
  await file.writeAsString(json, flush: true);

  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: 'application/json')],
      subject: 'NOKKAM personal data export',
      title: 'Export NOKKAM data',
    ),
  );
}
