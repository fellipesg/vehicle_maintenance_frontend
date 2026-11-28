import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vehicle_maintenance/theme/theme_controller.dart';
import 'package:vehicle_maintenance/views/profile/settings_page.dart';

import '../../support_photos.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Sobre mostra a versão e o build instalados', (tester) async {
    PackageInfo.setMockInitialValues(
      appName: 'RevisaLog',
      packageName: 'br.com.revisalog.app',
      version: '9.8.7',
      buildNumber: '42',
      buildSignature: '',
    );
    final api = FakePhotosApi();

    await tester.pumpWidget(
      ChangeNotifierProvider<ThemeController>.value(
        value: ThemeController(initialMode: ThemeMode.light),
        child: providers(
          api,
          FakeAuth(api, {'user_type': 'user'}),
          child: const SettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Versão 9.8.7 (42)'), 200);

    expect(find.text('Versão 9.8.7 (42)'), findsOneWidget);
    expect(find.text('Versão 1.0.0'), findsNothing);
  });
}
