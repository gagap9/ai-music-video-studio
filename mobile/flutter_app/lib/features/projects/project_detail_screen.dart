import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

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
  late Future<Map<String, dynamic>> _providerStatusFuture;
  final Map<String, Future<List<Map<String, dynamic>>>> _sceneFutures = {};
  final Map<String, Future<List<Map<String, dynamic>>>> _renderFutures = {};
  final Set<String> _renderingFor = {};
  bool _uploading = false;
  bool _creatingGeneration = false;
  String? _startingAnalysisFor;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    for (final id in _sceneFutures.keys.toList()) {
      _sceneFutures[id] = _loadScenes(id);
    }
    for (final id in _renderFutures.keys.toList()) {
      _renderFutures[id] = _loadRenders(id);
    }
    _projectFuture = _loadProject();
    _assetsFuture = _loadAssets();
    _analysesFuture = _loadAnalyses();
    _generationsFuture = _loadGenerations();
    _providerStatusFuture = _loadProviderStatus();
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


  Future<Map<String, dynamic>> _loadProviderStatus() async {
    final response = await authController.api.dio.get('video-provider/status');
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<List<Map<String, dynamic>>> _loadRenders(String generationId) async {
    final response = await authController.api.dio.get(
      'video-generations/$generationId/renders',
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
      final aspectRatio = project['aspect_ratio']?.toString() ?? '16:9';
      if (aspectRatio != '16:9' && aspectRatio != '9:16') {
        _showMessage(
          'Wan 2.2 lokal saat ini mendukung rasio 16:9 atau 9:16. Ubah rasio proyek terlebih dahulu.',
        );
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
                      DropdownButtonFormField<int>(
                        initialValue: sceneDuration,
                        decoration: const InputDecoration(
                          labelText: 'Durasi setiap klip',
                        ),
                        items: const [5]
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
                        items: const ['720p']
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
                      const SizedBox(height: 8),
                      const Text(
                        'Klip diproses oleh ComfyUI di komputer/GPU lokal Anda. Tidak ada biaya API per klip. '
                        'Komputer harus menyala selama proses generasi. Foto referensi dikirim '
                        'ke ComfyUI lokal; MP3 asli tidak dikirim ke layanan AI. '
                        'Hasil tahap ini masih berupa klip terpisah; penggabungan dengan '
                        'soundtrack dilakukan pada tahap rendering.',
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
          'Hanya scene yang belum selesai akan diproses ulang menggunakan GPU lokal. '
          'Komputer dan ComfyUI harus tetap menyala.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Ulangi scene'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await authController.api.dio.post(
        'video-generations/$generationId/retry',
        data: <String, dynamic>{},
      );
      if (mounted) {
        setState(_reload);
        _showMessage('Scene yang gagal dimasukkan kembali ke antrean.');
      }
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    }
  }


  Future<void> _startFinalRender(String generationId) async {
    final existingRenders = await _loadRenders(generationId);
    if (!mounted) return;
    final hasActiveRender = existingRenders.any((render) {
      final status = render['status']?.toString();
      return status == 'queued' || status == 'processing';
    });
    if (hasActiveRender) {
      _showMessage('Rendering video final untuk generasi ini masih berjalan.');
      setState(() => _renderFutures[generationId] = _loadRenders(generationId));
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Buat video musik final?'),
        content: const Text(
          'FFmpeg akan menggabungkan semua scene, menyesuaikan ukuran video '
          'dan frame rate, lalu memasukkan MP3 asli sebagai soundtrack. '
          'Proses memakai CPU, ruang penyimpanan, dan komputer harus tetap menyala. '
          'Tidak ada biaya API video.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Mulai rendering'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;

    setState(() => _renderingFor.add(generationId));
    try {
      await authController.api.dio.post(
        'video-generations/$generationId/renders',
      );
      if (!mounted) return;
      setState(() {
        _renderFutures[generationId] = _loadRenders(generationId);
        _generationsFuture = _loadGenerations();
      });
      _showMessage('Rendering video final dimasukkan ke antrean.');
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _renderingFor.remove(generationId));
    }
  }

  Future<void> _previewFinalVideo(String renderId) async {
    VideoPlayerController? controller;
    try {
      final response = await authController.api.dio.get(
        'video-renders/$renderId/playback-url',
      );
      final playback = Map<String, dynamic>.from(response.data as Map);
      final streamPath = playback['stream_path']?.toString();
      if (streamPath == null || streamPath.isEmpty) {
        throw StateError('Tautan pratinjau video tidak tersedia.');
      }
      final base = authController.api.dio.options.baseUrl;
      final uri = Uri.parse(base).resolve(streamPath);
      final player = VideoPlayerController.networkUrl(uri);
      controller = player;
      await player.initialize();
      if (!mounted) return;

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Pratinjau video musik'),
          content: SizedBox(
            width: 860,
            child: AspectRatio(
              aspectRatio: player.value.aspectRatio,
              child: VideoPlayer(player),
            ),
          ),
          actions: [
            ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: player,
              builder: (context, value, child) => IconButton(
                tooltip: value.isPlaying ? 'Jeda' : 'Putar',
                onPressed: () {
                  if (value.isPlaying) {
                    player.pause();
                  } else {
                    player.play();
                  }
                },
                icon: Icon(
                  value.isPlaying ? Icons.pause_circle : Icons.play_circle,
                ),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Tutup'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) _showMessage('Video tidak dapat diputar: $error');
    } finally {
      await controller?.dispose();
    }
  }

  Widget _buildVideoRenders(List<Map<String, dynamic>> renders) {
    if (renders.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('Belum ada proses rendering final.'),
      );
    }

    return Column(
      children: renders.map((render) {
        final status = render['status']?.toString() ?? 'unknown';
        final assetId = render['output_asset_id']?.toString();
        final failed = status == 'failed';
        final completed = status == 'completed' && assetId != null;
        return ListTile(
          dense: true,
          leading: Icon(
            completed
                ? Icons.video_file
                : failed
                    ? Icons.error_outline
                    : Icons.hourglass_top,
            color: completed
                ? Colors.greenAccent
                : failed
                    ? Colors.redAccent
                    : Theme.of(context).colorScheme.primary,
          ),
          title: Text('Video final · ${status.toUpperCase()}'),
          subtitle: Text(
            '${render['resolution'] ?? '720p'} · '
            '${render['aspect_ratio'] ?? '16:9'} · '
            '${_formatDuration(render['total_duration_seconds'])}'
            '${failed && render['error_message'] != null ? '\n${render['error_message']}' : ''}',
          ),
          trailing: completed
              ? IconButton(
                  tooltip: 'Putar pratinjau video',
                  onPressed: () => _previewFinalVideo(render['id'].toString()),
                  icon: const Icon(Icons.play_circle_outline),
                )
              : null,
        );
      }).toList(),
    );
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



  Widget _buildProviderStatus(Map<String, dynamic> status) {
    final available = status['available'] == true;
    return Card(
      child: ListTile(
        leading: Icon(
          available ? Icons.memory : Icons.memory_outlined,
          color: available ? Colors.greenAccent : Colors.orangeAccent,
        ),
        title: Text(
          available ? 'ComfyUI lokal terhubung' : 'ComfyUI belum terhubung',
        ),
        subtitle: Text(
          available
              ? 'Wan 2.2 TI2V 5B · GPU lokal siap menerima antrean'
              : (status['error']?.toString() ??
                  'Jalankan ComfyUI dan pastikan COMFYUI_URL dapat dijangkau backend.'),
        ),
        trailing: IconButton(
          tooltip: 'Periksa ComfyUI',
          onPressed: () => setState(_reload),
          icon: const Icon(Icons.refresh),
        ),
      ),
    );
  }

  Widget _buildProviderStatusError() {
    return const _InfoCard(
      icon: Icons.memory_outlined,
      message: 'Status ComfyUI tidak dapat diperiksa. Pastikan backend versi terbaru sudah berjalan.',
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
              if (expanded && id.isNotEmpty) {
                setState(() {
                  _sceneFutures.putIfAbsent(id, () => _loadScenes(id));
                  _renderFutures.putIfAbsent(id, () => _loadRenders(id));
                });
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
              if (status == 'completed')
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      onPressed: _renderingFor.contains(id) || id.isEmpty
                          ? null
                          : () => _startFinalRender(id),
                      icon: _renderingFor.contains(id)
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.movie_creation_outlined),
                      label: Text(
                        _renderingFor.contains(id)
                            ? 'Menyiapkan...'
                            : 'Buat video final',
                      ),
                    ),
                  ),
                ),
              if (id.isNotEmpty)
                FutureBuilder<List<Map<String, dynamic>>>(
                  future: _renderFutures[id],
                  builder: (context, snapshot) {
                    if (_renderFutures[id] == null) {
                      return const SizedBox.shrink();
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
                        child: Text('Status rendering tidak dapat dimuat.'),
                      );
                    }
                    return _buildVideoRenders(snapshot.data ?? []);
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

            const SizedBox(height: 12),
            FutureBuilder<Map<String, dynamic>>(
              future: _providerStatusFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Card(
                    child: ListTile(
                      leading: CircularProgressIndicator(),
                      title: Text('Memeriksa ComfyUI lokal...'),
                    ),
                  );
                }
                if (snapshot.hasError) return _buildProviderStatusError();
                return _buildProviderStatus(snapshot.data ?? {});
              },
            ),

            const SizedBox(height: 8),
            const Text(
              'Klip dibuat melalui ComfyUI lokal menggunakan GPU komputer Anda, tanpa biaya API per klip. '
              'Profil saat ini mendukung 16:9 landscape atau 9:16 portrait pada 720p-class. '
              'ComfyUI harus berjalan dan dapat dijangkau backend selama proses. '
              'Foto referensi diproses secara lokal; soundtrack MP3 asli digabungkan '
              'pada tahap rendering setelah klip selesai.',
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
