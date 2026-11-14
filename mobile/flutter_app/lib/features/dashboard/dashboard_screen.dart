import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/api_client.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late Future<Map<String, dynamic>> healthFuture;

  @override
  void initState() {
    super.initState();
    healthFuture = ApiClient().getHealth();
  }

  void refreshHealth() {
    setState(() {
      healthFuture = ApiClient().getHealth();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'AI Music Video Studio',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            onPressed: refreshHealth,
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh connection',
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: const LinearGradient(
                colors: [
                  Color(0xFF49317D),
                  Color(0xFF1F3D58),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'YOUR MUSIC. YOUR VISION.',
                  style: TextStyle(
                    fontSize: 12,
                    letterSpacing: 1.4,
                  ),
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
                  'Turn your band, music, and ideas '
                  'into a cinematic experience.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          FilledButton.icon(
            onPressed: () => context.push('/projects/new'),
            icon: const Icon(Icons.add),
            label: const Text('Create New Project'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 17),
            ),
          ),

          const SizedBox(height: 20),

          // Backend connection status.
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: FutureBuilder<Map<String, dynamic>>(
                future: healthFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState ==
                      ConnectionState.waiting) {
                    return const ListTile(
                      leading: CircularProgressIndicator(),
                      title: Text('Connecting to backend...'),
                      subtitle: Text('Checking API and database'),
                    );
                  }

                  if (snapshot.hasError) {
                    return ListTile(
                      leading: const Icon(
                        Icons.error_outline,
                        color: Colors.redAccent,
                      ),
                      title: const Text('Backend connection failed'),
                      subtitle: Text(
                        snapshot.error.toString(),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }

                  final data = snapshot.data ?? {};
                  final connected =
                      data['status'] == 'ok' &&
                      data['database'] == 'connected';

                  return ListTile(
                    leading: Icon(
                      connected
                          ? Icons.check_circle
                          : Icons.warning_amber_rounded,
                      color: connected
                          ? Colors.greenAccent
                          : Colors.orangeAccent,
                      size: 30,
                    ),
                    title: Text(
                      connected
                          ? 'Backend Connected'
                          : 'Backend Needs Attention',
                    ),
                    subtitle: Text(
                      'FastAPI: ${data['status'] ?? 'unknown'}'
                      '\nPostgreSQL: ${data['database'] ?? 'unknown'}',
                    ),
                    trailing: const Icon(Icons.cloud_done_outlined),
                  );
                },
              ),
            ),
          ),

          const SizedBox(height: 28),

          const Text(
            'Recent Projects',
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),

          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  Icon(
                    Icons.movie_creation_outlined,
                    size: 42,
                    color: Colors.white.withValues(alpha: .65),
                  ),
                  const SizedBox(height: 10),
                  const Text('No projects yet'),
                  const SizedBox(height: 4),
                  Text(
                    'Your music video projects will appear here.',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: .6),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
