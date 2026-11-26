import 'package:absorb/main.dart' show flatNotifier;
import 'package:absorb/services/fork/theme/bo_theme.dart';
import 'package:absorb/services/fork/theme/theme_store.dart';
import 'package:absorb/widgets/fork/segmented.dart';
import 'package:absorb/widgets/fork/theme/segmented_tabs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<TabController> _pump(WidgetTester tester) async {
  late TabController controller;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: _Host(onController: (c) => controller = c)),
    ),
  );
  return controller;
}

class _Host extends StatefulWidget {
  const _Host({required this.onController});
  final ValueChanged<TabController> onController;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> with SingleTickerProviderStateMixin {
  late final controller = TabController(length: 2, vsync: this);
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    widget.onController(controller);
    return Column(
      children: [
        forkSegmentedTabs(
          context,
          TabBar(
            controller: controller,
            tabs: const [
              Tab(text: 'Request'),
              Tab(text: 'Mine'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: controller,
            children: const [Text('one'), Text('two')],
          ),
        ),
      ],
    );
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ForkTheme.resetForTest();
  });
  tearDown(() => flatNotifier.value = false);

  testWidgets(
    'themed tabs are the Stats segmented control, tied to the controller',
    (tester) async {
      ForkTheme.applyTemplate(boThemeTemplates.first);
      final controller = await _pump(tester);
      expect(find.byType(TabBar), findsNothing);
      expect(find.byType(ForkSegmented<int>), findsOneWidget);
      await tester.tap(find.text('Mine'));
      await tester.pumpAndSettle();
      expect(controller.index, 1);
      expect(find.text('two'), findsOneWidget);
      controller.index = 0;
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ForkSegmented<int>>(find.byType(ForkSegmented<int>))
            .selected,
        0,
      );
    },
  );

  testWidgets('the Absorb look and black background draw the same control', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.byType(ForkSegmented<int>), findsOneWidget);
    ForkTheme.applyTemplate(boThemeTemplates.first);
    flatNotifier.value = true;
    await _pump(tester);
    expect(find.byType(ForkSegmented<int>), findsOneWidget);
  });

  testWidgets('icon and label tabs keep their icons', (tester) async {
    late TabController controller;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DefaultTabController(
            length: 2,
            child: Builder(
              builder: (context) {
                controller = DefaultTabController.of(context);
                return forkSegmentedTabs(
                  context,
                  TabBar(
                    controller: controller,
                    tabs: const [
                      Tab(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.sort),
                            SizedBox(width: 6),
                            Text('Sort'),
                          ],
                        ),
                      ),
                      Tab(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [Icon(Icons.filter_list), Text('Filter')],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    final control = tester.widget<ForkSegmented<int>>(
      find.byType(ForkSegmented<int>),
    );
    expect(control.segments.map((s) => s.label), ['Sort', 'Filter']);
    expect(control.segments.map((s) => s.icon), [
      Icons.sort,
      Icons.filter_list,
    ]);
  });
}
