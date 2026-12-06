import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mobile/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Eunoia opens to the sign-in screen when no session exists',
      (tester) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(const EunoiaApp());
    await tester.pumpAndSettle();

    expect(find.text('Eunoia'), findsOneWidget);
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Sign in to continue your conversations.'), findsOneWidget);
  });
}
