import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upm/main.dart';

void main() {
  testWidgets('UPM app starts with the configured application shell',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.title, 'UPM Mobile - Offline First');
    expect(app.debugShowCheckedModeBanner, isFalse);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
