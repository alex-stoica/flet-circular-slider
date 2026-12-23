import 'dart:math' as math;

import 'package:flet/flet.dart';
import 'package:flet_circular_slider/src/flet_circular_slider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sleek_circular_slider/sleek_circular_slider.dart';

class BackendStub implements FletBackend {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class RecordingControl extends Control {
  static final _backend = BackendStub();
  final events = <String>[];
  RecordingControl({int? throttle})
    : super(
        id: 1,
        type: 'flet_circular_slider',
        backend: _backend,
        properties: {
          'value': 50.0,
          'size': 200.0,
          'divisions': 100,
          'animation_enabled': false,
          'hide_shadow': true,
          'change_throttle_ms': throttle,
        },
      );

  @override
  void triggerEvent(String eventName, [dynamic data]) {
    events.add('$eventName:$data');
  }

  @override
  void updateProperties(
    Map<String, dynamic> props, {
    bool dart = true,
    bool python = true,
    bool notify = false,
  }) {
    properties.addAll(props);
    events.add('sync:${props['value']}');
  }
}

Widget host(RecordingControl control) => MaterialApp(
  home: Center(child: FletCircularSliderControl(control: control)),
);

class PaintCounter extends CustomPainter {
  int paints = 0;
  @override
  void paint(Canvas canvas, Size size) {
    paints++;
  }

