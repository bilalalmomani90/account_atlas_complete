import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart' as ar;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

/// Text found in one picked file (or one file inside a .zip).
class ImportSource {
  ImportSource(this.name, this.text);
  final String name, text;
}

class ReadResult {
  final texts = <ImportSource>[];

  /// Plain codes the UI turns into messages: 'pdf_scanned:<name>', 'unreadable:<name>', 'unsupported:<name>', 'too_big:<name>'.
  final problems = <String>[];
}

const _textExt = {'txt', 'text', 'md', 'csv', 'tsv', 'log', 'json'};
const pickableExtensions = ['pdf', 'txt', 'text', 'md', 'csv', 'tsv', 'log', 'json', 'zip'];
const _maxFile = 30 * 1024 * 1024;
const _maxZipTotal = 60 * 1024 * 1024;
const _maxZipEntries = 300;

String _ext(String name) {
  final i = name.lastIndexOf('.');
  return i < 0 ? '' : name.substring(i + 1).toLowerCase();
}

/// Decodes text bytes: UTF-8 (with or without BOM) or UTF-16 with a BOM; never throws.
String decodeImportText(Uint8List b) {
  if (b.length >= 2 && ((b[0] == 0xFF && b[1] == 0xFE) || (b[0] == 0xFE && b[1] == 0xFF))) {
    final le = b[0] == 0xFF;
    final units = <int>[];
    for (var i = 2; i + 1 < b.length; i += 2) {
      units.add(le ? (b[i] | (b[i + 1] << 8)) : ((b[i] << 8) | b[i + 1]));
    }
    return String.fromCharCodes(units);
  }
  return utf8.decode(b, allowMalformed: true);
}

String _pdfToText(Uint8List bytes) {
  final doc = sf.PdfDocument(inputBytes: bytes);
  try {
    return sf.PdfTextExtractor(doc).extractText();
  } finally {
    doc.dispose();
  }
}

Future<void> _readInto(ReadResult r, String name, Uint8List bytes, {required bool insideZip}) async {
  if (bytes.length > _maxFile) {
    r.problems.add('too_big:$name');
    return;
  }
  final e = _ext(name);
  try {
    if (e == 'pdf') {
      final text = await compute(_pdfToText, bytes);
      if (text.trim().isEmpty) {
        r.problems.add('pdf_scanned:$name');
      } else {
        r.texts.add(ImportSource(name, text));
      }
    } else if (e == 'zip' && !insideZip) {
      final archive = ar.ZipDecoder().decodeBytes(bytes);
      var total = 0, n = 0;
      for (final f in archive) {
        if (!f.isFile) continue;
        if (++n > _maxZipEntries) {
          r.problems.add('too_big:$name');
          break;
        }
        final fe = _ext(f.name);
        if (!(_textExt.contains(fe) || fe == 'pdf')) continue;
        if (f.size > _maxFile || total + f.size > _maxZipTotal) {
          r.problems.add('too_big:${f.name}');
          continue;
        }
        total += f.size;
        await _readInto(r, f.name, Uint8List.fromList((f.content as List).cast<int>()), insideZip: true);
      }
    } else if (_textExt.contains(e) || e.isEmpty) {
      final text = decodeImportText(bytes);
      if (text.trim().isNotEmpty) r.texts.add(ImportSource(name, text));
    } else {
      r.problems.add('unsupported:$name');
    }
  } catch (_) {
    r.problems.add('unreadable:$name');
  }
}

/// Lets the person pick PDF / text / CSV / ZIP files and returns their text.
Future<ReadResult?> pickAndReadImportFiles() async {
  final picked = await FilePicker.platform
      .pickFiles(allowMultiple: true, withData: true, type: FileType.custom, allowedExtensions: pickableExtensions);
  if (picked == null || picked.files.isEmpty) return null;
  final r = ReadResult();
  for (final f in picked.files) {
    Uint8List? bytes = f.bytes;
    if (bytes == null && f.path != null) {
      try {
        bytes = await File(f.path!).readAsBytes();
      } catch (_) {}
    }
    if (bytes == null) {
      r.problems.add('unreadable:${f.name}');
      continue;
    }
    await _readInto(r, f.name, bytes, insideZip: false);
  }
  return r;
}
