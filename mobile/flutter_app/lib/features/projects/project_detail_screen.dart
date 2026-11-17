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
  late Future<List<Map<String, dynamic>>> _generationsFuture;
  final Map<String, Future<List<Map<String, dynamic>>>> _sceneFutures = {};
  bool _uploading = false;
  bool _creatingGeneration = false;
  String? _startingAnalysisFor;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _sceneFutures.clear();
    _projectFuture = _loadProject();
    _assetsFuture = _loadAssets();
    _analysesFuture = _loadAnalyses();
    _generationsFuture = _loadGenerations();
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


  Future<List<Map<String, dynamic>>> _loadGenerations() async {
    final response = await authController.api.dio.get(
      'projects/${widget.projectId}/video-generations',
    );
    if (response.data is! List) return [];
    return (response.data as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<List<Map<String, dynamic>>> _loadScenes(String generationId) async {
    final response = await authController.api.dio.get(
      'video-generations/$generationId/scenes',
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


  Future<void> _startVideoGeneration() async {
    try {
      final project = await _projectFuture;
      final assets = await _assetsFuture;
      final analyses = await _analysesFuture;

      if (project['band_id'] == null) {
        _showMessage('Tetapkan band pada proyek dan unggah foto referensi karakter terlebih dahulu.');
        return;
      }

      final analysisByAsset = <String, Map<String, dynamic>>{};
      for (final analysis in analyses) {
        if (analysis['status'] == 'completed' && analysis['asset_id'] != null) {
          analysisByAsset[analysis['asset_id'].toString()] = analysis;
        }
      }
      final tracks = assets.where((asset) {
        final id = asset['id']?.toString() ?? '';
        return asset['purpose'] == 'music_track' && analysisByAsset.containsKey(id);
      }).toList();

      if (tracks.isEmpty) {
        _showMessage('Unggah MP3 dan selesaikan analisis musik sebelum membuat video.');
        return;
      }

      var selectedAssetId = tracks.first['id'].toString();
      var selectedProvider = 'alibaba';
      var sceneDuration = 5;
      var resolution = '720p';
      final conceptController = TextEditingController(
        text: project['concept_prompt']?.toString() ?? '',
      );

      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) {
            final selectedAnalysis = analysisByAsset[selectedAssetId]!;
            final result = selectedAnalysis['result_json'] is Map
                ? Map<String, dynamic>.from(selectedAnalysis['result_json'] as Map)
                : <String, dynamic>{};
            final duration = result['duration_seconds'] is num
                ? (result['duration_seconds'] as num).toDouble()
                : 0.0;
            final sceneCount = duration <= 0
                ? 0
                : (duration / sceneDuration).ceil();
            final generatedSeconds = sceneCount * sceneDuration;
            final estimatedCostUsd = selectedProvider == 'alibaba'
                ? generatedSeconds * (resolution == '480p' ? 0.015 : 0.036)
                : generatedSeconds * (resolution == '1080p' ? 0.15 : 0.10);

            return AlertDialog(
              title: const Text('Buat klip AI untuk video musik'),
              content: SizedBox(
                width: 460,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: selectedAssetId,
                        decoration: const InputDecoration(labelText: 'Track MP3'),
                        items: tracks.map((asset) {
                          final id = asset['id'].toString();
                          return DropdownMenuItem(
                            value: id,
                            child: Text(
                              asset['original_filename']?.toString() ?? 'Audio',
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }).toList(),
                        onChanged: (value) {
                          if (value != null) {
                            setDialogState(() => selectedAssetId = value);
                          }
                        },
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        initialValue: selectedProvider,
                        decoration: const InputDecoration(labelText: 'Penyedia cloud'),
                        items: const [
                          DropdownMenuItem(
                            value: 'alibaba',
                            child: Text('Ekonomis — Alibaba Wan 2.2 Flash'),
                          ),
                          DropdownMenuItem(
                            value: 'fal',
                            child: Text('Premium — fal.ai Wan 2.7'),
                          ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setDialogState(() {
                              selectedProvider = value;
                              if (value == 'alibaba') {
                                sceneDuration = 5;
                                if (resolution == '1080p') resolution = '720p';
                              } else if (resolution == '480p') {
                                resolution = '720p';
                              }
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<int>(
                        initialValue: sceneDuration,
                        decoration: const InputDecoration(
                          labelText: 'Durasi setiap klip',
                        ),
                        items: (selectedProvider == 'alibaba'
                                ? const [5]
                                : const [5, 10, 15])
                            .map((value) => DropdownMenuItem(
                                  value: value,
                                  child: Text('$value detik'),
                                ))
                            .toList(),
                        onChanged: (value) {
                          if (value != null) {
                            setDialogState(() => sceneDuration = value);
                          }
                        },
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        initialValue: resolution,
                        decoration: const InputDecoration(labelText: 'Resolusi klip'),
                        items: (selectedProvider == 'alibaba'
                                ? const ['480p', '720p']
                                : const ['720p', '1080p'])
                            .map((value) => DropdownMenuItem(
                                  value: value,
                                  child: Text(value),
                                ))
                            .toList(),
                        onChanged: (value) {
                          if (value != null) {
                            setDialogState(() => resolution = value);
                          }
                        },
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: conceptController,
                        minLines: 2,
                        maxLines: 4,
                        decoration: const InputDecoration(
                          labelText: 'Arahan visual (opsional)',
                          hintText: 'Contoh: konser sinematik dengan pencahayaan dramatis',
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Perkiraan: sekitar $sceneCount klip untuk track '
                        '${_formatDuration(duration)}.',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Estimasi biaya klip: sekitar US
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Batal'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: Text('Setujui dan buat $sceneCount klip'),
                ),
              ],
            );
          },
        ),
      );

      if (!mounted) {
        conceptController.dispose();
        return;
      }
      if (confirmed != true) {
        conceptController.dispose();
        return;
      }

      final analysisId = analysisByAsset[selectedAssetId]!['id'].toString();
      setState(() => _creatingGeneration = true);
      final response = await authController.api.dio.post(
        'projects/${widget.projectId}/video-generations',
        data: {
          'music_asset_id': selectedAssetId,
          'music_analysis_id': analysisId,
          'provider': selectedProvider,
          'scene_duration_seconds': sceneDuration,
          'resolution': resolution,
          'concept_prompt': conceptController.text.trim().isEmpty
              ? null
              : conceptController.text.trim(),
          'confirm_paid_generation': true,
        },
      );
      conceptController.dispose();
      if (!mounted) return;
      setState(_reload);
      final generation = Map<String, dynamic>.from(response.data as Map);
      _showMessage(
        'Antrean dibuat: ${generation['total_scenes']} klip. Periksa status di bagian AI video.',
      );
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _creatingGeneration = false);
    }
  }

  Future<void> _retryVideoGeneration(String generationId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Ulangi klip yang gagal?'),
        content: const Text(
          'Hanya scene yang belum selesai akan dikirim ulang. Permintaan baru '
          'dapat menimbulkan biaya provider tambahan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Setujui retry'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await authController.api.dio.post(
        'video-generations/$generationId/retry',
        data: {'confirm_paid_generation': true},
      );
      if (mounted) {
        setState(_reload);
        _showMessage('Scene yang gagal dimasukkan kembali ke antrean.');
      }
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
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
    assets = assets.where((asset) => asset['purpose'] == 'music_track').toList();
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


  Widget _buildVideoGenerations(List<Map<String, dynamic>> generations) {
    if (generations.isEmpty) {
      return const _InfoCard(
        icon: Icons.movie_creation_outlined,
        message: 'Belum ada klip AI. Selesaikan analisis musik dan siapkan foto referensi karakter.',
      );
    }

    return Column(
      children: generations.map((generation) {
        final id = generation['id']?.toString() ?? '';
        final status = generation['status']?.toString() ?? 'unknown';
        final total = generation['total_scenes'] is num
            ? (generation['total_scenes'] as num).toInt()
            : 0;
        final completed = generation['completed_scenes'] is num
            ? (generation['completed_scenes'] as num).toInt()
            : 0;
        final progress = total == 0 ? null : (completed / total).clamp(0.0, 1.0);

        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ExpansionTile(
            leading: Icon(
              status == 'completed'
                  ? Icons.check_circle_outline
                  : status == 'failed'
                      ? Icons.error_outline
                      : Icons.movie_filter_outlined,
              color: status == 'completed'
                  ? Colors.greenAccent
                  : status == 'failed'
                      ? Colors.redAccent
                      : Theme.of(context).colorScheme.primary,
            ),
            title: Text('Generasi video · ${status.toUpperCase()}'),
            subtitle: Text(
              '$completed/$total scene selesai · ${generation['resolution'] ?? '720p'}',
            ),
            trailing: status == 'failed'
                ? IconButton(
                    tooltip: 'Ulangi scene gagal',
                    onPressed: id.isEmpty ? null : () => _retryVideoGeneration(id),
                    icon: const Icon(Icons.refresh),
                  )
                : const Icon(Icons.expand_more),
            onExpansionChanged: (expanded) {
              if (expanded && id.isNotEmpty && !_sceneFutures.containsKey(id)) {
                setState(() => _sceneFutures[id] = _loadScenes(id));
              }
            },
            children: [
              if (progress != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: LinearProgressIndicator(value: progress),
                ),
              if (generation['error_message'] != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    generation['error_message'].toString(),
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                ),
              if (id.isNotEmpty)
                FutureBuilder<List<Map<String, dynamic>>>(
                  future: _sceneFutures[id],
                  builder: (context, snapshot) {
                    if (_sceneFutures[id] == null) {
                      return const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('Buka kembali daftar ini untuk memuat scene.'),
                      );
                    }
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Padding(
                        padding: EdgeInsets.all(16),
                        child: LinearProgressIndicator(),
                      );
                    }
                    if (snapshot.hasError) {
                      return const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('Daftar scene tidak dapat dimuat.'),
                      );
                    }
                    final scenes = snapshot.data ?? [];
                    return Column(
                      children: scenes.map((scene) {
                        final sequence = scene['sequence']?.toString() ?? '-';
                        final sceneStatus = scene['status']?.toString() ?? 'unknown';
                        final start = scene['start_seconds'];
                        final end = scene['end_seconds'];
                        final assetId = scene['generated_asset_id']?.toString();
                        return ListTile(
                          dense: true,
                          leading: const Icon(Icons.movie_outlined),
                          title: Text('Scene $sequence · ${sceneStatus.toUpperCase()}'),
                          subtitle: Text(
                            '${_formatDuration(start)} – ${_formatDuration(end)}'
                            ' · ${scene['duration_seconds'] ?? '-'} detik'
                            '${assetId == null ? '' : '\nMedia ID: $assetId'}',
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
            ],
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

            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'AI video',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                FilledButton.icon(
                  onPressed: _creatingGeneration ? null : _startVideoGeneration,
                  icon: _creatingGeneration
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_awesome),
                  label: Text(_creatingGeneration ? 'Memproses...' : 'Buat klip AI'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Generasi video berjalan di cloud. Mode ekonomis menggunakan Alibaba Wan 2.2 Flash; fal.ai tersedia sebagai alternatif premium. '
              'Klip tetap berbayar sesuai tarif provider dan estimasi harus diperiksa sebelum menyetujui. '
              'Penggabungan klip dengan MP3 asli dilakukan pada tahap rendering.',
            ),
            const SizedBox(height: 12),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _generationsFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return const _InfoCard(
                    icon: Icons.error_outline,
                    message: 'Status generasi video tidak dapat dimuat.',
                  );
                }
                return _buildVideoGenerations(snapshot.data ?? []);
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

                        '${estimatedCostUsd.toStringAsFixed(2)} '
                        '(maksimal sekitar $generatedSeconds detik keluaran, belum termasuk retry).',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        selectedProvider == 'alibaba'
                            ? 'Mode hemat: foto referensi dikirim ke Alibaba Cloud; klip tanpa audio berdurasi tetap 5 detik. Tarif dasar sekitar US$0,015/detik pada 480p atau US$0,036/detik pada 720p. Musik asli digabungkan pada tahap rendering. Kuota promosi, bila tersedia, bergantung wilayah dan akun.'
                            : 'Mode premium: foto referensi dan potongan MP3 dikirim ke fal.ai untuk generasi berbasis audio. Perkiraan memakai tarif referensi Wan 2.7; harga akhir mengikuti model dan akun provider.',
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Proses generasi menggunakan cloud dan tetap dapat menimbulkan biaya. Periksa estimasi sebelum menyetujui. Tahap ini menghasilkan klip terpisah; video final dan soundtrack akan digabung pada tahap rendering.',
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Batal'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: Text('Setujui dan buat $sceneCount klip'),
                ),
              ],
            );
          },
        ),
      );

      if (!mounted) {
        conceptController.dispose();
        return;
      }
      if (confirmed != true) {
        conceptController.dispose();
        return;
      }

      final analysisId = analysisByAsset[selectedAssetId]!['id'].toString();
      setState(() => _creatingGeneration = true);
      final response = await authController.api.dio.post(
        'projects/${widget.projectId}/video-generations',
        data: {
          'music_asset_id': selectedAssetId,
          'music_analysis_id': analysisId,
          'scene_duration_seconds': sceneDuration,
          'resolution': resolution,
          'concept_prompt': conceptController.text.trim().isEmpty
              ? null
              : conceptController.text.trim(),
          'confirm_paid_generation': true,
        },
      );
      conceptController.dispose();
      if (!mounted) return;
      setState(_reload);
      final generation = Map<String, dynamic>.from(response.data as Map);
      _showMessage(
        'Antrean dibuat: ${generation['total_scenes']} klip. Periksa status di bagian AI video.',
      );
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _creatingGeneration = false);
    }
  }

  Future<void> _retryVideoGeneration(String generationId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Ulangi klip yang gagal?'),
        content: const Text(
          'Hanya scene yang belum selesai akan dikirim ulang. Permintaan baru '
          'dapat menimbulkan biaya provider tambahan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Setujui retry'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await authController.api.dio.post(
        'video-generations/$generationId/retry',
        data: {'confirm_paid_generation': true},
      );
      if (mounted) {
        setState(_reload);
        _showMessage('Scene yang gagal dimasukkan kembali ke antrean.');
      }
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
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
    assets = assets.where((asset) => asset['purpose'] == 'music_track').toList();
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


  Widget _buildVideoGenerations(List<Map<String, dynamic>> generations) {
    if (generations.isEmpty) {
      return const _InfoCard(
        icon: Icons.movie_creation_outlined,
        message: 'Belum ada klip AI. Selesaikan analisis musik dan siapkan foto referensi karakter.',
      );
    }

    return Column(
      children: generations.map((generation) {
        final id = generation['id']?.toString() ?? '';
        final status = generation['status']?.toString() ?? 'unknown';
        final total = generation['total_scenes'] is num
            ? (generation['total_scenes'] as num).toInt()
            : 0;
        final completed = generation['completed_scenes'] is num
            ? (generation['completed_scenes'] as num).toInt()
            : 0;
        final progress = total == 0 ? null : (completed / total).clamp(0.0, 1.0);

        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ExpansionTile(
            leading: Icon(
              status == 'completed'
                  ? Icons.check_circle_outline
                  : status == 'failed'
                      ? Icons.error_outline
                      : Icons.movie_filter_outlined,
              color: status == 'completed'
                  ? Colors.greenAccent
                  : status == 'failed'
                      ? Colors.redAccent
                      : Theme.of(context).colorScheme.primary,
            ),
            title: Text('Generasi video · ${status.toUpperCase()}'),
            subtitle: Text(
              '$completed/$total scene selesai · ${generation['resolution'] ?? '720p'}',
            ),
            trailing: status == 'failed'
                ? IconButton(
                    tooltip: 'Ulangi scene gagal',
                    onPressed: id.isEmpty ? null : () => _retryVideoGeneration(id),
                    icon: const Icon(Icons.refresh),
                  )
                : const Icon(Icons.expand_more),
            onExpansionChanged: (expanded) {
              if (expanded && id.isNotEmpty && !_sceneFutures.containsKey(id)) {
                setState(() => _sceneFutures[id] = _loadScenes(id));
              }
            },
            children: [
              if (progress != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: LinearProgressIndicator(value: progress),
                ),
              if (generation['error_message'] != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    generation['error_message'].toString(),
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                ),
              if (id.isNotEmpty)
                FutureBuilder<List<Map<String, dynamic>>>(
                  future: _sceneFutures[id],
                  builder: (context, snapshot) {
                    if (_sceneFutures[id] == null) {
                      return const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('Buka kembali daftar ini untuk memuat scene.'),
                      );
                    }
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Padding(
                        padding: EdgeInsets.all(16),
                        child: LinearProgressIndicator(),
                      );
                    }
                    if (snapshot.hasError) {
                      return const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('Daftar scene tidak dapat dimuat.'),
                      );
                    }
                    final scenes = snapshot.data ?? [];
                    return Column(
                      children: scenes.map((scene) {
                        final sequence = scene['sequence']?.toString() ?? '-';
                        final sceneStatus = scene['status']?.toString() ?? 'unknown';
                        final start = scene['start_seconds'];
                        final end = scene['end_seconds'];
                        final assetId = scene['generated_asset_id']?.toString();
                        return ListTile(
                          dense: true,
                          leading: const Icon(Icons.movie_outlined),
                          title: Text('Scene $sequence · ${sceneStatus.toUpperCase()}'),
                          subtitle: Text(
                            '${_formatDuration(start)} – ${_formatDuration(end)}'
                            ' · ${scene['duration_seconds'] ?? '-'} detik'
                            '${assetId == null ? '' : '\nMedia ID: $assetId'}',
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
            ],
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

            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'AI video',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                FilledButton.icon(
                  onPressed: _creatingGeneration ? null : _startVideoGeneration,
                  icon: _creatingGeneration
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_awesome),
                  label: Text(_creatingGeneration ? 'Memproses...' : 'Buat klip AI'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Foto referensi karakter, potongan MP3 terkait, dan prompt dikirim ke fal.ai. '
              'Setiap scene merupakan permintaan provider berbayar. Hasil tahap ini '
              'masih berupa klip terpisah; penggabungan video dan soundtrack dilakukan '
              'pada tahap rendering.',
            ),
            const SizedBox(height: 12),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _generationsFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return const _InfoCard(
                    icon: Icons.error_outline,
                    message: 'Status generasi video tidak dapat dimuat.',
                  );
                }
                return _buildVideoGenerations(snapshot.data ?? []);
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