  @override
  bool shouldRepaint(PaintCounter oldDelegate) => false;
}

void main() {
  testWidgets('changing the arc preserves value and invalidates old gestures', (
    tester,
  ) async {
    final control = RecordingControl();
    await tester.pumpWidget(host(control));
    expect(find.text('50'), findsOneWidget);
    final old = tester.widget<SleekCircularSlider>(
      find.byType(SleekCircularSlider),
    );
    control.properties['angle_range'] = 120.0;
    await tester.pumpWidget(host(control));
    expect(find.text('50'), findsOneWidget);
    old.onChangeStart!(50);
    old.onChangeEnd!(75);
    expect(control.events, isEmpty);
    final current = tester.widget<SleekCircularSlider>(
      find.byType(SleekCircularSlider),
    );
    current.onChangeStart!(50);
    current.onChange!(60);
    control.properties.addAll({'start_angle': 30.0, 'value': 35.0});
    await tester.pumpWidget(host(control));
    current.onChangeEnd!(75);
    expect(find.text('35'), findsOneWidget);
    expect(control.events.where((e) => e.startsWith('change_end')), isEmpty);
  });

  testWidgets('cancel preserves off-grid model values', (tester) async {
    final control = RecordingControl();
    control.properties.addAll({'value': 52.0, 'divisions': 10});
    await tester.pumpWidget(host(control));
    final center = tester.getCenter(find.byType(SleekCircularSlider));
    final drag = await tester.startGesture(center + const Offset(0, -90));
    await drag.moveTo(center + const Offset(90, 0));
    await tester.pump();
    await drag.cancel();
    await tester.pump();
    expect(control.events, contains('sync:52.0'));
    expect(control.properties['value'], 52.0);
    expect(find.text('50'), findsOneWidget);
  });

  testWidgets('tiny divisions emit distinct values', (tester) async {
    final control = RecordingControl();
    control.properties.addAll({
      'min': 0.0,
      'max': 1e-10,
      'value': 0.0,
      'divisions': 4,
    });
    await tester.pumpWidget(host(control));
    final slider = tester.widget<SleekCircularSlider>(
      find.byType(SleekCircularSlider),
    );
    slider.onChangeStart!(0);
    for (final value in [0.0, 2.5e-11, 5e-11, 7.5e-11, 1e-10]) {
      slider.onChange!(value);
    }
    final values = control.events.where((e) => e.startsWith('change:'));
    expect(values.map((e) => double.parse(e.split(':').last)).toList(), [
      0.0,
      2.5e-11,
      5e-11,
      7.5e-11,
      1e-10,
    ]);
  });

  for (final side in ['start', 'end']) {
    testWidgets('a single $side color paints a solid arc', (tester) async {
      final control = RecordingControl();
      control.properties['progress_bar_${side}_color'] = '#ff0000';
      await tester.pumpWidget(host(control));
      final slider = tester.widget<SleekCircularSlider>(
        find.byType(SleekCircularSlider),
      );
      expect(slider.appearance.customColors!.progressBarColors, [
        const Color(0xffff0000),
        const Color(0xffff0000),
      ]);
    });
  }

  testWidgets('gradient colors resolve through Flet', (tester) async {
    final control = RecordingControl();
    control.properties['progress_bar_colors'] = ['#ff0000', '#0000ff'];
    await tester.pumpWidget(host(control));
    final slider = tester.widget<SleekCircularSlider>(
      find.byType(SleekCircularSlider),
    );
    expect(slider.appearance.customColors!.progressBarColors, [
      const Color(0xffff0000),
      const Color(0xff0000ff),
    ]);
    expect(tester.takeException(), isNull);
  });
  testWidgets('disabling a drag cancels pending events and accepts values', (
    tester,
  ) async {
    final control = RecordingControl(throttle: 100);
    await tester.pumpWidget(host(control));
    final slider = tester.widget<SleekCircularSlider>(
      find.byType(SleekCircularSlider),
    );
    slider.onChangeStart!(50);
    slider.onChange!(60);
    slider.onChange!(70);
    control.properties.addAll({'disabled': true, 'value': 25.0});
    await tester.pumpWidget(host(control));
    await tester.pump(const Duration(milliseconds: 150));
    expect(control.events, contains('change:60'));
    expect(control.events, isNot(contains('change:70')));
    expect(
      control.events.last,
      'change_cancel:{"reason":"disabled","value":25.0}',
    );
    expect(find.text('25'), findsOneWidget);
  });

  testWidgets('drag painting stays inside the slider', (tester) async {
    final control = RecordingControl();
    final painter = PaintCounter();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: CustomPaint(
            painter: painter,
            child: FletCircularSliderControl(control: control),
          ),
        ),
      ),
    );
    final paints = painter.paints;
    final center = tester.getCenter(find.byType(SleekCircularSlider));
    final gesture = await tester.startGesture(center + const Offset(0, -90));
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveTo(center + const Offset(90, 0));
    await tester.pump();
    expect(painter.paints, paints);
    await gesture.up();
  });

  testWidgets('cancellation permits later programmatic updates', (
    tester,
  ) async {
    final control = RecordingControl(throttle: 100);
    await tester.pumpWidget(host(control));
    final center = tester.getCenter(find.byType(SleekCircularSlider));
    final gesture = await tester.startGesture(center + const Offset(0, -90));
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveTo(center + const Offset(90, 0));
    await gesture.cancel();
    control.properties['value'] = 25.0;
    await tester.pumpWidget(host(control));
    expect(find.text('25'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 150));
    expect(control.events.where((e) => e.startsWith('change_end')), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('trailing changes retain the throttle interval', (tester) async {
    final control = RecordingControl(throttle: 100);
    await tester.pumpWidget(host(control));
    final slider = tester.widget<SleekCircularSlider>(
      find.byType(SleekCircularSlider),
    );
    slider.onChangeStart!(50);
    slider.onChange!(60);
    slider.onChange!(70);
    await tester.pump(const Duration(milliseconds: 100));
    slider.onChange!(80);
    expect(control.events.last, 'change:70');
    await tester.pump(const Duration(milliseconds: 100));
    expect(control.events.last, 'change:80');
    slider.onChangeEnd!(80);
  });

  testWidgets('release flushes final change before end with no late events', (
    tester,
  ) async {
    final control = RecordingControl(throttle: 100);
    await tester.pumpWidget(host(control));
    final slider = tester.widget<SleekCircularSlider>(
      find.byType(SleekCircularSlider),
    );
    slider.onChangeStart!(50);
    slider.onChange!(60);
    slider.onChange!(70);
    slider.onChangeEnd!(75);
    expect(control.events, [
      'change_start:50',
      'change:60',
      'change:75',
      'sync:75.0',
      'change_end:75',
    ]);
    await tester.pump(const Duration(milliseconds: 150));
    expect(control.events.last, 'change_end:75');
  });

  testWidgets('a new drag discards pending changes from the previous drag', (
    tester,
  ) async {
    final control = RecordingControl(throttle: 100);
    await tester.pumpWidget(host(control));
    final slider = tester.widget<SleekCircularSlider>(
      find.byType(SleekCircularSlider),
    );
    slider.onChangeStart!(50);
    slider.onChange!(60);
    slider.onChange!(70);
    slider.onChangeStart!(80);
    await tester.pump(const Duration(milliseconds: 150));
    expect(control.events.last, 'change_start:80');
  });

  testWidgets('counter-clockwise dragging survives backend rebuilds', (
    tester,
  ) async {
    final control = RecordingControl();
    control.properties['counter_clockwise'] = true;
    await tester.pumpWidget(host(control));
    final center = tester.getCenter(find.byType(SleekCircularSlider));
    Offset point(double degrees) =>
        center +
        Offset(
          90 * math.cos(degrees * math.pi / 180),
          90 * math.sin(degrees * math.pi / 180),
        );
    final gesture = await tester.startGesture(point(30));
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveTo(point(-6));
    await tester.pump();
    expect(find.text('65'), findsOneWidget);
    control.properties['value'] = 20.0;
    await tester.pumpWidget(host(control));
    expect(find.text('65'), findsOneWidget);
    await gesture.up();
    await tester.pump();
    expect(control.properties['value'], 65.0);
  });

  testWidgets('backend echoes cannot pull an active drag backwards', (
    tester,
  ) async {
    final control = RecordingControl();
    await tester.pumpWidget(host(control));
    final center = tester.getCenter(find.byType(SleekCircularSlider));
    final gesture = await tester.startGesture(center + const Offset(0, -90));
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveTo(
      center +
          Offset(90 * math.cos(-0.3 * math.pi), 90 * math.sin(-0.3 * math.pi)),
    );
    await tester.pump();
    expect(find.text('65'), findsOneWidget);
    control.properties['value'] = 20.0;
    await tester.pumpWidget(host(control));
    expect(find.text('65'), findsOneWidget);
    await gesture.up();
    await tester.pump();
    expect(control.properties['value'], 65.0);
  });
  testWidgets('two gestures without parent rebuild', (tester) async {
    final control = RecordingControl();
    await tester.pumpWidget(host(control));
    final target = find.byType(SleekCircularSlider);
    final center = tester.getCenter(target);
    final first = await tester.startGesture(center + const Offset(0, -90));
    await first.moveTo(center + const Offset(90, 0));
    await tester.pump();
    await first.moveTo(center + const Offset(82, -34));
    await tester.pump();
    await first.up();
    await tester.pump();
    final saved = control.properties['value'];
    expect(saved, isNot(50.0));
    final second = await tester.startGesture(center + const Offset(90, 0));
    await second.moveTo(center + const Offset(0, -90));
    await tester.pump();
    await second.moveTo(center + const Offset(-34, -82));
    await tester.pump();
    await second.cancel();
    await tester.pump();
    expect(control.properties['value'], saved);
  });
  testWidgets('cancel restores the value and ignores late callbacks', (
    tester,
  ) async {
    final control = RecordingControl(throttle: 100);
    await tester.pumpWidget(host(control));
    final finder = find.byType(SleekCircularSlider);
    final slider = tester.widget<SleekCircularSlider>(finder);
    final gesture = await tester.startGesture(
      tester.getCenter(finder) + const Offset(0, -90),
    );
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveBy(const Offset(65, 30));
    await tester.pump();
    await gesture.cancel();
    await tester.pump();
    final count = control.events.length;
    expect(control.events, contains('sync:50.0'));
    expect(
      control.events.last,
      'change_cancel:{"reason":"pointer","value":50.0}',
    );
    slider.onChange!(90);
    slider.onChangeEnd!(90);
    await tester.pump(const Duration(milliseconds: 200));
    expect(control.events, hasLength(count));
    expect(control.properties['value'], 50);
    expect(find.text('50'), findsOneWidget);
  });
}
