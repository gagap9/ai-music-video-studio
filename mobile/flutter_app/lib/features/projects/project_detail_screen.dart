import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth_controller.dart';

class ProjectDetailScreen extends StatefulWidget {
  const ProjectDetailScreen({required this.projectId, super.key});

  final String projectId;

  @override
  State<ProjectDetailScreen> createState() => _ProjectDetailScreenState();
}

class _ProjectDetailScreenState extends State<ProjectDetailScreen> {
  late Future<Map<String, dynamic>> _projectFuture;
  late Future<List<Map<String, dynamic>>> _assetsFuture;
  late Future<List<Map<String, dynamic>>> _analysesFuture;
  bool _uploading = false;
  String? _startingAnalysisFor;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _projectFuture = _loadProject();
    _assetsFuture = _loadAssets();
    _analysesFuture = _loadAnalyses();
  }

  Future<Map<String, dynamic>> _loadProject() async {
    final response = await authController.api.dio.get(
      'projects/${widget.projectId}',
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<List<Map<String, dynamic>>> _loadAssets() async {
    final response = await authController.api.dio.get(
      'assets',
      queryParameters: {'project_id': widget.projectId},
    );
    if (response.data is! List) return [];
    return (response.data as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<List<Map<String, dynamic>>> _loadAnalyses() async {
    final response = await authController.api.dio.get(
      'projects/${widget.projectId}/music-analyses',
    );
    if (response.data is! List) return [];
    return (response.data as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  String _errorMessage(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map && data['detail'] != null) {
        return data['detail'].toString();
      }
      return error.message ?? 'Permintaan gagal.';
    }
    return error.toString();
  }

  Future<void> _uploadMusic() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['mp3'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;

    final file = result.files.single;
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) {
      _showMessage('File tidak dapat dibaca oleh browser.');
      return;
    }
    if (bytes.length > 250 * 1024 * 1024) {
      _showMessage('Ukuran MP3 melebihi batas 250 MB.');
      return;
    }

    setState(() => _uploading = true);
    try {
      final form = FormData.fromMap({
        'file': MultipartFile.fromBytes(bytes, filename: file.name),
        'purpose': 'music_track',
        'project_id': widget.projectId,
      });
      await authController.api.dio.post(
        'assets/upload',
        data: form,
        options: Options(contentType: Headers.multipartFormDataContentType),
      );
      if (!mounted) return;
      setState(_reload);
      _showMessage('Track MP3 berhasil diunggah.');
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _startAnalysis(String assetId) async {
    setState(() => _startingAnalysisFor = assetId);
    try {
      await authController.api.dio.post(
        'projects/${widget.projectId}/music-analyses',
        data: {'asset_id': assetId},
      );
      if (!mounted) return;
      setState(_reload);
      _showMessage('Analisis musik dimasukkan ke antrean.');
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _startingAnalysisFor = null);
    }
  }

  Future<void> _deleteAsset(String assetId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hapus file musik?'),
        content: const Text('File yang dihapus tidak dapat dipulihkan.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await authController.api.dio.delete('assets/$assetId');
      if (mounted) setState(_reload);
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  String _formatDuration(dynamic value) {
    if (value is! num) return '-';
    final seconds = value.round();
    final minutes = seconds ~/ 60;
    return '$minutes:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  Widget _buildAssetList(List<Map<String, dynamic>> assets) {
    if (assets.isEmpty) {
      return const _InfoCard(
        icon: Icons.music_off_outlined,
        message: 'Belum ada track. Unggah file MP3 untuk memulai analisis.',
      );
    }

    return Column(
      children: assets.map((asset) {
        final id = asset['id']?.toString() ?? '';
        final filename = asset['original_filename']?.toString() ?? 'Audio';
        final size = asset['size_bytes'] is num
            ? ((asset['size_bytes'] as num) / (1024 * 1024)).toStringAsFixed(1)
            : '-';
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: const CircleAvatar(
              child: Icon(Icons.audio_file_outlined),
            ),
            title: Text(filename, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('$size MB · MP3'),
            trailing: Wrap(
              spacing: 2,
              children: [
                IconButton(
                  tooltip: 'Analisis musik',
                  onPressed: id.isEmpty || _startingAnalysisFor != null
                      ? null
                      : () => _startAnalysis(id),
                  icon: _startingAnalysisFor == id
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.graphic_eq),
                ),
                IconButton(
                  tooltip: 'Hapus file',
                  onPressed: id.isEmpty ? null : () => _deleteAsset(id),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildAnalyses(List<Map<String, dynamic>> analyses) {
    if (analyses.isEmpty) {
      return const _InfoCard(
        icon: Icons.analytics_outlined,
        message: 'Belum ada hasil analisis musik.',
      );
    }

    return Column(
      children: analyses.map((analysis) {
        final status = analysis['status']?.toString() ?? 'unknown';
        final result = analysis['result_json'] is Map
            ? Map<String, dynamic>.from(analysis['result_json'] as Map)
            : <String, dynamic>{};
        final failed = status == 'failed';

        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      failed
                          ? Icons.error_outline
                          : status == 'completed'
                              ? Icons.check_circle_outline
                              : Icons.hourglass_top,
                      color: failed
                          ? Colors.redAccent
                          : status == 'completed'
                              ? Colors.greenAccent
                              : Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      status.toUpperCase(),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                if (result.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 20,
                    runSpacing: 12,
                    children: [
                      _Metric(
                        label: 'Tempo',
                        value: result['bpm'] == null
                            ? '-'
                            : '${result['bpm']} BPM',
                      ),
                      _Metric(
                        label: 'Nada dasar',
                        value: result['key_estimate']?.toString() ?? '-',
                      ),
                      _Metric(
                        label: 'Durasi',
                        value: _formatDuration(result['duration_seconds']),
                      ),
                      _Metric(
                        label: 'Beat terdeteksi',
                        value: result['beat_count']?.toString() ?? '-',
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Analisis: ${result['analysis_engine'] ?? 'audio'} · '
                    'sample rate ${result['sample_rate'] ?? '-'} Hz',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                if (failed && analysis['error_message'] != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    analysis['error_message'].toString(),
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                ],
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Detail proyek'),
        actions: [
          IconButton(
            onPressed: () => setState(_reload),
            icon: const Icon(Icons.refresh),
            tooltip: 'Muat ulang status',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => setState(_reload),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            FutureBuilder<Map<String, dynamic>>(
              future: _projectFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const LinearProgressIndicator();
                }
                if (snapshot.hasError) {
                  return const _InfoCard(
                    icon: Icons.error_outline,
                    message: 'Detail proyek tidak dapat dimuat.',
                  );
                }
                final project = snapshot.data ?? {};
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          project['title']?.toString() ?? 'Proyek',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${project['resolution'] ?? '720p'} · '
                          '${project['aspect_ratio'] ?? '16:9'} · '
                          '${project['fps'] ?? 30} FPS',
                        ),
                        if (project['concept_prompt'] != null) ...[
                          const SizedBox(height: 12),
                          Text(project['concept_prompt'].toString()),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Track musik',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                FilledButton.icon(
                  onPressed: _uploading ? null : _uploadMusic,
                  icon: _uploading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.upload_file),
                  label: Text(_uploading ? 'Mengunggah...' : 'Unggah MP3'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Format MP3 · Maksimum 250 MB. File disimpan di media storage '
              'dan hanya dapat diakses oleh pemilik proyek.',
            ),
            const SizedBox(height: 12),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _assetsFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return const _InfoCard(
                    icon: Icons.error_outline,
                    message: 'Daftar file media gagal dimuat.',
                  );
                }
                return _buildAssetList(snapshot.data ?? []);
              },
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Analisis musik',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  onPressed: () => setState(_reload),
                  icon: const Icon(Icons.refresh),
                  tooltip: 'Perbarui analisis',
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Analisis berjalan di worker terpisah: tempo/BPM, beat, estimasi '
              'nada dasar, energi RMS, dan spectral centroid.',
            ),
            const SizedBox(height: 12),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _analysesFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return const _InfoCard(
                    icon: Icons.error_outline,
                    message: 'Hasil analisis tidak dapat dimuat.',
                  );
                }
                return _buildAnalyses(snapshot.data ?? []);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 130,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 3),
          Text(
            value,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(
              icon,
              size: 34,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
