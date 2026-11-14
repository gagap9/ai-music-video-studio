import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth_controller.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late Future<List<Map<String, dynamic>>> _projectsFuture;
  late Future<Map<String, dynamic>> _healthFuture;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _projectsFuture = _loadProjects();
    _healthFuture = authController.api.getHealth();
  }

  Future<List<Map<String, dynamic>>> _loadProjects() async {
    final response = await authController.api.dio.get('projects');
    if (response.data is! List) {
      throw const FormatException('Invalid projects response.');
    }
    return (response.data as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<void> _refresh() async {
    setState(_reload);
    try {
      await Future.wait<Object?>([_projectsFuture, _healthFuture]);
    } catch (_) {
      // Individual panels render their own errors.
    }
  }

  Future<void> _createProject() async {
    final created = await context.push<bool>('/projects/new');
    if (created == true && mounted) setState(_reload);
  }

  Future<void> _deleteProject(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus proyek?'),
        content: const Text('Tindakan ini tidak dapat dibatalkan.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await authController.api.dio.delete('projects/$id');
      if (mounted) {
        setState(_reload);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Proyek berhasil dihapus.')),
        );
      }
    } on DioException catch (error) {
      if (mounted) _showError(error);
    }
  }

  void _showError(Object error) {
    final data = error is DioException ? error.response?.data : null;
    final message = data is Map && data['detail'] != null
        ? data['detail'].toString()
        : error is DioException
            ? error.message ?? 'Permintaan gagal.'
            : error.toString();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final email = authController.user?['email']?.toString();

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'AI Music Video Studio',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
          ),
          IconButton(
            onPressed: authController.logout,
            icon: const Icon(Icons.logout),
            tooltip: 'Keluar',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            if (email != null) ...[
              Text(
                'Masuk sebagai $email',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
            ],
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                gradient: const LinearGradient(
                  colors: [Color(0xFF49317D), Color(0xFF1F3D58)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'YOUR MUSIC. YOUR VISION.',
                    style: TextStyle(fontSize: 12, letterSpacing: 1.4),
                  ),
                  SizedBox(height: 12),
                  Text(
                    'Create your next\nAI music video.',
                    style: TextStyle(
                      fontSize: 27,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Turn your band, music, and ideas into a cinematic experience.',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _createProject,
              icon: const Icon(Icons.add),
              label: const Text('Buat proyek baru'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 17),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => context.push('/bands'),
              icon: const Icon(Icons.groups_outlined),
              label: const Text('Kelola band dan karakter'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 15),
              ),
            ),
            const SizedBox(height: 18),
            Card(
              child: FutureBuilder<Map<String, dynamic>>(
                future: _healthFuture,
                builder: (context, snapshot) {
                  final connected = snapshot.hasData &&
                      snapshot.data?['status'] == 'ok' &&
                      snapshot.data?['database'] == 'connected';
                  final waiting =
                      snapshot.connectionState == ConnectionState.waiting;

                  return ListTile(
                    leading: Icon(
                      waiting
                          ? Icons.cloud_sync_outlined
                          : connected
                              ? Icons.check_circle
                              : Icons.error_outline,
                      color: waiting
                          ? Theme.of(context).colorScheme.primary
                          : connected
                              ? Colors.greenAccent
                              : Colors.orangeAccent,
                    ),
                    title: Text(
                      waiting
                          ? 'Memeriksa backend'
                          : connected
                              ? 'Backend terhubung'
                              : 'Backend tidak tersedia',
                    ),
                    subtitle: Text(
                      snapshot.hasData
                          ? 'FastAPI: ${snapshot.data?['status']} · '
                              'PostgreSQL: ${snapshot.data?['database']}'
                          : snapshot.hasError
                              ? 'Tidak dapat memeriksa koneksi API/database.'
                              : 'Memeriksa API dan database.',
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 26),
            Text(
              'Proyek Anda',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 12),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _projectsFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(28),
                      child: CircularProgressIndicator(),
                    ),
                  );
                }
                if (snapshot.hasError) {
                  return const _MessageCard(
                    icon: Icons.cloud_off_outlined,
                    message: 'Proyek gagal dimuat. Tarik layar untuk mencoba lagi.',
                  );
                }

                final projects = snapshot.data ?? [];
                if (projects.isEmpty) {
                  return const _MessageCard(
                    icon: Icons.movie_creation_outlined,
                    message: 'Belum ada proyek. Buat video musik pertama Anda.',
                  );
                }

                return Column(
                  children: projects.map((project) {
                    final id = project['id']?.toString() ?? '';
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        onTap: id.isEmpty ? null : () => context.push('/projects/$id'),
                        leading: const CircleAvatar(
                          child: Icon(Icons.movie_outlined),
                        ),
                        title: Text(
                          project['title']?.toString() ?? 'Proyek tanpa judul',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${project['status'] ?? 'draft'} · '
                          '${project['resolution'] ?? '720p'} · '
                          '${project['aspect_ratio'] ?? '16:9'}',
                        ),
                        trailing: IconButton(
                          tooltip: 'Hapus proyek',
                          onPressed:
                              id.isEmpty ? null : () => _deleteProject(id),
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({required this.icon, required this.message});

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
              size: 38,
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
