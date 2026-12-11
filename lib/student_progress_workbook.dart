import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

const _spreadsheet =
    'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const _drawing = 'http://schemas.openxmlformats.org/drawingml/2006';
const _office =
    'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const _package = 'http://schemas.openxmlformats.org/package/2006';
const _xml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';

Uint8List buildStudentProgressWorkbook(
  List<Map<String, dynamic>> rows,
  Uint8List logo,
) {
  final students = <String, List<Map<String, dynamic>>>{};
  for (final row in rows) {
    students.putIfAbsent(row['student_id'] as String, () => []).add(row);
  }
  if (students.isEmpty) throw ArgumentError('The workbook needs a student.');

  final archive = Archive();
  void addXml(String path, String content) {
    archive.addFile(ArchiveFile.bytes(path, utf8.encode('$_xml$content')));
  }

  final sheets = StringBuffer();
  final printAreas = StringBuffer();
  final workbookLinks = StringBuffer(
    _relationship('styles', 'styles', 'styles.xml'),
  );
  final contentTypes = StringBuffer();
  final usedNames = <String>{};

  var index = 0;
  for (final student in students.values) {
    index++;
    final name = student.first['student_name'] as String? ?? 'Μαθητής';
    final sheetName = _sheetName(name, usedNames);
    final notesEnd = 8 + student.length;
    sheets.write(
      '<sheet name="${_escape(sheetName)}" sheetId="$index" r:id="sheet$index"/>',
    );
    final rangeName = _escape(sheetName.replaceAll("'", "''"));
    printAreas.write(
      '<definedName name="_xlnm.Print_Area" localSheetId="${index - 1}">'
      "'$rangeName'!\$A\$1:\$D\$$notesEnd</definedName>",
    );
    workbookLinks.write(
      _relationship('sheet$index', 'worksheet', 'worksheets/sheet$index.xml'),
    );
    contentTypes.write(
      '<Override PartName="/xl/worksheets/sheet$index.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
      '<Override PartName="/xl/drawings/drawing$index.xml" ContentType="application/vnd.openxmlformats-officedocument.drawing+xml"/>',
    );
    addXml(
      'xl/worksheets/sheet$index.xml',
      _worksheet(name, student, notesEnd),
    );
    addXml(
      'xl/worksheets/_rels/sheet$index.xml.rels',
      _relationships(
        _relationship('logo', 'drawing', '../drawings/drawing$index.xml'),
      ),
    );
    addXml('xl/drawings/drawing$index.xml', _logoDrawing);
    addXml(
      'xl/drawings/_rels/drawing$index.xml.rels',
      _relationships(_relationship('image', 'image', '../media/logo.png')),
    );
  }

  archive.addFile(ArchiveFile.bytes('xl/media/logo.png', logo));
  addXml('xl/styles.xml', _styles);
  addXml(
    '_rels/.rels',
    _relationships(
      _relationship('workbook', 'officeDocument', 'xl/workbook.xml'),
    ),
  );
  addXml(
    'xl/_rels/workbook.xml.rels',
    _relationships(workbookLinks.toString()),
  );
  addXml(
    'xl/workbook.xml',
    '<workbook xmlns="$_spreadsheet" xmlns:r="$_office">'
        '<bookViews><workbookView/></bookViews>'
        '<sheets>$sheets</sheets><definedNames>$printAreas</definedNames></workbook>',
  );
  addXml(
    '[Content_Types].xml',
    '<Types xmlns="$_package/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Default Extension="png" ContentType="image/png"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '$contentTypes</Types>',
  );
  return ZipEncoder().encodeBytes(archive);
}

String _worksheet(
  String name,
  List<Map<String, dynamic>> student,
  int notesEnd,
) {
  final rows = StringBuffer()
    ..write('<row r="1" ht="80" customHeight="1"/>')
    ..write(_row(2, 32, _cell('A2', 'Πρόοδος μαθητή', 1)))
    ..write(_row(3, 32, _cell('A3', name, 2)));
  final merges = StringBuffer(
    '<mergeCell ref="A2:D2"/><mergeCell ref="A3:D3"/>',
  );
  for (var index = 0; index < student.length; index++) {
    final row = student[index];
    final number = index + 4;
    final language = _languageName(row['language'] as String);
    final classes = row['class_names'] ?? '';
    rows.write(_row(number, 28, _cell('A$number', '$language · $classes', 3)));
    merges.write('<mergeCell ref="A$number:D$number"/>');
  }

  final header = notesEnd - student.length;
  final firstNote = header + 1;
  rows.write(
    _row(
      header,
      30,
      _cell('A$header', 'Γενικός Μ.Ο.', 4) +
          _cell('B$header', 'Θετικά', 4) +
          _cell('C$header', 'Αρνητικά', 4) +
          _cell('D$header', 'Λύσεις', 4),
    ),
  );
  for (var index = 0; index < student.length; index++) {
    final number = firstNote + index;
    final grade = student[index]['overall'] as num?;
    final gradeCell = switch (grade) {
      _ when student.length > 1 => _cell(
        'A$number',
        '${_languageName(student[index]['language'] as String)}\n'
            '${grade == null ? '-' : '${grade.toStringAsFixed(1)}%'}',
        5,
      ),
      null => _cell('A$number', '-', 5),
      _ =>
        '<c r="A$number" s="6"><v>${double.parse(grade.toStringAsFixed(1)) / 100}</v></c>',
    };
    final noteCells = [
      'B',
      'C',
      'D',
    ].map((column) => '<c r="$column$number" s="7"/>').join();
    rows.write(_row(number, 300 / student.length, gradeCell + noteCells));
  }
  for (final column in ['B', 'C', 'D']) {
    if (notesEnd > firstNote) {
      merges.write('<mergeCell ref="$column$firstNote:$column$notesEnd"/>');
    }
  }
  return '<worksheet xmlns="$_spreadsheet" xmlns:r="$_office">'
      '<sheetPr><pageSetUpPr fitToPage="1"/></sheetPr>'
      '<sheetViews><sheetView workbookViewId="0" showGridLines="0"/></sheetViews>'
      '<cols><col min="1" max="1" width="17" customWidth="1"/>'
      '<col min="2" max="4" width="22" customWidth="1"/></cols>'
      '<sheetData>$rows</sheetData><mergeCells>$merges</mergeCells>'
      '<printOptions horizontalCentered="1"/>'
      '<pageMargins left="0.35" right="0.35" top="0.4" bottom="0.4" header="0" footer="0"/>'
      '<pageSetup paperSize="9" orientation="portrait" fitToWidth="1" fitToHeight="1"/>'
      '<drawing r:id="logo"/></worksheet>';
}

