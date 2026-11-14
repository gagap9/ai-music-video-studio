import 'package:flutter/material.dart';

class NewProjectScreen extends StatefulWidget {
  const NewProjectScreen({super.key});

  @override
  State<NewProjectScreen> createState() => _NewProjectScreenState();
}

class _NewProjectScreenState extends State<NewProjectScreen> {
  final titleController = TextEditingController();
  final promptController = TextEditingController();
  String resolution = '720p';
  String ratio = '16:9';
  int fps = 30;

  @override
  void dispose() {
    titleController.dispose();
    promptController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('New Music Video Project')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('Project information', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          TextField(
            controller: titleController,
            decoration: const InputDecoration(labelText: 'Project title', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 18),
          const Text('Video concept', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          TextField(
            controller: promptController,
            minLines: 4,
            maxLines: 7,
            decoration: const InputDecoration(
              hintText: 'Describe the music video concept, location, mood, and visual style...',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 22),
          const Text('Output settings', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: resolution,
            decoration: const InputDecoration(labelText: 'Resolution', border: OutlineInputBorder()),
            items: ['480p', '720p', '1080p', '1440p', '2160p']
                .map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
            onChanged: (v) => setState(() => resolution = v ?? '720p'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: ratio,
            decoration: const InputDecoration(labelText: 'Aspect ratio', border: OutlineInputBorder()),
            items: ['16:9', '9:16', '1:1', '4:5', '21:9']
                .map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
            onChanged: (v) => setState(() => ratio = v ?? '16:9'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            value: fps,
            decoration: const InputDecoration(labelText: 'Frame rate', border: OutlineInputBorder()),
            items: [24, 25, 30, 60]
                .map((v) => DropdownMenuItem(value: v, child: Text('$v FPS'))).toList(),
            onChanged: (v) => setState(() => fps = v ?? 30),
          ),
          const SizedBox(height: 22),
          FilledButton(
            onPressed: () {
              if (titleController.text.trim().isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Please enter a project title')),
                );
                return;
              }
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Project form ready. API integration is next.')),
              );
            },
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Text('Continue'),
            ),
          ),
        ],
      ),
    );
  }
}
