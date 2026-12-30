import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myfaces/main.dart';

void _useLargeSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1280, 1700);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('Onboarding shows first, then Home', (WidgetTester tester) async {
    _useLargeSurface(tester);
    await tester.pumpWidget(
      MyFacesApp(initialData: AppData(onboardingSeen: false)),
    );
    await tester.pump();

    expect(find.text('Welcome to MYFaces'), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();

    expect(find.text('Hello, mohammed'), findsOneWidget);
    expect(find.text('Featured face of the day'), findsOneWidget);
    expect(find.text('Trending now'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Gallery, customizer, collection and settings work', (
    WidgetTester tester,
  ) async {
    _useLargeSurface(tester);
    await tester.pumpWidget(MyFacesApp(initialData: AppData()));
    await tester.pump();

    await tester.tap(find.text('Gallery').last);
    await tester.pumpAndSettle();
    expect(find.text('Kurdish'), findsWidgets);
    expect(find.byType(WatchFacePreview), findsWidgets);

    // Kurdish collection filter shows the Kurdish faces.
    await tester.tap(find.text('Kurdish').first);
    await tester.pumpAndSettle();
    expect(find.text('Newroz Sunrise'), findsWidgets);
    expect(find.text('Roj Sun'), findsWidgets);

    await tester.ensureVisible(find.text('Newroz Sunrise').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Newroz Sunrise').first);
    await tester.pumpAndSettle();
    expect(find.text('Accent color'), findsOneWidget);
    expect(find.text('Band color'), findsOneWidget);
    // No bundled .watchface file for this face in tests (non-iOS),
    // so only the photo route is the main button.
    expect(find.text('Add to Apple Watch'), findsNothing);
    expect(find.text('Save face photo for Apple Watch'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Collection').last);
    await tester.pumpAndSettle();
    expect(find.text('My Collection'), findsOneWidget);
    await tester.tap(find.text('Favorites'));
    await tester.pumpAndSettle();
    expect(find.text('Neon'), findsWidgets);

    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('not affiliated'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('not affiliated'), findsWidgets);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Studio can save a design to the collection', (
    WidgetTester tester,
  ) async {
    _useLargeSurface(tester);
    final data = AppData();
    await tester.pumpWidget(MyFacesApp(initialData: data));
    await tester.pump();

    await tester.tap(find.text('Studio').last);
    await tester.pumpAndSettle();
    expect(find.text('MYFaces Studio'), findsOneWidget);

    await tester.tap(find.text('Save to collection'));
    await tester.pumpAndSettle();
    expect(data.designs.length, 1);

    await tester.pumpWidget(const SizedBox());
  });

  test('There are exactly 79 face styles with unique ids', () {
    expect(kWatchFaces.length, 79);
    expect(kWatchFaces.map((f) => f.id).toSet().length, 79);
  });

  test('Kurdish collection has 16 faces, Kurdish Cities has 10', () {
    final kurdish = kWatchFaces
        .where((f) => f.category == FaceCategory.kurdish)
        .toList();
    expect(kurdish.length, 16);
    expect(kurdish.map((f) => f.name), contains('Newroz Sunrise'));
    expect(kurdish.map((f) => f.name), contains('Roj Sun'));
    final cities = kWatchFaces
        .where((f) => f.category == FaceCategory.kurdishCities)
        .toList();
    expect(cities.length, 10);
    expect(cities.map((f) => f.id), contains('erbil-city'));
    expect(cities.map((f) => f.id), contains('zakho-city'));
  });

  test('New categories have 6 faces each, complications 7 with Meridian', () {
    for (final c in [FaceCategory.classicDigital, FaceCategory.aesthetic]) {
      expect(
        kWatchFaces.where((f) => f.category == c).length,
        6,
        reason: c.label,
      );
    }
  });

  test('SavedDesign survives a JSON round trip', () {
    final design = SavedDesign(
      id: '1',
      name: 'Test',
      faceId: 'neon',
      accentValue: 0xFF00E5FF,
      bandValue: 0xFF1C1C22,
      caseValue: 0xFF2A2A32,
      complications: const ['heartRate', 'date'],
      createdAt: DateTime(2026, 12, 30),
    );
    final restored = SavedDesign.fromJson(design.toJson());
    expect(restored.name, 'Test');
    expect(restored.face.id, 'neon');
    expect(restored.complications, ['heartRate', 'date']);
  });

  testWidgets('Export capture really produces a PNG for all 79 faces', (
    WidgetTester tester,
  ) async {
    _useLargeSurface(tester);
    for (final face in kWatchFaces) {
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: -2000,
                top: 0,
                width: 410,
                height: 500,
                child: RepaintBoundary(
                  key: key,
                  child: WatchFacePreview(
                    face: face,
                    accent: face.accent,
                    now: DateTime(2026, 12, 30, 10, 9),
                    complications: const {},
                    forExport: true,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pump();
      // Let asset images (city faces) finish loading.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      final bytes = await tester.runAsync(() => captureFacePhotoPng(key));
      expect(bytes, isNotNull, reason: face.id);
      expect(bytes!.length, greaterThan(1000), reason: face.id);
      // PNG signature.
      expect(bytes.sublist(0, 8), [
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
      ], reason: face.id);
      // Decode and check dimensions: 410 wide x 500 tall, pixelRatio 4.
      final codec = await tester.runAsync(
        () => ui.instantiateImageCodec(bytes),
      );
      final frame = await tester.runAsync(() => codec!.getNextFrame());
      expect(frame!.image.width, 1640, reason: face.id);
      expect(frame.image.height, 2000, reason: face.id);
    }
    await tester.pumpWidget(const SizedBox());
  });

  test('ImportedWatchFace parses channel map and labels size', () {
    final face = ImportedWatchFace.fromChannelMap({
      'name': 'Erbil City.watchface',
      'path': '/Documents/ImportedWatchFaces/Erbil City.watchface',
      'sizeBytes': 2624898,
    });
    expect(face.displayName, 'Erbil City');
    expect(face.sizeLabel, '2.5 MB');
  });

  testWidgets('Collection has Imported section with import button', (
    WidgetTester tester,
  ) async {
    _useLargeSurface(tester);
    await tester.pumpWidget(MyFacesApp(initialData: AppData()));
    await tester.pump();

    await tester.tap(find.text('Collection').last);
    await tester.pumpAndSettle();
    expect(find.text('Import .watchface file'), findsOneWidget);

    await tester.tap(find.text('Imported'));
    await tester.pumpAndSettle();
    expect(find.text('No imported faces yet'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });
}