String _languageName(String language) => switch (language) {
  'english' => 'Αγγλικά',
  'french' => 'Γαλλικά',
  'german' => 'Γερμανικά',
  'spanish' => 'Ισπανικά',
  _ => language,
};

String _sheetName(String name, Set<String> used) {
  final base = name.replaceAll(RegExp(r"[:\\/\?\*\[\]']"), ' ').trim();
  final label = base.isEmpty ? 'Μαθητής' : base;
  for (var number = 1; ; number++) {
    final suffix = number == 1 ? '' : ' ($number)';
    final candidate =
        String.fromCharCodes(label.runes.take(31 - suffix.length)) + suffix;
    if (candidate.toLowerCase() != 'history' &&
        used.add(candidate.toLowerCase())) {
      return candidate;
    }
  }
}

String _escape(String value) => const HtmlEscape().convert(
  value.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\uFFFE\uFFFF]'), ''),
);

String _row(int number, num height, String cells) =>
    '<row r="$number" ht="$height" customHeight="1">$cells</row>';

String _cell(String ref, String value, int style) =>
    '<c r="$ref" s="$style" t="inlineStr"><is><t xml:space="preserve">${_escape(value)}</t></is></c>';

String _relationships(String content) =>
    '<Relationships xmlns="$_package/relationships">$content</Relationships>';

String _relationship(String id, String type, String target) =>
    '<Relationship Id="$id" Type="$_office/$type" Target="$target"/>';

const _logoDrawing =
    '''
<xdr:wsDr xmlns:xdr="$_drawing/spreadsheetDrawing" xmlns:a="$_drawing/main" xmlns:r="$_office">
  <xdr:oneCellAnchor>
    <xdr:from><xdr:col>0</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>0</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:from>
    <xdr:ext cx="1524000" cy="914400"/>
    <xdr:pic>
      <xdr:nvPicPr><xdr:cNvPr id="1" name="Modern Language"/><xdr:cNvPicPr/></xdr:nvPicPr>
      <xdr:blipFill><a:blip r:embed="image"/><a:stretch><a:fillRect/></a:stretch></xdr:blipFill>
      <xdr:spPr><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></xdr:spPr>
    </xdr:pic>
    <xdr:clientData/>
  </xdr:oneCellAnchor>
</xdr:wsDr>
''';

const _styles =
    '''
<styleSheet xmlns="$_spreadsheet">
  <numFmts count="1"><numFmt numFmtId="164" formatCode="0.0%"/></numFmts>
  <fonts count="4">
    <font><sz val="11"/><name val="Calibri"/></font>
    <font><b/><sz val="22"/><color rgb="FF173A8A"/><name val="Calibri"/></font>
    <font><b/><sz val="16"/><name val="Calibri"/></font>
    <font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>
  </fonts>
  <fills count="3">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="gray125"/></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FF173A8A"/><bgColor indexed="64"/></patternFill></fill>
  </fills>
  <borders count="2">
    <border><left/><right/><top/><bottom/><diagonal/></border>
    <border><left style="thin"/><right style="thin"/><top style="thin"/><bottom style="thin"/><diagonal/></border>
  </borders>
  <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
  <cellXfs count="8">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
    <xf fontId="1" xfId="0" applyFont="1"/>
    <xf fontId="2" xfId="0" applyFont="1" applyAlignment="1"><alignment wrapText="1"/></xf>
    <xf xfId="0" applyAlignment="1"><alignment wrapText="1"/></xf>
    <xf fontId="3" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="top" wrapText="1"/></xf>
    <xf numFmtId="164" fontId="2" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="top"/></xf>
    <xf borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf>
  </cellXfs>
  <cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
</styleSheet>
''';
