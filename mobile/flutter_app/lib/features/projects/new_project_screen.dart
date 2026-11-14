import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth_controller.dart';

class NewProjectScreen extends StatefulWidget {
  const NewProjectScreen({super.key});

  @override
  State<NewProjectScreen> createState() => _NewProjectScreenState();
}

class _NewProjectScreenState extends State<NewProjectScreen> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _promptController = TextEditingController();

  String _resolution = '720p';
  String _ratio = '16:9';
  int _fps = 30;
  String _bandId = '';
  bool _saving = false;
  late Future<List<Map<String, dynamic>>> _bandsFuture;

  @override
  void initState() {
    super.initState();
    _bandsFuture = _loadBands();
  }

  Future<List<Map<String, dynamic>>> _loadBands() async {
    final response = await authController.api.dio.get('bands');
    if (response.data is! List) return [];
    return (response.data as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _promptController.dispose();
    super.dispose();
  }

  String _errorMessage(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map && data['detail'] != null) {
        return data['detail'].toString();
      }
      return error.message ?? 'Gagal menyimpan proyek.';
    }
    return error.toString();
  }

  Future<void> _createProject() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    try {
      await authController.api.dio.post(
        'projects',
        data: {
          'title': _titleController.text.trim(),
          'concept_prompt': _promptController.text.trim().isEmpty
              ? null
              : _promptController.text.trim(),
          'resolution': _resolution,
          'aspect_ratio': _ratio,
          'fps': _fps,
          'band_id': _bandId.isEmpty ? null : _bandId,
        },
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Proyek berhasil dibuat.')),
        );
        context.pop(true);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_errorMessage(error))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Proyek video musik baru')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Informasi proyek',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _titleController,
              maxLength: 160,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Judul proyek',
                border: OutlineInputBorder(),
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Judul proyek wajib diisi.';
                }
                return null;
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _promptController,
              minLines: 4,
              maxLines: 7,
              maxLength: 5000,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Konsep video',
                hintText: 'Jelaskan cerita, lokasi, suasana, dan gaya visual...',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 14),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _bandsFuture,
              builder: (context, snapshot) {
                final bands = snapshot.data ?? [];
                return DropdownButtonFormField<String>(
                  initialValue: _bandId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Band (opsional)',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Tanpa band'),
                    ),
                    ...bands.map(
                      (band) => DropdownMenuItem(
                        value: band['id']?.toString() ?? '',
                        child: Text(
                          band['name']?.toString() ?? 'Band tanpa nama',
                        ),
                      ),
                    ),
                  ],
                  onChanged: snapshot.connectionState == ConnectionState.waiting
                      ? null
                      : (value) => setState(() => _bandId = value ?? ''),
                );
              },
            ),
            const SizedBox(height: 24),
            Text(
              'Pengaturan output',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _resolution,
              decoration: const InputDecoration(
                labelText: 'Resolusi',
                border: OutlineInputBorder(),
              ),
              items: ['480p', '720p', '1080p', '1440p', '2160p']
                  .map((value) => DropdownMenuItem(
                        value: value,
                        child: Text(value),
                      ))
                  .toList(),
              onChanged: (value) =>
                  setState(() => _resolution = value ?? '720p'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _ratio,
              decoration: const InputDecoration(
                labelText: 'Rasio aspek',
                border: OutlineInputBorder(),
              ),
              items: ['16:9', '9:16', '1:1', '4:5', '21:9']
                  .map((value) => DropdownMenuItem(
                        value: value,
                        child: Text(value),
                      ))
                  .toList(),
              onChanged: (value) => setState(() => _ratio = value ?? '16:9'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _fps,
              decoration: const InputDecoration(
                labelText: 'Frame rate',
                border: OutlineInputBorder(),
              ),
              items: [24, 25, 30, 60]
                  .map((value) => DropdownMenuItem(
                        value: value,
                        child: Text('$value FPS'),
                      ))
                  .toList(),
              onChanged: (value) => setState(() => _fps = value ?? 30),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _saving ? null : _createProject,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check),
              label: Text(_saving ? 'Menyimpan...' : 'Buat proyek'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
