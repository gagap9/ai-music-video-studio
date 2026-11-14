import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth_controller.dart';

class BandManagementScreen extends StatefulWidget {
  const BandManagementScreen({super.key});

  @override
  State<BandManagementScreen> createState() => _BandManagementScreenState();
}

class _BandManagementScreenState extends State<BandManagementScreen> {
  late Future<List<Map<String, dynamic>>> _bandsFuture;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _bandsFuture = _loadBands();
  }

  Future<List<Map<String, dynamic>>> _loadBands() async {
    final response = await authController.api.dio.get('bands');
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

  Future<void> _createBand() async {
    final name = TextEditingController();
    final description = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Buat band'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: name,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Nama band'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Nama band wajib diisi.'
                    : null,
              ),
              TextField(
                controller: description,
                decoration: const InputDecoration(labelText: 'Deskripsi'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(dialogContext, {
                  'name': name.text.trim(),
                  'description': description.text.trim(),
                });
              }
            },
            child: const Text('Buat'),
          ),
        ],
      ),
    );

    name.dispose();
    description.dispose();
    if (values == null) return;

    try {
      await authController.api.dio.post(
        'bands',
        data: {
          'name': values['name'],
          'description': values['description']!.isEmpty
              ? null
              : values['description'],
        },
      );
      if (mounted) setState(_reload);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_errorMessage(error))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Band dan karakter')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createBand,
        icon: const Icon(Icons.add),
        label: const Text('Band baru'),
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _bandsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Band tidak dapat dimuat.'),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () => setState(_reload),
                    child: const Text('Coba lagi'),
                  ),
                ],
              ),
            );
          }

          final bands = snapshot.data ?? [];
          if (bands.isEmpty) {
            return const Center(
              child: Text('Belum ada band. Buat band pertama Anda.'),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            itemCount: bands.length,
            itemBuilder: (context, index) {
              final band = bands[index];
              final id = band['id']?.toString() ?? '';
              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: ExpansionTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.groups_outlined),
                  ),
                  title: Text(band['name']?.toString() ?? 'Band tanpa nama'),
                  subtitle: Text(
                    band['description']?.toString().isNotEmpty == true
                        ? band['description'].toString()
                        : 'Anggota dan instrumen band',
                  ),
                  children: [
                    if (id.isNotEmpty) _CharactersPanel(bandId: id),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _CharactersPanel extends StatefulWidget {
  const _CharactersPanel({required this.bandId});

  final String bandId;

  @override
  State<_CharactersPanel> createState() => _CharactersPanelState();
}

class _CharactersPanelState extends State<_CharactersPanel> {
  final Map<String, Future<List<Map<String, dynamic>>>> _assetFutures = {};

  String _errorMessage(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map && data['detail'] != null) {
        return data['detail'].toString();
      }
      return error.message ?? 'Upload gagal.';
    }
    return error.toString();
  }

  late Future<List<Map<String, dynamic>>> _charactersFuture;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _assetFutures.clear();
    _charactersFuture = _loadCharacters();
  }

  Future<List<Map<String, dynamic>>> _assetsFor(String characterId) {
    return _assetFutures.putIfAbsent(characterId, () async {
      final response = await authController.api.dio.get(
        'assets',
        queryParameters: {'character_id': characterId},
      );
      if (response.data is! List) return [];
      return (response.data as List)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
    });
  }

  Future<List<Map<String, dynamic>>> _loadCharacters() async {
    final response = await authController.api.dio.get(
      'bands/${widget.bandId}/characters',
    );
    if (response.data is! List) return [];
    return (response.data as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<void> _addCharacter() async {
    final name = TextEditingController();
    final instrument = TextEditingController();
    final appearance = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Tambah karakter'),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Nama karakter'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Nama wajib diisi.'
                      : null,
                ),
                TextFormField(
                  controller: instrument,
                  decoration: const InputDecoration(
                    labelText: 'Instrumen / peran',
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Instrumen wajib diisi.'
                      : null,
                ),
                TextField(
                  controller: appearance,
                  minLines: 2,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Deskripsi penampilan (opsional)',
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(dialogContext, {
                  'name': name.text.trim(),
                  'instrument': instrument.text.trim(),
                  'appearance_description': appearance.text.trim(),
                });
              }
            },
            child: const Text('Tambah'),
          ),
        ],
      ),
    );

    name.dispose();
    instrument.dispose();
    appearance.dispose();
    if (values == null) return;

    try {
      await authController.api.dio.post(
        'bands/${widget.bandId}/characters',
        data: {
          'name': values['name'],
          'instrument': values['instrument'],
          'appearance_description':
              values['appearance_description']!.isEmpty
                  ? null
                  : values['appearance_description'],
        },
      );
      if (mounted) setState(_reload);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    }
  }


  Future<void> _uploadReference(String characterId) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;

    final file = result.files.single;
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('File gambar tidak dapat dibaca.')),
        );
      }
      return;
    }
    if (bytes.length > 20 * 1024 * 1024) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ukuran gambar maksimum 20 MB.')),
        );
      }
      return;
    }

    try {
      final form = FormData.fromMap({
        'file': MultipartFile.fromBytes(bytes, filename: file.name),
        'purpose': 'character_reference',
        'character_id': characterId,
      });
      await authController.api.dio.post(
        'assets/upload',
        data: form,
        options: Options(contentType: Headers.multipartFormDataContentType),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Foto referensi karakter berhasil diunggah.')),
        );
        setState(() => _assetFutures.remove(characterId));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_errorMessage(error))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _charactersFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const LinearProgressIndicator();
              }
              if (snapshot.hasError) {
                return const Text('Anggota band tidak dapat dimuat.');
              }
              final members = snapshot.data ?? [];
              if (members.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Text('Belum ada anggota band.'),
                );
              }
              return Column(
                children: members.map((member) {
                  final characterId = member['id']?.toString() ?? '';
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.person_outline),
                        title: Text(member['name']?.toString() ?? 'Tanpa nama'),
                        subtitle: Text(
                          member['instrument']?.toString() ?? 'Instrumen belum diatur',
                        ),
                        trailing: IconButton(
                          tooltip: 'Unggah foto referensi',
                          onPressed: characterId.isEmpty
                              ? null
                              : () => _uploadReference(characterId),
                          icon: const Icon(Icons.add_a_photo_outlined),
                        ),
                      ),
                      if (characterId.isNotEmpty)
                        FutureBuilder<List<Map<String, dynamic>>>(
                          future: _assetsFor(characterId),
                          builder: (context, assetSnapshot) {
                            final assets = assetSnapshot.data ?? [];
                            if (assetSnapshot.connectionState ==
                                ConnectionState.waiting) {
                              return const LinearProgressIndicator();
                            }
                            if (assets.isEmpty) return const SizedBox.shrink();
                            return Padding(
                              padding: const EdgeInsets.only(
                                left: 42,
                                bottom: 8,
                              ),
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: assets.map((asset) {
                                  return Chip(
                                    avatar: const Icon(
                                      Icons.image_outlined,
                                      size: 16,
                                    ),
                                    label: Text(
                                      asset['original_filename']?.toString() ??
                                          'Reference image',
                                    ),
                                  );
                                }).toList(),
                              ),
                            );
                          },
                        ),
                    ],
                  );
                }).toList(),
              );
            },
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _addCharacter,
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Tambah karakter'),
            ),
          ),
        ],
      ),
    );
  }
}
