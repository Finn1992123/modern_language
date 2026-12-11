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
    final notesEnd = 8 + 6 * student.length;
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
    addXml('xl/worksheets/sheet$index.xml', _worksheet(name, student));
    addXml(
      'xl/worksheets/_rels/sheet$index.xml.rels',
      _relationships(
        _relationship('logo', 'drawing', '../drawings/drawing$index.xml'),
      ),
    );
    addXml('xl/drawings/drawing$index.xml', _sheetDrawing(notesEnd));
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

const _gradeFields = [
  ('reading', 'Reading'),
  ('vocabulary', 'Vocabulary'),
  ('grammar', 'Grammar'),
  ('writing', 'Writing'),
  ('listening', 'Listening'),
  ('speaking', 'Speaking'),
  ('homework', 'Homework'),
  ('effort', 'Effort'),
];

String _worksheet(String name, List<Map<String, dynamic>> student) {
  final rows = StringBuffer()
    ..write('<row r="1" ht="174" customHeight="1"/>')
    ..write(_row(2, 28, _cell('A2', 'Πρόοδος μαθητή', 1)))
    ..write(_row(3, 26, _cell('A3', name, 2)));
  final merges = StringBuffer(
    '<mergeCell ref="A2:D2"/><mergeCell ref="A3:D3"/>',
  );
  var number = 4;
  for (final report in student) {
    final language = _languageName(report['language'] as String);
    final classes = report['class_names'] ?? '';
    rows.write(
      _row(
        number,
        24,
        '${_cell('A$number', '$language · $classes', 4)}'
        '<c r="B$number" s="4"/><c r="C$number" s="4"/><c r="D$number" s="4"/>',
      ),
    );
    merges.write('<mergeCell ref="A$number:D$number"/>');
    number++;

    for (var index = 0; index < _gradeFields.length; index += 2) {
      final (leftKey, leftLabel) = _gradeFields[index];
      final (rightKey, rightLabel) = _gradeFields[index + 1];
      rows.write(
        _row(
          number,
          21,
          _cell('A$number', leftLabel, 5) +
              _gradeCell('B$number', report[leftKey] as num?) +
              _cell('C$number', rightLabel, 5) +
              _gradeCell('D$number', report[rightKey] as num?),
        ),
      );
      number++;
    }
    rows.write(
      _row(
        number,
        23,
        '${_cell('A$number', 'Γενικός μέσος όρος', 5)}'
        '<c r="B$number" s="5"/>'
        '${_gradeCell('C$number', report['overall'] as num?)}'
        '<c r="D$number" s="5"/>',
      ),
    );
    merges.write(
      '<mergeCell ref="A$number:B$number"/>'
      '<mergeCell ref="C$number:D$number"/>',
    );
    number++;
  }

  number++;
  for (var pair = 0; pair < 2; pair++) {
    rows.write(_row(number, 26, ''));
    number++;
    rows.write(
      _row(
        number,
        108,
        [
          'A',
          'B',
          'C',
          'D',
        ].map((column) => '<c r="$column$number" s="7"/>').join(),
      ),
    );
    merges.write(
      '<mergeCell ref="A$number:B$number"/>'
      '<mergeCell ref="C$number:D$number"/>',
    );
    number++;
  }

  return '<worksheet xmlns="$_spreadsheet" xmlns:r="$_office">'
      '<sheetPr><pageSetUpPr fitToPage="1"/></sheetPr>'
      '<sheetViews><sheetView workbookViewId="0" showGridLines="0"/></sheetViews>'
      '<cols><col min="1" max="4" width="21" customWidth="1"/></cols>'
      '<sheetData>$rows</sheetData><mergeCells>$merges</mergeCells>'
      '<printOptions horizontalCentered="1" verticalCentered="1"/>'
      '<pageMargins left="0.35" right="0.35" top="0.4" bottom="0.4" header="0" footer="0"/>'
      '<pageSetup paperSize="9" orientation="portrait" fitToWidth="1" fitToHeight="1"/>'
      '<drawing r:id="logo"/></worksheet>';
}

String _gradeCell(String reference, num? grade) => grade == null
    ? _cell(reference, '-', 5)
    : '<c r="$reference" s="6"><v>${grade / 100}</v></c>';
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

