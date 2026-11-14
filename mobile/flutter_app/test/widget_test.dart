import 'package:ai_music_video_studio/features/auth/auth_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Login screen renders its form', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: AuthScreen(isRegister: false)),
    );

    expect(find.text('AI Music Video Studio'), findsOneWidget);
    expect(find.text('Selamat datang kembali'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(2));
    expect(find.text('Masuk'), findsOneWidget);
  });

  testWidgets('Registration screen includes password confirmation',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: AuthScreen(isRegister: true)),
    );

    expect(find.text('Buat akun'), findsNWidgets(2));
    expect(find.byType(TextFormField), findsNWidgets(3));
    expect(find.text('Konfirmasi password'), findsOneWidget);
  });
}
