/// Minimal RFC 4180 reader: quoted fields, escaped quotes (`""`), commas and
/// line breaks inside quotes, CRLF or LF. The delimiter (comma, semicolon or
/// tab) is detected from the first line, because spreadsheet exports differ by
/// locale.
abstract final class CsvReader {
  static List<List<String>> parse(String input) {
    var text = input;
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    final delimiter = _detectDelimiter(text);

    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var inQuotes = false;
    var fieldStarted = false;

    void endField() {
      row.add(field.toString());
      field.clear();
      fieldStarted = false;
    }

    void endRow() {
      endField();
      // Skip fully blank lines.
      if (row.length > 1 || row.first.trim().isNotEmpty) rows.add(row);
      row = <String>[];
    }

    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (inQuotes) {
        if (c == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(c);
        }
        continue;
      }
      if (c == '"' && !fieldStarted) {
        inQuotes = true;
        fieldStarted = true;
      } else if (c == delimiter) {
        endField();
      } else if (c == '\n') {
        endRow();
      } else if (c == '\r') {
        if (i + 1 < text.length && text[i + 1] == '\n') i++;
        endRow();
      } else {
        field.write(c);
        fieldStarted = true;
      }
    }
    if (field.isNotEmpty || row.isNotEmpty || fieldStarted) endRow();
    return rows;
  }

  static String _detectDelimiter(String text) {
    var inQuotes = false;
    final counts = {',': 0, ';': 0, '\t': 0};
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (c == '"') inQuotes = !inQuotes;
      if (!inQuotes) {
        if (c == '\n' || c == '\r') break;
        if (counts.containsKey(c)) counts[c] = counts[c]! + 1;
      }
    }
    var best = ',';
    for (final e in counts.entries) {
      if (e.value > counts[best]!) best = e.key;
    }
    return best;
  }
}
