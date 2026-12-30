import 'dart:convert';

import 'package:file_picker/file_picker.dart';

import '../../domain/repositories/repositories.dart';

/// Opens the system file picker (Android Storage Access Framework, so no
/// storage permission is needed) and reads the chosen file as UTF-8 text.
class SystemFoodFileSource implements FoodFileSource {
  const SystemFoodFileSource();

  @override
  Future<PickedTextFile?> pickTextFile() async {
    // No extension filter: Android file providers label CSV and JSON files
    // inconsistently, and a filter would hide valid files.
    final file = await FilePicker.pickFile(
      dialogTitle: 'Choose a food data file',
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    return PickedTextFile(
      name: file.name,
      content: utf8.decode(bytes, allowMalformed: true),
    );
  }
}