String _sheetDrawing(int notesEnd) {
  final drawing = StringBuffer(_logoDrawing);
  const boxes = [
    ('Θετικά σημεία', 'E3F3DF'),
    ('Τι να συνεχίσουμε να κάνουμε', 'E3F3DF'),
    ('Περιθώρια βελτίωσης', 'FFF3CC'),
    ('Τι μπορούμε να κάνουμε', 'FFF3CC'),
  ];
  for (var index = 0; index < boxes.length; index++) {
    final (label, color) = boxes[index];
    final column = index.isEven ? 0 : 2;
    final row = notesEnd - 4 + 2 * (index ~/ 2);
    final id = 2 + 2 * index;
    drawing.write(_roundedShape(id, column, row, label, color));
    drawing.write(_roundedShape(id + 1, column, row + 1, null, color));
  }
  drawing.write('</xdr:wsDr>');
  return drawing.toString();
}

String _roundedShape(int id, int column, int row, String? label, String color) {
  final fill = label == null
      ? '<a:noFill/><a:ln w="12700"><a:solidFill><a:srgbClr val="$color"/></a:solidFill></a:ln>'
      : '<a:solidFill><a:srgbClr val="$color"/></a:solidFill><a:ln><a:noFill/></a:ln>';
  final text = label == null
      ? ''
      : '<xdr:txBody><a:bodyPr anchor="ctr"/><a:lstStyle/><a:p>'
            '<a:pPr algn="ctr"/><a:r><a:rPr lang="el-GR" sz="1100" b="1"/>'
            '<a:t>${_escape(label)}</a:t></a:r></a:p></xdr:txBody>';
  // Anchors end just inside the last column to leave a gap between boxes.
  final endOffset = label == null ? 1320800 : 304800;
  return '<xdr:twoCellAnchor>'
      '<xdr:from><xdr:col>$column</xdr:col><xdr:colOff>38100</xdr:colOff>'
      '<xdr:row>$row</xdr:row><xdr:rowOff>12700</xdr:rowOff></xdr:from>'
      '<xdr:to><xdr:col>${column + 1}</xdr:col><xdr:colOff>1400000</xdr:colOff>'
      '<xdr:row>$row</xdr:row><xdr:rowOff>$endOffset</xdr:rowOff></xdr:to>'
      '<xdr:sp><xdr:nvSpPr><xdr:cNvPr id="$id" name="Box $id"/><xdr:cNvSpPr/></xdr:nvSpPr>'
      '<xdr:spPr><a:prstGeom prst="roundRect"><a:avLst>'
      '<a:gd name="adj" fmla="val 7500"/></a:avLst></a:prstGeom>'
      '$fill</xdr:spPr>$text</xdr:sp><xdr:clientData/></xdr:twoCellAnchor>';
}

const _logoDrawing =
    '''
<xdr:wsDr xmlns:xdr="$_drawing/spreadsheetDrawing" xmlns:a="$_drawing/main" xmlns:r="$_office">
  <xdr:oneCellAnchor>
    <xdr:from><xdr:col>0</xdr:col><xdr:colOff>1323975</xdr:colOff><xdr:row>0</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:from>
    <xdr:ext cx="3143250" cy="1885950"/>
    <xdr:pic>
      <xdr:nvPicPr><xdr:cNvPr id="1" name="Modern Language"/><xdr:cNvPicPr/></xdr:nvPicPr>
      <xdr:blipFill><a:blip r:embed="image"/><a:stretch><a:fillRect/></a:stretch></xdr:blipFill>
      <xdr:spPr><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></xdr:spPr>
    </xdr:pic>
    <xdr:clientData/>
  </xdr:oneCellAnchor>
''';

const _styles =
    '''
<styleSheet xmlns="$_spreadsheet">
  <fonts count="4">
    <font><sz val="11"/><name val="Calibri"/></font>
    <font><b/><sz val="22"/><color rgb="FF173A8A"/><name val="Calibri"/></font>
    <font><b/><sz val="16"/><name val="Calibri"/></font>
    <font><b/><sz val="11"/><color rgb="FF173A8A"/><name val="Calibri"/></font>
  </fonts>
  <fills count="3">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="gray125"/></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFD7ECFA"/><bgColor indexed="64"/></patternFill></fill>
  </fills>
  <borders count="2">
    <border><left/><right/><top/><bottom/><diagonal/></border>
    <border><left style="thin"><color rgb="FF000000"/></left><right style="thin"><color rgb="FF000000"/></right><top style="thin"><color rgb="FF000000"/></top><bottom style="thin"><color rgb="FF000000"/></bottom><diagonal/></border>
  </borders>
  <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
  <cellXfs count="8">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
    <xf fontId="1" xfId="0" applyFont="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf fontId="2" xfId="0" applyFont="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf xfId="0" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf fontId="3" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="9" fontId="2" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf xfId="0" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
  </cellXfs>
  <cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
</styleSheet>
''';
