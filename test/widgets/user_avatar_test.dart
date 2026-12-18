import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vehicle_maintenance/widgets/user_avatar.dart';

void main() {
  const photo = UserAvatar(
    name: 'Gabriel',
    avatarUrl: 'https://example.com/avatar.jpg',
  );

  testWidgets('foto continua redonda dentro de uma Column com stretch',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [photo],
          ),
        ),
      ),
    );

    final clip = find.byType(ClipOval);
    expect(tester.getSize(clip), const Size(100, 100));
    expect(
      tester.getCenter(clip).dx,
      tester.getCenter(find.byType(Scaffold)).dx,
    );
  });

  testWidgets('não ocupa mais que o próprio diâmetro quando há espaço livre',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Center(child: photo))),
    );

    expect(tester.getSize(find.byType(UserAvatar)), const Size(100, 100));
  });
}
