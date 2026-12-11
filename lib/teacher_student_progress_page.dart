import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'student_progress_workbook.dart';

class TeacherStudentProgressPage extends StatefulWidget {
  const TeacherStudentProgressPage({super.key});

  @override
  State<TeacherStudentProgressPage> createState() =>
      _TeacherStudentProgressPageState();
}

class _TeacherStudentProgressPageState
    extends State<TeacherStudentProgressPage> {
  final _client = Supabase.instance.client;
  late Future<List<Map<String, dynamic>>> _classes = _loadClasses();
  String _classId = '';
  bool _saving = false;

  Future<List<Map<String, dynamic>>> _loadClasses() async {
    final rows = await _client.rpc('get_announcement_target_classes');
    return List<Map<String, dynamic>>.from(rows as List);
  }

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _download() async {
    setState(() => _saving = true);
    try {
      const pageSize = 500;
      final rows = <Map<String, dynamic>>[];
      for (var offset = 0; ; offset += pageSize) {
        final page = await _client
            .rpc(
              'get_headteacher_student_progress',
              params: {'input_class_id': _classId.isEmpty ? null : _classId},
            )
            .order('student_name', ascending: true)
            .order('student_id', ascending: true)
            .order('language', ascending: true)
            .range(offset, offset + pageSize - 1);
        if (!mounted) return;
        rows.addAll(List<Map<String, dynamic>>.from(page as List));
        if (page.length < pageSize) break;
      }

      if (rows.isEmpty) {
        _notify('Δεν βρέθηκαν μαθητές για την εξαγωγή.');
        return;
      }
      final logo = await rootBundle.load('lib/img/logoTransp.png');
      if (!mounted) return;
      final bytes = buildStudentProgressWorkbook(
        rows,
        logo.buffer.asUint8List(logo.offsetInBytes, logo.lengthInBytes),
      );
      const name = 'Πρόοδος μαθητών';
      const extension = 'xlsx';
      const mimeType = MimeType.microsoftExcel;
      final path = kIsWeb || defaultTargetPlatform == TargetPlatform.linux
          ? await FileSaver.instance.saveFile(
              name: name,
              bytes: bytes,
              fileExtension: extension,
              mimeType: mimeType,
            )
          : await FileSaver.instance.saveAs(
              name: name,
              bytes: bytes,
              fileExtension: extension,
              mimeType: mimeType,
            );
      if (path != null && path.isNotEmpty) {
        _notify('Το αρχείο Excel αποθηκεύτηκε.');
      }
    } on PostgrestException catch (error) {
      _notify(
        error.code == '42501'
            ? 'Η εξαγωγή είναι διαθέσιμη μόνο στον Headteacher.'
            : 'Δεν ήταν δυνατή η φόρτωση της προόδου των μαθητών.',
      );
    } catch (_) {
      _notify('Δεν ήταν δυνατή η αποθήκευση του Excel. Δοκίμασε ξανά.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Πρόοδος μαθητών')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: _classes,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return TextButton.icon(
                  onPressed: () => setState(() => _classes = _loadClasses()),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Επανάληψη φόρτωσης τμημάτων'),
                );
              }
              final classes = snapshot.data;
              if (classes == null) return const CircularProgressIndicator();
              return ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(24),
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: _classId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Τμήμα'),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('Όλα τα τμήματα'),
                      ),
                      for (final item in classes)
                        DropdownMenuItem(
                          value: item['id'] as String,
                          child: Text(
                            [item['name'], item['days_hours']]
                                .whereType<String>()
                                .where((part) => part.trim().isNotEmpty)
                                .join(' · '),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) => setState(() => _classId = value!),
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: _saving ? null : _download,
                    icon: _saving
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.download_rounded),
                    label: Text(_saving ? 'Δημιουργία Excel…' : 'Λήψη Excel'),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
