import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final initialData = await AppData.load();
  runApp(MyFacesApp(initialData: initialData));
}

/// Whether times are shown in 24-hour format. Kept in sync by the app
/// state and read by [formatTime]; the 1-second clock rebuilds the UI.
bool appUse24HourClock = true;

/// Persisted app data (favorites, saved designs, settings, onboarding).
/// Stored locally with shared_preferences; nothing leaves the device.
class AppData {
  AppData({
    this.themeMode = ThemeMode.dark,
    this.seedColor = const Color(0xFF7C4DFF),
    this.use24HourClock = true,
    this.onboardingSeen = true,
    Set<String>? favorites,
    List<SavedDesign>? designs,
  }) : favorites = favorites ?? {'neon', 'sport-rings', 'moon-phase'},
       designs = designs ?? [];

  ThemeMode themeMode;
  Color seedColor;
  bool use24HourClock;
  bool onboardingSeen;
  Set<String> favorites;
  List<SavedDesign> designs;

  static Future<AppData> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final themeName = prefs.getString('themeMode');
      final seedValue = prefs.getInt('seedColor');
      final favorites = prefs.getStringList('favorites');
      final designsJson = prefs.getString('designs');
      return AppData(
        themeMode: ThemeMode.values.firstWhere(
          (m) => m.name == themeName,
          orElse: () => ThemeMode.dark,
        ),
        seedColor: seedValue == null
            ? const Color(0xFF7C4DFF)
            : Color(seedValue),
        use24HourClock: prefs.getBool('use24HourClock') ?? true,
        onboardingSeen: prefs.getBool('onboardingSeen') ?? false,
        favorites: favorites?.toSet(),
        designs: designsJson == null
            ? null
            : (jsonDecode(designsJson) as List<dynamic>)
                  .map((e) => SavedDesign.fromJson(e as Map<String, dynamic>))
                  .toList(),
      );
    } catch (_) {
      // Persistence unavailable (e.g. some test environments): run in-memory.
      return AppData(onboardingSeen: false);
    }
  }

  Future<void> save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('themeMode', themeMode.name);
      await prefs.setInt('seedColor', seedColor.toARGB32());
      await prefs.setBool('use24HourClock', use24HourClock);
      await prefs.setBool('onboardingSeen', onboardingSeen);
      await prefs.setStringList('favorites', favorites.toList());
      await prefs.setString(
        'designs',
        jsonEncode(designs.map((d) => d.toJson()).toList()),
      );
    } catch (_) {
      // Ignore: in-memory state still works for this session.
    }
  }
}

/// A customized design saved by the user in My Collection.
class SavedDesign {
  SavedDesign({
    required this.id,
    required this.name,
    required this.faceId,
    required this.accentValue,
    required this.bandValue,
    required this.caseValue,
    required this.complications,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String faceId;
  final int accentValue;
  final int bandValue;
  final int caseValue;
  final List<String> complications;
  final DateTime createdAt;

  WatchFaceStyle get face => kWatchFaces.firstWhere(
    (f) => f.id == faceId,
    orElse: () => kWatchFaces.first,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'faceId': faceId,
    'accentValue': accentValue,
    'bandValue': bandValue,
    'caseValue': caseValue,
    'complications': complications,
    'createdAt': createdAt.toIso8601String(),
  };

  factory SavedDesign.fromJson(Map<String, dynamic> json) => SavedDesign(
    id: json['id'] as String,
    name: json['name'] as String,
    faceId: json['faceId'] as String,
    accentValue: json['accentValue'] as int,
    bandValue: json['bandValue'] as int,
    caseValue: json['caseValue'] as int,
    complications: (json['complications'] as List<dynamic>).cast<String>(),
    createdAt: DateTime.parse(json['createdAt'] as String),
  );
}

/// A `.watchface` file the user imported into the app.
///
/// The file itself is saved by the native iOS side in the app's
/// Documents/ImportedWatchFaces folder (see WatchFaceChannel.swift),
/// so imported faces survive app restarts. [path] is that saved
/// file's absolute path, handed back to ClockKit on Add to Watch.
class ImportedWatchFace {
  const ImportedWatchFace({
    required this.name,
    required this.path,
    required this.sizeBytes,
  });

  final String name;
  final String path;
  final int sizeBytes;

  factory ImportedWatchFace.fromChannelMap(Map<dynamic, dynamic> map) {
    return ImportedWatchFace(
      name: (map['name'] as String?) ?? 'Imported face',
      path: (map['path'] as String?) ?? '',
      sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
    );
  }

  String get displayName => name.toLowerCase().endsWith('.watchface')
      ? name.substring(0, name.length - '.watchface'.length)
      : name;

  String get sizeLabel {
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

// ---------------------------------------------------------------------------
// App
// ---------------------------------------------------------------------------

class MyFacesApp extends StatefulWidget {
  const MyFacesApp({super.key, this.initialData});

  final AppData? initialData;

  @override
  State<MyFacesApp> createState() => _MyFacesAppState();
}

class _MyFacesAppState extends State<MyFacesApp> {
  late final AppData _data = widget.initialData ?? AppData();

  ThemeMode get _themeMode => _data.themeMode;

  void _update(void Function() change) {
    setState(change);
    appUse24HourClock = _data.use24HourClock;
    _data.save();
  }

  ThemeData _theme(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: _data.seedColor,
      brightness: brightness,
    );
    return ThemeData(
      fontFamilyFallback: const ['NotoSansArabic'],
      colorScheme: scheme,
      scaffoldBackgroundColor: brightness == Brightness.dark
          ? const Color(0xFF0B0B10)
          : scheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: brightness == Brightness.dark
            ? const Color(0xFF0B0B10)
            : scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 21,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.55),
          ),
        ),
        margin: EdgeInsets.zero,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: brightness == Brightness.dark
            ? const Color(0xFF121218)
            : scheme.surfaceContainer,
        indicatorColor: scheme.primaryContainer,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    appUse24HourClock = _data.use24HourClock;
    return MaterialApp(
      title: 'MYFaces',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      home: _data.onboardingSeen
          ? AppShell(
              data: _data,
              onDataChanged: () => _update(() {}),
              onThemeModeChanged: (mode) =>
                  _update(() => _data.themeMode = mode),
            )
          : OnboardingPage(
              onDone: () => _update(() => _data.onboardingSeen = true),
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// Data
// ---------------------------------------------------------------------------

enum FaceCategory {
  kurdish('Kurdish'),
  kurdishCities('Kurdish Cities'),
  classic('Classic'),
  nature('Nature'),
  modern('Modern'),
  colorful('Colorful'),
  classicDigital('Classic Digital'),
  aesthetic('Aesthetic'),
  complications('Complications');

  const FaceCategory(this.label);
  final String label;
}

enum FaceKind {
  minimal,
  neon,
  sportRings,
  gradient,
  analog,
  boldDigital,
  chronograph,
  solar,
  earth,
  liquidMetal,
  pixelRetro,
  california,
  modular,
  worldTime,
  kaleidoscope,
  stripes,
  typography,
  moonPhase,
  newrozSunrise,
  rojSun,
  zagrosMountains,
  erbilCitadel,
  hawraman,
  sulaymaniyahPeaks,
  duhok,
  kilimPattern,
  nergizFlowers,
  hinar,
  halgurdSnow,
  silavTypography,
  kurdishNumerals,
  temboor,
  kurdishChai,
  goldenWheat,
  aurora,
  galaxy,
  oceanDeep,
  desertDunes,
  forest,
  sakura,
  autumnLeaves,
  winterSnow,
  sunset,
  marble,
  carbonFiber,
  goldLuxury,
  circuitTech,
  aviator,
  diver,
  bauhaus,
  erbilCity,
  sulaymaniyahCity,
  duhokCity,
  zakhoCity,
  amediCity,
  akreCity,
  rawandizCity,
  korekCity,
  kirkukCity,
  halabjaCity,
}

class WatchFaceStyle {
  const WatchFaceStyle({
    required this.id,
    required this.name,
    required this.category,
    required this.kind,
    required this.description,
    required this.accent,
    required this.background,
    this.darkText = false,
    this.popularity = 50,
    this.imageAsset,
    this.cityLabel,
  });

  final String id;
  final String name;
  final FaceCategory category;
  final FaceKind kind;
  final String description;
  final Color accent;
  final Color background;
  final bool darkText;

  /// 0-100 score used for Trending / Popular sorting.
  final int popularity;

  /// Photorealistic artwork background (Kurdish Cities), if any.
  final String? imageAsset;

  /// City name label shown over artwork, English + Sorani.
  final String? cityLabel;

  List<Color> get palette => [
    accent,
    const Color(0xFF7C4DFF),
    const Color(0xFF00B0FF),
    const Color(0xFF00E5A0),
    const Color(0xFFFFC400),
    const Color(0xFFFF5252),
    const Color(0xFFFF6EC7),
    const Color(0xFFFFFFFF),
  ];
}

/// The 78 original face styles, including the 16-face Kurdish
/// collection and 10 illustrated Kurdish Cities faces. All artwork is drawn in Flutter code; no Apple
/// artwork or trademarks are used.
const List<WatchFaceStyle> kWatchFaces = [
  WatchFaceStyle(
    id: 'minimal',
    name: 'Minimal',
    category: FaceCategory.classic,
    kind: FaceKind.minimal,
    popularity: 82,
    description: 'Clean ticks, lots of black space, nothing you do not need.',
    accent: Color(0xFFFFFFFF),
    background: Color(0xFF000000),
  ),
  WatchFaceStyle(
    id: 'neon',
    name: 'Neon',
    category: FaceCategory.modern,
    kind: FaceKind.neon,
    popularity: 96,
    description: 'Electric glow rings on deep black for a night-out look.',
    accent: Color(0xFF00E5FF),
    background: Color(0xFF050510),
  ),
  WatchFaceStyle(
    id: 'sport-rings',
    name: 'Sport Rings',
    category: FaceCategory.modern,
    kind: FaceKind.sportRings,
    popularity: 98,
    description: 'Three bold activity-style rings that fill as the day goes.',
    accent: Color(0xFFFF2D55),
    background: Color(0xFF000000),
  ),
  WatchFaceStyle(
    id: 'gradient',
    name: 'Gradient',
    category: FaceCategory.colorful,
    kind: FaceKind.gradient,
    popularity: 88,
    description: 'A smooth violet-to-cyan wash with soft floating orbs.',
    accent: Color(0xFF8E5BFF),
    background: Color(0xFF1B1040),
  ),
  WatchFaceStyle(
    id: 'analog',
    name: 'Analog',
    category: FaceCategory.classic,
    kind: FaceKind.analog,
    popularity: 90,
    description:
        'A timeless dial with real moving hour, minute and second hands.',
    accent: Color(0xFFFF9500),
    background: Color(0xFF101014),
  ),
  WatchFaceStyle(
    id: 'bold-digital',
    name: 'Bold Digital',
    category: FaceCategory.modern,
    kind: FaceKind.boldDigital,
    popularity: 85,
    description: 'Huge stacked digits you can read from across the room.',
    accent: Color(0xFFFFCC00),
    background: Color(0xFF0A0A0A),
  ),
  WatchFaceStyle(
    id: 'chronograph',
    name: 'Chronograph',
    category: FaceCategory.classic,
    kind: FaceKind.chronograph,
    popularity: 78,
    description: 'Racing-inspired sub-dials and a fine minute track.',
    accent: Color(0xFFFF3B30),
    background: Color(0xFF14161A),
  ),
  WatchFaceStyle(
    id: 'solar',
    name: 'Solar',
    category: FaceCategory.nature,
    kind: FaceKind.solar,
    popularity: 74,
    description: 'The sun travels an arc from sunrise gold to dusk purple.',
    accent: Color(0xFFFFB300),
    background: Color(0xFF1A2340),
  ),
  WatchFaceStyle(
    id: 'earth',
    name: 'Earth',
    category: FaceCategory.nature,
    kind: FaceKind.earth,
    popularity: 80,
    description: 'A little blue planet with green continents and clouds.',
    accent: Color(0xFF4FC3F7),
    background: Color(0xFF020617),
  ),
  WatchFaceStyle(
    id: 'liquid-metal',
    name: 'Liquid Metal',
    category: FaceCategory.modern,
    kind: FaceKind.liquidMetal,
    popularity: 72,
    description: 'Chrome blobs that look poured, polished and alive.',
    accent: Color(0xFFB0BEC5),
    background: Color(0xFF263238),
  ),
  WatchFaceStyle(
    id: 'pixel-retro',
    name: 'Pixel Retro',
    category: FaceCategory.colorful,
    kind: FaceKind.pixelRetro,
    popularity: 68,
    description: 'Chunky arcade pixels in a cheerful 8-bit palette.',
    accent: Color(0xFF69F0AE),
    background: Color(0xFF12002E),
  ),
  WatchFaceStyle(
    id: 'california',
    name: 'California',
    category: FaceCategory.classic,
    kind: FaceKind.california,
    popularity: 76,
    description: 'Warm cream dial mixing Roman and Arabic hour markers.',
    accent: Color(0xFFB7791F),
    background: Color(0xFFF6EEDD),
    darkText: true,
  ),
  WatchFaceStyle(
    id: 'modular',
    name: 'Modular',
    category: FaceCategory.modern,
    kind: FaceKind.modular,
    popularity: 84,
    description: 'A tidy grid of information blocks, data first.',
    accent: Color(0xFF64D2FF),
    background: Color(0xFF000000),
  ),
  WatchFaceStyle(
    id: 'meridian',
    name: 'Meridian Kurdistan',
    category: FaceCategory.complications,
    kind: FaceKind.modular,
    popularity: 99,
    description: 'Four sub-dials: steps, heart rate, battery and weather from the MYFaces watch app.',
    accent: Color(0xFFFF453A),
    background: Color(0xFF000000),
  ),
  WatchFaceStyle(
    id: 'world-time',
    name: 'World Time',
    category: FaceCategory.classic,
    kind: FaceKind.worldTime,
    popularity: 70,
    description: 'Concentric rings marking cities around the globe.',
    accent: Color(0xFF30D158),
    background: Color(0xFF06121F),
  ),
  WatchFaceStyle(
    id: 'kaleidoscope',
    name: 'Kaleidoscope',
    category: FaceCategory.colorful,
    kind: FaceKind.kaleidoscope,
    popularity: 66,
    description: 'Mirrored petals of color that shift with the seconds.',
    accent: Color(0xFFFF6EC7),
    background: Color(0xFF160A2E),
  ),
  WatchFaceStyle(
    id: 'stripes',
    name: 'Stripes',
    category: FaceCategory.colorful,
    kind: FaceKind.stripes,
    popularity: 71,
    description: 'Confident diagonal bands in a sunset palette.',
    accent: Color(0xFFFF7A59),
    background: Color(0xFF20102E),
  ),
  WatchFaceStyle(
    id: 'typography',
    name: 'Typography',
    category: FaceCategory.modern,
    kind: FaceKind.typography,
    popularity: 79,
    description: 'The time as a poster: giant letters, zero decoration.',
    accent: Color(0xFFFFE600),
    background: Color(0xFF111111),
  ),
  WatchFaceStyle(
    id: 'moon-phase',
    name: 'Moon Phase',
    category: FaceCategory.nature,
    kind: FaceKind.moonPhase,
    popularity: 92,
    description: 'Stars, a glowing moon and a calm midnight sky.',
    accent: Color(0xFFFFE9A8),
    background: Color(0xFF050A24),
  ),
  WatchFaceStyle(
    id: 'newroz-sunrise',
    name: 'Newroz Sunrise',
    category: FaceCategory.kurdish,
    kind: FaceKind.newrozSunrise,
    popularity: 99,
    description:
        'Spring sunrise over the mountains — Newroz Pîroz, a new year begins.',
    accent: Color(0xFFFFB300),
    background: Color(0xFF2B1055),
  ),
  WatchFaceStyle(
    id: 'roj-sun',
    name: 'Roj Sun',
    category: FaceCategory.kurdish,
    kind: FaceKind.rojSun,
    popularity: 98,
    description:
        'Roj, the golden sun with twenty-one rays over red, white and green.',
    accent: Color(0xFFFFC400),
    background: Color(0xFF0B3D2E),
  ),
  WatchFaceStyle(
    id: 'zagros-mountains',
    name: 'Zagros Mountains',
    category: FaceCategory.kurdish,
    kind: FaceKind.zagrosMountains,
    popularity: 95,
    description: 'Layered Zagros ridges fading into a violet evening sky.',
    accent: Color(0xFFFF8A65),
    background: Color(0xFF1A2340),
  ),
  WatchFaceStyle(
    id: 'erbil-citadel',
    name: 'Erbil Citadel',
    category: FaceCategory.kurdish,
    kind: FaceKind.erbilCitadel,
    popularity: 97,
    description: 'The ancient citadel on its mound, windows glowing at dusk.',
    accent: Color(0xFFFFB74D),
    background: Color(0xFF2A1538),
  ),
  WatchFaceStyle(
    id: 'hawraman',
    name: 'Hawraman',
    category: FaceCategory.kurdish,
    kind: FaceKind.hawraman,
    popularity: 93,
    description: 'Terraced mountain village steps carved into green slopes.',
    accent: Color(0xFFAED581),
    background: Color(0xFF123524),
  ),
  WatchFaceStyle(
    id: 'sulaymaniyah-peaks',
    name: 'Sulaymaniyah Peaks',
    category: FaceCategory.kurdish,
    kind: FaceKind.sulaymaniyahPeaks,
    popularity: 94,
    description: 'Suli peaks above the city lights, snow on the highest ridge.',
    accent: Color(0xFF90CAF9),
    background: Color(0xFF101A3A),
  ),
  WatchFaceStyle(
    id: 'duhok',
    name: 'Duhok',
    category: FaceCategory.kurdish,
    kind: FaceKind.duhok,
    popularity: 91,
    description: 'Mountains mirrored in calm water under a clear sky.',
    accent: Color(0xFF4FC3F7),
    background: Color(0xFF0A2A4A),
  ),
  WatchFaceStyle(
    id: 'kilim-pattern',
    name: 'Kilim Pattern',
    category: FaceCategory.kurdish,
    kind: FaceKind.kilimPattern,
    popularity: 92,
    description: 'Geometric diamonds from Kurdish woven kilim textiles.',
    accent: Color(0xFFEF5350),
    background: Color(0xFF3E2723),
  ),
  WatchFaceStyle(
    id: 'nergiz-flowers',
    name: 'Nergiz Flowers',
    category: FaceCategory.kurdish,
    kind: FaceKind.nergizFlowers,
    popularity: 90,
    description: 'White and gold nergiz blooms, the flower of spring.',
    accent: Color(0xFFFFF59D),
    background: Color(0xFF14301F),
  ),
  WatchFaceStyle(
    id: 'hinar',
    name: 'Hinar',
    category: FaceCategory.kurdish,
    kind: FaceKind.hinar,
    popularity: 89,
    description: 'Hinar, the pomegranate — ruby seeds and green leaves.',
    accent: Color(0xFFFF5252),
    background: Color(0xFF330A14),
  ),
  WatchFaceStyle(
    id: 'halgurd-snow',
    name: 'Halgurd Snow',
    category: FaceCategory.kurdish,
    kind: FaceKind.halgurdSnow,
    popularity: 88,
    description: 'The snowy crown of Halgurd under a pale winter sun.',
    accent: Color(0xFFE1F5FE),
    background: Color(0xFF274156),
  ),
  WatchFaceStyle(
    id: 'silav-typography',
    name: 'Silav Typography',
    category: FaceCategory.kurdish,
    kind: FaceKind.silavTypography,
    popularity: 96,
    description: 'Silav — a warm Kurdish hello in bold type.',
    accent: Color(0xFFC62828),
    background: Color(0xFFFFF8E1),
    darkText: true,
  ),
  WatchFaceStyle(
    id: 'kurdish-numerals',
    name: 'Kurdish Numerals',
    category: FaceCategory.kurdish,
    kind: FaceKind.kurdishNumerals,
    popularity: 87,
    description: 'A classic dial with Eastern Arabic numerals, ١٢٣.',
    accent: Color(0xFFFFC400),
    background: Color(0xFF101820),
  ),
  WatchFaceStyle(
    id: 'temboor',
    name: 'Temboor',
    category: FaceCategory.kurdish,
    kind: FaceKind.temboor,
    popularity: 86,
    description: 'The temboor, its long neck carrying mountain melodies.',
    accent: Color(0xFFFFCC80),
    background: Color(0xFF2E1A0F),
  ),
  WatchFaceStyle(
    id: 'kurdish-chai',
    name: 'Kurdish Chai',
    category: FaceCategory.kurdish,
    kind: FaceKind.kurdishChai,
    popularity: 85,
    description: 'A glass of amber chai — hospitality, Kurdish style.',
    accent: Color(0xFFFFB74D),
    background: Color(0xFF07332F),
  ),
  WatchFaceStyle(
    id: 'golden-wheat',
    name: 'Golden Wheat',
    category: FaceCategory.kurdish,
    kind: FaceKind.goldenWheat,
    popularity: 90,
    description: 'Golden wheat plains glowing at sunset.',
    accent: Color(0xFFFFD54F),
    background: Color(0xFF3A1C07),
  ),
  WatchFaceStyle(
    id: 'aurora',
    name: 'Aurora',
    category: FaceCategory.nature,
    kind: FaceKind.aurora,
    popularity: 93,
    description: 'Green and violet northern lights rippling over dark peaks.',
    accent: Color(0xFF69F0AE),
    background: Color(0xFF04121F),
  ),
  WatchFaceStyle(
    id: 'galaxy',
    name: 'Galaxy',
    category: FaceCategory.nature,
    kind: FaceKind.galaxy,
    popularity: 91,
    description: 'A spiral galaxy turning slowly in a sea of stars.',
    accent: Color(0xFFB388FF),
    background: Color(0xFF050510),
  ),
  WatchFaceStyle(
    id: 'ocean-deep',
    name: 'Ocean Deep',
    category: FaceCategory.nature,
    kind: FaceKind.oceanDeep,
    popularity: 84,
    description: 'Sunlight rays and rising bubbles in deep blue water.',
    accent: Color(0xFF4FC3F7),
    background: Color(0xFF012A4A),
  ),
  WatchFaceStyle(
    id: 'desert-dunes',
    name: 'Desert Dunes',
    category: FaceCategory.nature,
    kind: FaceKind.desertDunes,
    popularity: 80,
    description: 'Wind-sculpted dunes under a high desert sun.',
    accent: Color(0xFFFFCC80),
    background: Color(0xFF4A2C0A),
  ),
  WatchFaceStyle(
    id: 'forest',
    name: 'Forest',
    category: FaceCategory.nature,
    kind: FaceKind.forest,
    popularity: 83,
    description: 'Pine silhouettes and a quiet moon over the treeline.',
    accent: Color(0xFF81C784),
    background: Color(0xFF0A2018),
  ),
  WatchFaceStyle(
    id: 'sakura',
    name: 'Sakura',
    category: FaceCategory.nature,
    kind: FaceKind.sakura,
    popularity: 89,
    description: 'Cherry blossoms drifting on a soft pink breeze.',
    accent: Color(0xFFF8BBD0),
    background: Color(0xFF4A1030),
  ),
  WatchFaceStyle(
    id: 'autumn-leaves',
    name: 'Autumn Leaves',
    category: FaceCategory.nature,
    kind: FaceKind.autumnLeaves,
    popularity: 78,
    description: 'Amber and rust leaves tumbling through crisp air.',
    accent: Color(0xFFFFAB91),
    background: Color(0xFF331407),
  ),
  WatchFaceStyle(
    id: 'winter-snow',
    name: 'Winter Snow',
    category: FaceCategory.nature,
    kind: FaceKind.winterSnow,
    popularity: 82,
    description: 'Fresh snow, falling flakes and one brave pine.',
    accent: Color(0xFFE1F5FE),
    background: Color(0xFF35506B),
  ),
  WatchFaceStyle(
    id: 'sunset',
    name: 'Sunset',
    category: FaceCategory.nature,
    kind: FaceKind.sunset,
    popularity: 88,
    description: 'A huge sun sinking into a calm, striped sea.',
    accent: Color(0xFFFF8A65),
    background: Color(0xFF2B1055),
  ),
  WatchFaceStyle(
    id: 'marble',
    name: 'Marble',
    category: FaceCategory.classic,
    kind: FaceKind.marble,
    popularity: 76,
    description: 'Polished white marble with grey and gold veins.',
    accent: Color(0xFFB7791F),
    background: Color(0xFFF5F2EC),
    darkText: true,
  ),
  WatchFaceStyle(
    id: 'carbon-fiber',
    name: 'Carbon Fiber',
    category: FaceCategory.modern,
    kind: FaceKind.carbonFiber,
    popularity: 81,
    description: 'Woven carbon texture with a technical accent ring.',
    accent: Color(0xFF00E5FF),
    background: Color(0xFF0B0D10),
  ),
  WatchFaceStyle(
    id: 'gold-luxury',
    name: 'Gold Luxury',
    category: FaceCategory.classic,
    kind: FaceKind.goldLuxury,
    popularity: 85,
    description: 'Black and gold, fine ticks and quiet luxury.',
    accent: Color(0xFFFFD700),
    background: Color(0xFF0A0A0A),
  ),
  WatchFaceStyle(
    id: 'circuit-tech',
    name: 'Circuit Tech',
    category: FaceCategory.modern,
    kind: FaceKind.circuitTech,
    popularity: 79,
    description: 'Glowing circuit traces and nodes on dark navy.',
    accent: Color(0xFF00E5A0),
    background: Color(0xFF04121F),
  ),
  WatchFaceStyle(
    id: 'aviator',
    name: 'Aviator',
    category: FaceCategory.classic,
    kind: FaceKind.aviator,
    popularity: 84,
    description: 'Pilot-watch dial with a bold triangle marker.',
    accent: Color(0xFFFFCC00),
    background: Color(0xFF11161C),
  ),
  WatchFaceStyle(
    id: 'diver',
    name: 'Diver',
    category: FaceCategory.modern,
    kind: FaceKind.diver,
    popularity: 83,
    description: 'Deep-blue dive dial with a chunky minute track.',
    accent: Color(0xFF4FC3F7),
    background: Color(0xFF06283D),
  ),
  WatchFaceStyle(
    id: 'bauhaus',
    name: 'Bauhaus',
    category: FaceCategory.colorful,
    kind: FaceKind.bauhaus,
    popularity: 77,
    description: 'Primary shapes and honest geometry, Bauhaus style.',
    accent: Color(0xFFE53935),
    background: Color(0xFFF6EEDD),
    darkText: true,
  ),
  WatchFaceStyle(
    id: 'erbil-city',
    name: 'Erbil — Hewlêr',
    category: FaceCategory.kurdishCities,
    kind: FaceKind.erbilCity,
    popularity: 99,
    description:
        'The Citadel on its mound with the Choli Minaret — symbol of Hewlêr.',
    accent: Color(0xFFFFB74D),
    background: Color(0xFF2A1538),
    imageAsset: 'assets/city/erbil-citadel.webp',
    cityLabel: 'ERBIL · Hewlêr · هەولێر',
  ),
  WatchFaceStyle(
    id: 'sulaymaniyah-city',
    name: 'Sulaymaniyah — Silêmanî',
    category: FaceCategory.kurdishCities,
    kind: FaceKind.sulaymaniyahCity,
    popularity: 98,
    description: 'Azmar and Goyzha mountains watching over Suli city lights.',
    accent: Color(0xFF90CAF9),
    background: Color(0xFF101A3A),
    imageAsset: 'assets/city/sulaymaniyah-goyzha.webp',
    cityLabel: 'SULAYMANIYAH · Silêmanî · سلێمانی',
  ),
  WatchFaceStyle(
    id: 'duhok-city',
    name: 'Duhok City',
    category: FaceCategory.kurdishCities,
    kind: FaceKind.duhokCity,
    popularity: 95,
    description: 'The dam lake held between the green mountains of Duhok.',
    accent: Color(0xFF4FC3F7),
    background: Color(0xFF0A2A4A),
    imageAsset: 'assets/city/duhok-dam-lake.webp',
    cityLabel: 'DUHOK · دهۆک',
  ),
  WatchFaceStyle(
    id: 'zakho-city',
    name: 'Zakho — Delal Bridge',
    category: FaceCategory.kurdishCities,
    kind: FaceKind.zakhoCity,
    popularity: 97,
    description: 'The great stone Delal Bridge arching over the Khabur river.',
    accent: Color(0xFFFFCC80),
    background: Color(0xFF123524),
    imageAsset: 'assets/city/zakho-delal-bridge.webp',
    cityLabel: 'ZAKHO · Delal Bridge · زاخۆ',
  ),
  WatchFaceStyle(
    id: 'amedi-city',
    name: 'Amedi — Amêdî',
    category: FaceCategory.kurdishCities,
    kind: FaceKind.amediCity,
    popularity: 94,
    description:
        'The cliff-top plateau town, its gate and minaret above the valley.',
    accent: Color(0xFFFFAB91),
    background: Color(0xFF2E1A2E),
    imageAsset: 'assets/city/amedi-cliff-town.webp',
    cityLabel: 'AMEDI · Amêdî · ئامێدی',
  ),
  WatchFaceStyle(
    id: 'akre-city',
    name: 'Akre — Newroz Fire',
    category: FaceCategory.kurdishCities,
    kind: FaceKind.akreCity,
    popularity: 96,
    description: 'Old town on the slope, Newroz torches climbing the cliff.',
    accent: Color(0xFFFF8A65),
    background: Color(0xFF1E1033),
    imageAsset: 'assets/city/akre-newroz-fire.webp',
    cityLabel: 'AKRE · Newroz Fire · ئاکرێ',
  ),
  WatchFaceStyle(
    id: 'rawandiz-city',
    name: 'Rawandiz Canyon',
    category: FaceCategory.kurdishCities,
    kind: FaceKind.rawandizCity,
    popularity: 93,
    description: 'Gali Ali Beg waterfall pouring through the Rawandiz canyon.',
    accent: Color(0xFF81D4FA),
    background: Color(0xFF0D2B3E),
    imageAsset: 'assets/city/rawandiz-waterfall.webp',
    cityLabel: 'RAWANDIZ · Gali Ali Beg · ڕەواندز',
  ),
  WatchFaceStyle(
    id: 'korek-city',
    name: 'Korek Teleferic',
    category: FaceCategory.kurdishCities,
    kind: FaceKind.korekCity,
    popularity: 92,
    description: 'The cable car climbing snowy Mount Korek.',
    accent: Color(0xFFE1F5FE),
    background: Color(0xFF274156),
    imageAsset: 'assets/city/korek-cable-car.webp',
    cityLabel: 'KOREK · Teleferic · کۆڕەک',
  ),
  WatchFaceStyle(
    id: 'kirkuk-city',
    name: 'Kirkuk — Baba Gurgur',
    category: FaceCategory.kurdishCities,
    kind: FaceKind.kirkukCity,
    popularity: 91,
    description: 'Citadel mound and the eternal Baba Gurgur flame.',
    accent: Color(0xFFFFB300),
    background: Color(0xFF2B1408),
    imageAsset: 'assets/city/kirkuk-citadel.webp',
    cityLabel: 'KIRKUK · Baba Gurgur · کەرکووک',
  ),
  WatchFaceStyle(
    id: 'halabja-city',
    name: 'Halabja — Ahmad Awa',
    category: FaceCategory.kurdishCities,
    kind: FaceKind.halabjaCity,
    popularity: 90,
    description: 'Ahmad Awa waterfall and pomegranate orchards of Halabja.',
    accent: Color(0xFFA5D6A7),
    background: Color(0xFF0E2E1F),
    imageAsset: 'assets/city/halabja-ahmad-awa.webp',
    cityLabel: 'HALABJA · Ahmad Awa · هەڵەبجە',
  ),
  WatchFaceStyle(
    id: 'classic-hewler-lcd',
    name: 'Hewlêr LCD',
    category: FaceCategory.classicDigital,
    kind: FaceKind.boldDigital,
    popularity: 95,
    description: 'Retro LCD panel under Hewlêr mountains, original artwork.',
    accent: Color(0xFF40C4FF),
    background: Color(0xFF0A121E),
    imageAsset: 'assets/generated/classic-hewler-lcd.png',
  ),
  WatchFaceStyle(
    id: 'classic-zagros-lcd',
    name: 'Zagros LCD',
    category: FaceCategory.classicDigital,
    kind: FaceKind.boldDigital,
    popularity: 95,
    description:
        'Classic digital panel with Zagros ridges and Kurdistan label.',
    accent: Color(0xFFFFC107),
    background: Color(0xFF0E1A12),
    imageAsset: 'assets/generated/classic-zagros-lcd.png',
  ),
  WatchFaceStyle(
    id: 'classic-kilim-digital',
    name: 'Kilim Digital',
    category: FaceCategory.classicDigital,
    kind: FaceKind.boldDigital,
    popularity: 95,
    description: 'Retro digital style with Kurdish kilim diamonds.',
    accent: Color(0xFFEF5350),
    background: Color(0xFF2A1018),
    imageAsset: 'assets/generated/classic-kilim-digital.png',
  ),
  WatchFaceStyle(
    id: 'classic-newroz-digital',
    name: 'Newroz Digital',
    category: FaceCategory.classicDigital,
    kind: FaceKind.boldDigital,
    popularity: 95,
    description: 'Newroz sun over a classic LCD panel.',
    accent: Color(0xFFFF8A00),
    background: Color(0xFF24102E),
    imageAsset: 'assets/generated/classic-newroz-digital.png',
  ),
  WatchFaceStyle(
    id: 'classic-suli-lcd',
    name: 'Silêmanî LCD',
    category: FaceCategory.classicDigital,
    kind: FaceKind.boldDigital,
    popularity: 95,
    description: 'Blue classic digital panel for Silêmanî.',
    accent: Color(0xFF90CAF9),
    background: Color(0xFF0A1830),
    imageAsset: 'assets/generated/classic-suli-lcd.png',
  ),
  WatchFaceStyle(
    id: 'classic-roj-digital',
    name: 'Roj Digital',
    category: FaceCategory.classicDigital,
    kind: FaceKind.boldDigital,
    popularity: 95,
    description: 'Golden Roj sun, green classic digital style.',
    accent: Color(0xFFFFC400),
    background: Color(0xFF0A2E22),
    imageAsset: 'assets/generated/classic-roj-digital.png',
  ),
  WatchFaceStyle(
    id: 'aesthetic-nergiz',
    name: 'Nergiz Aesthetic',
    category: FaceCategory.aesthetic,
    kind: FaceKind.nergizFlowers,
    popularity: 95,
    description: 'Cream aesthetic face with white-gold nergiz flowers.',
    accent: Color(0xFFB7791F),
    background: Color(0xFFF6EEDC),
    darkText: true,
    imageAsset: 'assets/generated/aesthetic-nergiz.png',
  ),
  WatchFaceStyle(
    id: 'aesthetic-hinar',
    name: 'Hinar Aesthetic',
    category: FaceCategory.aesthetic,
    kind: FaceKind.hinar,
    popularity: 95,
    description: 'Soft rose aesthetic pomegranate artwork.',
    accent: Color(0xFFB71C30),
    background: Color(0xFFFAE8E2),
    darkText: true,
    imageAsset: 'assets/generated/aesthetic-hinar.png',
  ),
  WatchFaceStyle(
    id: 'aesthetic-zagros-cream',
    name: 'Zagros Cream',
    category: FaceCategory.aesthetic,
    kind: FaceKind.zagrosMountains,
    popularity: 95,
    description: 'Cream and taupe Zagros mountains, calm aesthetic style.',
    accent: Color(0xFF786040),
    background: Color(0xFFF4EEE2),
    darkText: true,
    imageAsset: 'assets/generated/aesthetic-zagros-cream.png',
  ),
  WatchFaceStyle(
    id: 'aesthetic-hawraman-sage',
    name: 'Hawraman Sage',
    category: FaceCategory.aesthetic,
    kind: FaceKind.hawraman,
    popularity: 95,
    description: 'Sage-green Hawraman mountains aesthetic face.',
    accent: Color(0xFF466E50),
    background: Color(0xFFE2EADC),
    darkText: true,
    imageAsset: 'assets/generated/aesthetic-hawraman-sage.png',
  ),
  WatchFaceStyle(
    id: 'aesthetic-kilim-rose',
    name: 'Kilim Rose',
    category: FaceCategory.aesthetic,
    kind: FaceKind.kilimPattern,
    popularity: 95,
    description: 'Rose kilim diamonds in a soft aesthetic palette.',
    accent: Color(0xFFA04650),
    background: Color(0xFFF8E6E2),
    darkText: true,
    imageAsset: 'assets/generated/aesthetic-kilim-rose.png',
  ),
  WatchFaceStyle(
    id: 'aesthetic-chai',
    name: 'Chai Aesthetic',
    category: FaceCategory.aesthetic,
    kind: FaceKind.kurdishChai,
    popularity: 95,
    description: 'Amber Kurdish chai glass on warm cream.',
    accent: Color(0xFF926028),
    background: Color(0xFFF0E6D6),
    darkText: true,
    imageAsset: 'assets/generated/aesthetic-chai.png',
  ),
  WatchFaceStyle(
    id: 'comp-hewler-rings',
    name: 'Hewlêr Rings',
    category: FaceCategory.complications,
    kind: FaceKind.sportRings,
    popularity: 95,
    description:
        'Gauge rings artwork; add with Calendar + Weather complications.',
    accent: Color(0xFFFFB74D),
    background: Color(0xFF0A1222),
    imageAsset: 'assets/generated/comp-hewler-rings.png',
  ),
  WatchFaceStyle(
    id: 'comp-zagros-gauges',
    name: 'Zagros Gauges',
    category: FaceCategory.complications,
    kind: FaceKind.chronograph,
    popularity: 95,
    description: 'Zagros gauge artwork; add with Weather + Activity rings.',
    accent: Color(0xFF00E5A0),
    background: Color(0xFF0C201A),
    imageAsset: 'assets/generated/comp-zagros-gauges.png',
  ),
  WatchFaceStyle(
    id: 'comp-roj-dials',
    name: 'Roj Dials',
    category: FaceCategory.complications,
    kind: FaceKind.chronograph,
    popularity: 95,
    description: 'Roj sun dials; add with Calendar + Weather complications.',
    accent: Color(0xFFFFC400),
    background: Color(0xFF0E2A20),
    imageAsset: 'assets/generated/comp-roj-dials.png',
  ),
  WatchFaceStyle(
    id: 'comp-kilim-grid',
    name: 'Kilim Grid',
    category: FaceCategory.complications,
    kind: FaceKind.modular,
    popularity: 95,
    description: 'Kilim grid blocks; add with Weather + Activity rings.',
    accent: Color(0xFFEF5350),
    background: Color(0xFF28101C),
    imageAsset: 'assets/generated/comp-kilim-grid.png',
  ),
  WatchFaceStyle(
    id: 'comp-newroz-arc',
    name: 'Newroz Arc',
    category: FaceCategory.complications,
    kind: FaceKind.sportRings,
    popularity: 95,
    description:
        'Newroz arc gauges; add with Calendar + Weather complications.',
    accent: Color(0xFFFF8A00),
    background: Color(0xFF2A1020),
    imageAsset: 'assets/generated/comp-newroz-arc.png',
  ),
  WatchFaceStyle(
    id: 'comp-halgurd-gauges',
    name: 'Halgurd Gauges',
    category: FaceCategory.complications,
    kind: FaceKind.chronograph,
    popularity: 95,
    description: 'Snowy Halgurd gauges; add with Weather + Activity rings.',
    accent: Color(0xFFE1F5FE),
    background: Color(0xFF142438),
    imageAsset: 'assets/generated/comp-halgurd-gauges.png',
  ),
];

enum Complication {
  heartRate('Heart rate', Icons.favorite, '72'),
  steps('Steps', Icons.directions_walk, '8,432'),
  weather('Weather', Icons.wb_sunny_outlined, '24°'),
  battery('Battery', Icons.battery_charging_full, '86%'),
  date('Date', Icons.calendar_today_outlined, '30');

  const Complication(this.label, this.icon, this.sampleValue);
  final String label;
  final IconData icon;
  final String sampleValue;
}

String _two(int value) => value.toString().padLeft(2, '0');

int displayHour(DateTime time) {
  if (appUse24HourClock) return time.hour;
  final h = time.hour % 12;
  return h == 0 ? 12 : h;
}

String formatTime(DateTime time) =>
    '${appUse24HourClock ? _two(time.hour) : displayHour(time)}'
    ':${_two(time.minute)}';

const List<String> _weekdays = [
  'MON',
  'TUE',
  'WED',
  'THU',
  'FRI',
  'SAT',
  'SUN',
];
const List<String> _months = [
  'JAN',
  'FEB',
  'MAR',
  'APR',
  'MAY',
  'JUN',
  'JUL',
  'AUG',
  'SEP',
  'OCT',
  'NOV',
  'DEC',
];

int _newrozDays(DateTime now) {
  var next = DateTime(now.year, 3, 21);
  if (!next.isAfter(DateTime(now.year, now.month, now.day))) {
    next = DateTime(now.year + 1, 3, 21);
  }
  return next.difference(DateTime(now.year, now.month, now.day)).inDays;
}

String formatDate(DateTime time) =>
    '${_weekdays[time.weekday - 1]} ${time.day} ${_months[time.month - 1]}';

// ---------------------------------------------------------------------------
// Shell
// ---------------------------------------------------------------------------

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.data,
    required this.onDataChanged,
    required this.onThemeModeChanged,
  });

  final AppData data;
  final VoidCallback onDataChanged;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;
  DateTime _now = DateTime.now();
  Timer? _timer;
  String _galleryFilter = 'All';
  String _galleryQuery = '';
  int _galleryNonce = 0;

  Set<String> get _favorites => widget.data.favorites;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _toggleFavorite(WatchFaceStyle face) {
    setState(() {
      if (!_favorites.remove(face.id)) {
        _favorites.add(face.id);
      }
    });
    widget.onDataChanged();
  }

  void _saveDesign(SavedDesign design) {
    setState(() => widget.data.designs.insert(0, design));
    widget.onDataChanged();
  }

  void _deleteDesign(SavedDesign design) {
    setState(() => widget.data.designs.remove(design));
    widget.onDataChanged();
  }

  void _openGallery({String filter = 'All', String query = ''}) {
    setState(() {
      _galleryFilter = filter;
      _galleryQuery = query;
      _galleryNonce++;
      _index = 1;
    });
  }

  void _openFace(WatchFaceStyle face, {SavedDesign? design}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FaceDetailPage(
          face: face,
          design: design,
          isFavorite: _favorites.contains(face.id),
          onToggleFavorite: () => _toggleFavorite(face),
          onSaveDesign: _saveDesign,
        ),
      ),
    );
  }

  static const _destinations = [
    (icon: Icons.home_outlined, selected: Icons.home, label: 'Home'),
    (
      icon: Icons.grid_view_outlined,
      selected: Icons.grid_view_rounded,
      label: 'Gallery',
    ),
    (icon: Icons.palette_outlined, selected: Icons.palette, label: 'Studio'),
    (
      icon: Icons.collections_bookmark_outlined,
      selected: Icons.collections_bookmark,
      label: 'Collection',
    ),
    (
      icon: Icons.settings_outlined,
      selected: Icons.settings,
      label: 'Settings',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final pages = [
      HomePage(
        now: _now,
        favorites: _favorites,
        onToggleFavorite: _toggleFavorite,
        onOpenFace: (face) => _openFace(face),
        onOpenGallery: _openGallery,
        onOpenStudio: () => setState(() => _index = 2),
      ),
      GalleryPage(
        key: ValueKey('gallery-$_galleryNonce'),
        now: _now,
        favorites: _favorites,
        initialFilter: _galleryFilter,
        initialQuery: _galleryQuery,
        onToggleFavorite: _toggleFavorite,
        onOpenFace: (face) => _openFace(face),
      ),
      StudioPage(now: _now, onSaveDesign: _saveDesign),
      CollectionPage(
        now: _now,
        designs: widget.data.designs,
        favorites: _favorites,
        onToggleFavorite: _toggleFavorite,
        onOpenFace: (face) => _openFace(face),
        onOpenDesign: (design) => _openFace(design.face, design: design),
        onDeleteDesign: _deleteDesign,
        onBrowse: () => _openGallery(),
        onOpenStudio: () => setState(() => _index = 2),
      ),
      AboutPage(
        data: widget.data,
        onDataChanged: widget.onDataChanged,
        onThemeModeChanged: widget.onThemeModeChanged,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        return Scaffold(
          appBar: AppBar(
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF7C4DFF), Color(0xFF00B0FF)],
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'MY',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                const Flexible(child: Text('MYFaces')),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'MYFaces Pro',
                icon: const Icon(Icons.workspace_premium_outlined),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const ProPage()),
                  );
                },
              ),
              IconButton(
                tooltip: isDark ? 'Switch to light' : 'Switch to dark',
                icon: Icon(
                  isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                ),
                onPressed: () => widget.onThemeModeChanged(
                  isDark ? ThemeMode.light : ThemeMode.dark,
                ),
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: Row(
            children: [
              if (wide)
                NavigationRail(
                  selectedIndex: _index,
                  onDestinationSelected: (i) => setState(() => _index = i),
                  labelType: NavigationRailLabelType.all,
                  destinations: [
                    for (final d in _destinations)
                      NavigationRailDestination(
                        icon: Icon(d.icon),
                        selectedIcon: Icon(d.selected),
                        label: Text(d.label),
                      ),
                  ],
                ),
              if (wide) const VerticalDivider(width: 1),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 350),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.025),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: KeyedSubtree(
                    key: ValueKey(_index),
                    child: pages[_index],
                  ),
                ),
              ),
            ],
          ),
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  selectedIndex: _index,
                  onDestinationSelected: (i) => setState(() => _index = i),
                  destinations: [
                    for (final d in _destinations)
                      NavigationDestination(
                        icon: Icon(d.icon),
                        selectedIcon: Icon(d.selected),
                        label: d.label,
                      ),
                  ],
                ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Gallery / Favorites
// ---------------------------------------------------------------------------

enum FaceSort { popular, name, newest }

class GalleryPage extends StatefulWidget {
  const GalleryPage({
    super.key,
    required this.now,
    required this.favorites,
    required this.onToggleFavorite,
    required this.onOpenFace,
    this.initialFilter = 'All',
    this.initialQuery = '',
  });

  final DateTime now;
  final Set<String> favorites;
  final String initialFilter;
  final String initialQuery;
  final ValueChanged<WatchFaceStyle> onToggleFavorite;
  final ValueChanged<WatchFaceStyle> onOpenFace;

  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<GalleryPage> {
  late String _filter = widget.initialFilter;
  late String _query = widget.initialQuery;
  FaceSort _sort = FaceSort.popular;
  bool _gridView = true;
  late final TextEditingController _searchController = TextEditingController(
    text: widget.initialQuery,
  );

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  static const _filters = [
    'All',
    'Kurdish',
    'Kurdish Cities',
    'Classic',
    'Nature',
    'Modern',
    'Colorful',
    'Favorites',
  ];

  List<WatchFaceStyle> get _visible {
    final q = _query.trim().toLowerCase();
    return kWatchFaces.where((face) {
      final matchesFilter = switch (_filter) {
        'All' => true,
        'Favorites' => widget.favorites.contains(face.id),
        _ => face.category.label == _filter,
      };
      final matchesQuery =
          q.isEmpty ||
          face.name.toLowerCase().contains(q) ||
          face.category.label.toLowerCase().contains(q) ||
          face.description.toLowerCase().contains(q);
      return matchesFilter && matchesQuery;
    }).toList()..sort((a, b) {
      return switch (_sort) {
        FaceSort.popular => b.popularity.compareTo(a.popularity),
        FaceSort.name => a.name.compareTo(b.name),
        FaceSort.newest =>
          kWatchFaces.indexOf(b).compareTo(kWatchFaces.indexOf(a)),
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final visible = _visible;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1180),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 36),
          children: [
            Text(
              'Gallery',
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -0.6,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${kWatchFaces.length} original styles, live time '
              '${formatTime(widget.now)}:${_two(widget.now.second)}. '
              'Tap any face to customize it.',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            SearchBar(
              controller: _searchController,
              hintText: 'Search faces…',
              leading: const Icon(Icons.search),
              elevation: const WidgetStatePropertyAll(0),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 16),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final filter in _filters) ...[
                    FilterChip(
                      label: Text(filter),
                      selected: _filter == filter,
                      showCheckmark: false,
                      avatar: filter == 'Favorites'
                          ? const Icon(Icons.favorite, size: 16)
                          : filter == 'Kurdish'
                          ? const Icon(Icons.wb_sunny, size: 16)
                          : filter == 'Kurdish Cities'
                          ? const Icon(Icons.location_city, size: 16)
                          : null,
                      onSelected: (_) => setState(() => _filter = filter),
                    ),
                    const SizedBox(width: 10),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        const Icon(Icons.sort, size: 19),
                        const SizedBox(width: 8),
                        for (final sort in FaceSort.values) ...[
                          ChoiceChip(
                            label: Text(switch (sort) {
                              FaceSort.popular => 'Popular',
                              FaceSort.name => 'Name A–Z',
                              FaceSort.newest => 'Newest',
                            }),
                            selected: _sort == sort,
                            showCheckmark: false,
                            onSelected: (_) => setState(() => _sort = sort),
                          ),
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: _gridView ? 'List view' : 'Grid view',
                  icon: Icon(
                    _gridView
                        ? Icons.view_list_outlined
                        : Icons.grid_view_rounded,
                  ),
                  onPressed: () => setState(() => _gridView = !_gridView),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (visible.isEmpty)
              _EmptyState(
                icon: Icons.search_off_outlined,
                title: 'No faces found',
                message: _filter == 'Favorites'
                    ? 'Tap the heart on any face to save it here.'
                    : 'Try a different search or category.',
              )
            else if (_gridView)
              FaceGrid(
                faces: visible,
                now: widget.now,
                favorites: widget.favorites,
                onToggleFavorite: widget.onToggleFavorite,
                onOpenFace: widget.onOpenFace,
              )
            else
              FaceList(
                faces: visible,
                now: widget.now,
                favorites: widget.favorites,
                onToggleFavorite: widget.onToggleFavorite,
                onOpenFace: widget.onOpenFace,
              ),
          ],
        ),
      ),
    );
  }
}

class FavoritesPage extends StatelessWidget {
  const FavoritesPage({
    super.key,
    required this.now,
    required this.favorites,
    required this.onToggleFavorite,
    required this.onOpenFace,
    required this.onBrowse,
  });

  final DateTime now;
  final Set<String> favorites;
  final ValueChanged<WatchFaceStyle> onToggleFavorite;
  final ValueChanged<WatchFaceStyle> onOpenFace;
  final VoidCallback onBrowse;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final faces = kWatchFaces
        .where((face) => favorites.contains(face.id))
        .toList();

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1180),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 36),
          children: [
            Text(
              'Favorites',
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -0.6,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              faces.isEmpty
                  ? 'Your saved faces will live here.'
                  : '${faces.length} saved ${faces.length == 1 ? 'face' : 'faces'}, '
                        'ready to customize and add to your watch.',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            if (faces.isEmpty) ...[
              const _EmptyState(
                icon: Icons.favorite_border,
                title: 'No favorites yet',
                message: 'Tap the heart on any face in the gallery.',
              ),
              const SizedBox(height: 18),
              Center(
                child: FilledButton.icon(
                  onPressed: onBrowse,
                  icon: const Icon(Icons.grid_view_rounded),
                  label: const Text('Browse the gallery'),
                ),
              ),
            ] else
              FaceGrid(
                faces: faces,
                now: now,
                favorites: favorites,
                onToggleFavorite: onToggleFavorite,
                onOpenFace: onOpenFace,
              ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
        child: Column(
          children: [
            Icon(icon, size: 54, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 14),
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class FaceGrid extends StatelessWidget {
  const FaceGrid({
    super.key,
    required this.faces,
    required this.now,
    required this.favorites,
    required this.onToggleFavorite,
    required this.onOpenFace,
  });

  final List<WatchFaceStyle> faces;
  final DateTime now;
  final Set<String> favorites;
  final ValueChanged<WatchFaceStyle> onToggleFavorite;
  final ValueChanged<WatchFaceStyle> onOpenFace;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 980
            ? 4
            : constraints.maxWidth >= 640
            ? 3
            : 2;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: faces.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: 16,
            crossAxisSpacing: 16,
            childAspectRatio: 0.74,
          ),
          itemBuilder: (context, i) {
            final face = faces[i];
            return _FaceCard(
              face: face,
              now: now,
              isFavorite: favorites.contains(face.id),
              onToggleFavorite: () => onToggleFavorite(face),
              onTap: () => onOpenFace(face),
            );
          },
        );
      },
    );
  }
}

class _FaceCard extends StatelessWidget {
  const _FaceCard({
    required this.face,
    required this.now,
    required this.isFavorite,
    required this.onToggleFavorite,
    required this.onTap,
  });

  final WatchFaceStyle face;
  final DateTime now;
  final bool isFavorite;
  final VoidCallback onToggleFavorite;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: WatchFacePreview(
                        face: face,
                        accent: face.accent,
                        now: now,
                        complications: const {},
                      ),
                    ),
                    Positioned(
                      top: 2,
                      right: 2,
                      child: Material(
                        color: Colors.black.withValues(alpha: 0.35),
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: isFavorite
                              ? 'Remove favorite'
                              : 'Add favorite',
                          visualDensity: VisualDensity.compact,
                          icon: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 250),
                            transitionBuilder: (child, animation) =>
                                ScaleTransition(scale: animation, child: child),
                            child: Icon(
                              isFavorite
                                  ? Icons.favorite
                                  : Icons.favorite_border,
                              key: ValueKey(isFavorite),
                              size: 19,
                              color: isFavorite
                                  ? const Color(0xFFFF5C8A)
                                  : Colors.white,
                            ),
                          ),
                          onPressed: onToggleFavorite,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                face.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                face.category.label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Watch face preview (drawn entirely in Flutter)
// ---------------------------------------------------------------------------

/// Captures the painted export boundary as PNG bytes.
/// The boundary must be in the tree and painted (not Offstage);
/// the app keeps it positioned off-screen instead.
Future<Uint8List> captureFacePhotoPng(GlobalKey boundaryKey) async {
  // Boundary is kept painted off-screen, so it is ready to capture.
  final boundary =
      boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null) throw Exception('Face preview is not ready.');
  final image = await boundary.toImage(pixelRatio: 4);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  if (data == null) throw Exception('Could not make the face photo.');
  return data.buffer.asUint8List();
}

class WatchFacePreview extends StatelessWidget {
  const WatchFacePreview({
    super.key,
    required this.face,
    required this.accent,
    required this.now,
    required this.complications,
    this.forExport = false,
  });

  final WatchFaceStyle face;
  final Color accent;
  final DateTime now;
  final Set<Complication> complications;

  /// Export image for Photos watch face: artwork only, no case/band
  /// (outside this widget), no hands, digits, date or complications,
  /// because the watch draws its own time over the photo.
  final bool forExport;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 0.82,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final textColor = face.darkText
              ? const Color(0xFF2B2118)
              : Colors.white;
          final analogLike =
              face.kind == FaceKind.analog ||
              face.kind == FaceKind.chronograph ||
              face.kind == FaceKind.california ||
              face.kind == FaceKind.worldTime ||
              face.kind == FaceKind.kurdishNumerals ||
              face.kind == FaceKind.aviator ||
              face.kind == FaceKind.diver ||
              face.kind == FaceKind.bauhaus;

          return ClipRRect(
            borderRadius: BorderRadius.circular(w * 0.30),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (face.imageAsset != null) ...[
                  Image.asset(
                    face.imageAsset!,
                    fit: BoxFit.cover,
                    alignment: Alignment.center,
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.55),
                          Colors.transparent,
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.55),
                        ],
                        stops: const [0, 0.34, 0.72, 1],
                      ),
                    ),
                  ),
                ] else
                  CustomPaint(
                    painter: _FacePainter(
                      face: face,
                      accent: accent,
                      now: now,
                      forExport: forExport,
                    ),
                  ),
                // Date
                if (!forExport &&
                    !analogLike &&
                    face.imageAsset == null &&
                    face.kind != FaceKind.modular &&
                    complications.isEmpty)
                  Positioned(
                    top: w * 0.10,
                    left: 0,
                    right: 0,
                    child: Text(
                      formatDate(now),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: textColor.withValues(alpha: 0.85),
                        fontSize: w * 0.062,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ),
                // Time (hidden in export: watch draws its own)
                if (forExport)
                  const SizedBox.shrink()
                else if (face.imageAsset != null)
                  Positioned(
                    top: complications.isEmpty ? w * 0.09 : w * 0.21,
                    left: 0,
                    right: 0,
                    child: Column(
                      children: [
                        if (complications.isEmpty)
                          Text(
                            formatDate(now),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: accent,
                              fontSize: w * 0.062,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.6,
                              shadows: const [
                                Shadow(color: Colors.black87, blurRadius: 8),
                              ],
                            ),
                          ),
                        Text(
                          formatTime(now),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: w * 0.30,
                            height: 1.05,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -1,
                            shadows: const [
                              Shadow(
                                color: Colors.black87,
                                blurRadius: 16,
                                offset: Offset(0, 4),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                else if (face.kind == FaceKind.typography ||
                    face.kind == FaceKind.boldDigital)
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _two(displayHour(now)),
                          style: TextStyle(
                            color: accent,
                            fontSize: w * 0.42,
                            height: 0.95,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -2,
                          ),
                        ),
                        Text(
                          _two(now.minute),
                          style: TextStyle(
                            color: textColor,
                            fontSize: w * 0.42,
                            height: 0.95,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -2,
                          ),
                        ),
                      ],
                    ),
                  )
                else if (analogLike)
                  Positioned(
                    bottom: w * 0.09,
                    left: 0,
                    right: 0,
                    child: Text(
                      formatTime(now),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: textColor.withValues(alpha: 0.92),
                        fontSize: w * 0.11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                  )
                else if (face.kind == FaceKind.modular)
                  Positioned(
                    top: w * 0.13,
                    left: w * 0.11,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          formatTime(now),
                          style: TextStyle(
                            color: textColor,
                            fontSize: w * 0.24,
                            height: 1,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          formatDate(now),
                          style: TextStyle(
                            color: accent,
                            fontSize: w * 0.07,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Center(
                    child: Padding(
                      padding: EdgeInsets.only(top: w * 0.06),
                      child: Text(
                        formatTime(now),
                        style: TextStyle(
                          color: textColor,
                          fontSize: w * 0.27,
                          height: 1,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1,
                          shadows: [
                            Shadow(
                              color: Colors.black.withValues(alpha: 0.35),
                              blurRadius: 12,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (!forExport && face.cityLabel != null)
                  Positioned(
                    bottom: w * 0.07,
                    left: w * 0.08,
                    right: w * 0.08,
                    child: Center(
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: w * 0.05,
                          vertical: w * 0.03,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color: accent.withValues(alpha: 0.65),
                          ),
                        ),
                        child: Text(
                          face.cityLabel!,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: w * 0.058,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                    ),
                  ),
                // Complications
                if (!forExport) ..._complicationChips(w),
              ],
            ),
          );
        },
      ),
    );
  }

  List<Widget> _complicationChips(double w) {
    final list = complications.toList();
    if (list.isEmpty) return const [];
    final positions = <Alignment>[
      Alignment.topLeft,
      Alignment.topRight,
      Alignment.bottomLeft,
      Alignment.bottomRight,
    ];
    return [
      for (var i = 0; i < list.length && i < 4; i++)
        Align(
          alignment: positions[i],
          child: Padding(
            padding: EdgeInsets.all(w * 0.075),
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: w * 0.045,
                vertical: w * 0.028,
              ),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.42),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(list[i].icon, size: w * 0.07, color: accent),
                  SizedBox(width: w * 0.02),
                  Text(
                    list[i].sampleValue,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: w * 0.062,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
    ];
  }
}

class _FacePainter extends CustomPainter {
  _FacePainter({
    required this.face,
    required this.accent,
    required this.now,
    this.forExport = false,
  });

  final WatchFaceStyle face;
  final Color accent;
  final DateTime now;
  final bool forExport;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final center = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;

    canvas.drawRect(rect, Paint()..color = face.background);

    switch (face.kind) {
      case FaceKind.minimal:
        _ticks(canvas, center, r * 0.86, 12, Colors.white54, r * 0.10, 2);
        canvas.drawCircle(center, r * 0.05, Paint()..color = accent);
      case FaceKind.neon:
        for (var i = 0; i < 3; i++) {
          final radius = r * (0.88 - i * 0.17);
          final paint = Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = r * 0.045
            ..strokeCap = StrokeCap.round
            ..color = accent.withValues(alpha: 0.95 - i * 0.25)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
          canvas.drawArc(
            Rect.fromCircle(center: center, radius: radius),
            -math.pi / 2,
            math.pi * (1.25 + i * 0.35),
            false,
            paint,
          );
        }
        _ticks(
          canvas,
          center,
          r * 0.96,
          60,
          accent.withValues(alpha: 0.5),
          r * 0.05,
          1.5,
        );
      case FaceKind.sportRings:
        final colors = [
          const Color(0xFFFF2D55),
          const Color(0xFFA6FF00),
          const Color(0xFF00E5FF),
        ];
        final fractions = [0.72 + now.second / 300, 0.55, 0.84];
        for (var i = 0; i < 3; i++) {
          final radius = r * (0.86 - i * 0.20);
          canvas.drawCircle(
            center,
            radius,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = r * 0.15
              ..color = colors[i].withValues(alpha: 0.22),
          );
          canvas.drawArc(
            Rect.fromCircle(center: center, radius: radius),
            -math.pi / 2,
            math.pi * 2 * fractions[i],
            false,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = r * 0.15
              ..strokeCap = StrokeCap.round
              ..color = colors[i],
          );
        }
      case FaceKind.gradient:
        canvas.drawRect(
          rect,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                accent,
                const Color(0xFF00B0FF),
                const Color(0xFF7C4DFF),
              ],
            ).createShader(rect),
        );
        for (var i = 0; i < 5; i++) {
          final p = Offset(
            size.width * (0.18 + 0.19 * i),
            size.height * (0.22 + 0.16 * ((i * 37) % 4)),
          );
          canvas.drawCircle(
            p,
            r * (0.16 + 0.05 * (i % 3)),
            Paint()..color = Colors.white.withValues(alpha: 0.16),
          );
        }
      case FaceKind.analog:
        _ticks(canvas, center, r * 0.90, 60, Colors.white38, r * 0.06, 1.5);
        _ticks(canvas, center, r * 0.88, 12, Colors.white, r * 0.14, 3.5);
        _hands(canvas, center, r, Colors.white, accent);
      case FaceKind.boldDigital:
        canvas.drawRect(
          Rect.fromLTWH(0, size.height * 0.47, size.width, 3),
          Paint()..color = accent.withValues(alpha: 0.7),
        );
        canvas.drawCircle(
          Offset(size.width * 0.86, size.height * 0.14),
          r * 0.07,
          Paint()..color = accent,
        );
      case FaceKind.chronograph:
        _ticks(canvas, center, r * 0.94, 60, Colors.white54, r * 0.07, 1.5);
        for (final offset in [
          Offset(center.dx, center.dy - r * 0.48),
          Offset(center.dx - r * 0.52, center.dy + r * 0.18),
          Offset(center.dx + r * 0.52, center.dy + r * 0.18),
        ]) {
          canvas.drawCircle(
            offset,
            r * 0.30,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..color = Colors.white38,
          );
          _ticks(canvas, offset, r * 0.26, 12, Colors.white54, r * 0.05, 1.2);
        }
        _hands(canvas, center, r * 0.92, Colors.white, accent);
      case FaceKind.solar:
        canvas.drawRect(
          rect,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF0D1B4C), Color(0xFF7B2D8B), Color(0xFFFF8A3D)],
            ).createShader(rect),
        );
        final dayFraction = ((now.hour * 60 + now.minute) / (24 * 60)).clamp(
          0.0,
          1.0,
        );
        final angle = math.pi * (1 - dayFraction);
        final sun = Offset(
          center.dx + math.cos(angle) * r * 0.72,
          size.height * 0.72 - math.sin(angle) * r * 0.62,
        );
        canvas.drawArc(
          Rect.fromCenter(
            center: Offset(center.dx, size.height * 0.72),
            width: r * 1.44,
            height: r * 1.24,
          ),
          math.pi,
          math.pi,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = Colors.white38,
        );
        canvas.drawCircle(
          sun,
          r * 0.20,
          Paint()
            ..color = accent.withValues(alpha: 0.35)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
        );
        canvas.drawCircle(sun, r * 0.13, Paint()..color = accent);
        canvas.drawRect(
          Rect.fromLTWH(0, size.height * 0.72, size.width, size.height * 0.28),
          Paint()..color = const Color(0xFF10142E).withValues(alpha: 0.88),
        );
      case FaceKind.earth:
        _stars(canvas, size, 42);
        final planetCenter = Offset(center.dx, center.dy + r * 0.08);
        canvas.drawCircle(
          planetCenter,
          r * 0.78,
          Paint()
            ..shader =
                const RadialGradient(
                  center: Alignment(-0.4, -0.4),
                  colors: [
                    Color(0xFF81D4FA),
                    Color(0xFF1565C0),
                    Color(0xFF0D2B5C),
                  ],
                ).createShader(
                  Rect.fromCircle(center: planetCenter, radius: r * 0.78),
                ),
        );
        final land = Paint()..color = const Color(0xFF43A047);
        for (final blob in [
          (dx: -0.34, dy: -0.22, s: 0.34),
          (dx: 0.22, dy: -0.36, s: 0.26),
          (dx: 0.34, dy: 0.24, s: 0.30),
          (dx: -0.18, dy: 0.38, s: 0.22),
        ]) {
          canvas.drawOval(
            Rect.fromCenter(
              center: planetCenter + Offset(blob.dx * r, blob.dy * r),
              width: blob.s * r * 1.5,
              height: blob.s * r,
            ),
            land,
          );
        }
        for (var i = 0; i < 4; i++) {
          canvas.drawOval(
            Rect.fromCenter(
              center:
                  planetCenter +
                  Offset((i - 1.5) * r * 0.34, (i % 2 == 0 ? -0.1 : 0.22) * r),
              width: r * 0.52,
              height: r * 0.13,
            ),
            Paint()..color = Colors.white.withValues(alpha: 0.75),
          );
        }
      case FaceKind.liquidMetal:
        canvas.drawRect(
          rect,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFFECEFF1),
                Color(0xFF78909C),
                Color(0xFF263238),
                Color(0xFFB0BEC5),
              ],
            ).createShader(rect),
        );
        for (var i = 0; i < 7; i++) {
          final p = Offset(
            size.width * (0.16 + 0.13 * i),
            size.height * (0.2 + 0.12 * ((i * 29) % 5)),
          );
          canvas.drawOval(
            Rect.fromCenter(
              center: p,
              width: r * (0.55 + 0.1 * (i % 3)),
              height: r * 0.34,
            ),
            Paint()
              ..shader = RadialGradient(
                center: const Alignment(-0.5, -0.6),
                colors: [
                  Colors.white.withValues(alpha: 0.95),
                  accent.withValues(alpha: 0.55),
                  Colors.black.withValues(alpha: 0.35),
                ],
              ).createShader(Rect.fromCircle(center: p, radius: r * 0.4)),
          );
        }
      case FaceKind.pixelRetro:
        const palette = [
          Color(0xFF69F0AE),
          Color(0xFFFFEA00),
          Color(0xFFFF4081),
          Color(0xFF40C4FF),
          Color(0xFFB388FF),
        ];
        const cols = 10;
        const rows = 13;
        final cellW = size.width / cols;
        final cellH = size.height / rows;
        for (var x = 0; x < cols; x++) {
          for (var y = 0; y < rows; y++) {
            final v = math.sin(x * 12.9898 + y * 78.233) * 43758.5453;
            final frac = v - v.floorToDouble();
            if (frac > 0.72) {
              canvas.drawRect(
                Rect.fromLTWH(
                  x * cellW + 2,
                  y * cellH + 2,
                  cellW - 4,
                  cellH - 4,
                ),
                Paint()
                  ..color = palette[(frac * 100).floor() % palette.length]
                      .withValues(alpha: 0.9),
              );
            }
          }
        }
      case FaceKind.california:
        canvas.drawCircle(
          center,
          r * 0.94,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = accent.withValues(alpha: 0.55),
        );
        _ticks(
          canvas,
          center,
          r * 0.88,
          12,
          const Color(0xFF3E2F1C),
          r * 0.16,
          4,
        );
        const numerals = ['XII', '3', 'VI', '9'];
        for (var i = 0; !forExport && i < 4; i++) {
          final angle = -math.pi / 2 + i * math.pi / 2;
          final p =
              center + Offset(math.cos(angle), math.sin(angle)) * r * 0.66;
          final painter = TextPainter(
            text: TextSpan(
              text: numerals[i],
              style: TextStyle(
                color: const Color(0xFF3E2F1C),
                fontSize: r * 0.24,
                fontWeight: FontWeight.w800,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          painter.paint(
            canvas,
            p - Offset(painter.width / 2, painter.height / 2),
          );
        }
        _hands(canvas, center, r * 0.8, const Color(0xFF3E2F1C), accent);
      case FaceKind.modular:
        final modulePaint = Paint()
          ..color = Colors.white.withValues(alpha: 0.10);
        final modules = [
          Rect.fromLTWH(
            size.width * 0.08,
            size.height * 0.52,
            size.width * 0.40,
            size.height * 0.18,
          ),
          Rect.fromLTWH(
            size.width * 0.52,
            size.height * 0.52,
            size.width * 0.40,
            size.height * 0.18,
          ),
          Rect.fromLTWH(
            size.width * 0.08,
            size.height * 0.74,
            size.width * 0.84,
            size.height * 0.18,
          ),
        ];
        for (final module in modules) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(module, Radius.circular(r * 0.10)),
            modulePaint,
          );
        }
        // Fake heart/weather/steps/battery data: preview only, never export.
        final labels = ['♥ 72', '☀ 24°', 'STEPS  8,432  •  BATTERY 86%'];
        for (var i = 0; !forExport && i < modules.length; i++) {
          final painter = TextPainter(
            text: TextSpan(
              text: labels[i],
              style: TextStyle(
                color: i == 2 ? Colors.white70 : accent,
                fontSize: r * (i == 2 ? 0.13 : 0.17),
                fontWeight: FontWeight.w700,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: modules[i].width - 12);
          painter.paint(
            canvas,
            Offset(
              modules[i].left + 12,
              modules[i].center.dy - painter.height / 2,
            ),
          );
        }
      case FaceKind.worldTime:
        for (var i = 0; i < 4; i++) {
          canvas.drawCircle(
            center,
            r * (0.92 - i * 0.19),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.6
              ..color = accent.withValues(alpha: 0.75 - i * 0.14),
          );
        }
        for (var i = 0; i < 24; i++) {
          final angle = i / 24 * math.pi * 2 - math.pi / 2;
          final p =
              center + Offset(math.cos(angle), math.sin(angle)) * r * 0.92;
          canvas.drawCircle(
            p,
            i % 6 == 0 ? r * 0.045 : r * 0.025,
            Paint()..color = i % 6 == 0 ? accent : Colors.white54,
          );
        }
        _hands(canvas, center, r * 0.55, Colors.white, accent);
      case FaceKind.kaleidoscope:
        final colors = [
          accent,
          const Color(0xFF7C4DFF),
          const Color(0xFF00B0FF),
          const Color(0xFFFFC400),
        ];
        for (var i = 0; i < 12; i++) {
          final angle = i / 12 * math.pi * 2 + now.second * 0.01;
          final path = Path()
            ..moveTo(center.dx, center.dy)
            ..lineTo(
              center.dx + math.cos(angle - 0.22) * r * 1.05,
              center.dy + math.sin(angle - 0.22) * r * 1.05,
            )
            ..lineTo(
              center.dx + math.cos(angle + 0.22) * r * 1.05,
              center.dy + math.sin(angle + 0.22) * r * 1.05,
            )
            ..close();
          canvas.drawPath(
            path,
            Paint()..color = colors[i % colors.length].withValues(alpha: 0.55),
          );
        }
        canvas.drawCircle(
          center,
          r * 0.58,
          Paint()..color = Colors.black.withValues(alpha: 0.45),
        );
      case FaceKind.stripes:
        const stripeColors = [
          Color(0xFFFF7A59),
          Color(0xFFFFC24B),
          Color(0xFFFF5C8A),
          Color(0xFF7C4DFF),
          Color(0xFF00B0FF),
          Color(0xFF00E5A0),
        ];
        canvas.save();
        canvas.translate(center.dx, center.dy);
        canvas.rotate(-0.6);
        for (var i = -6; i < 7; i++) {
          canvas.drawRect(
            Rect.fromLTWH(
              -size.width,
              i * size.height * 0.13,
              size.width * 2,
              size.height * 0.085,
            ),
            Paint()
              ..color = stripeColors[(i + 6) % stripeColors.length].withValues(
                alpha: 0.9,
              ),
          );
        }
        canvas.restore();
        canvas.drawCircle(
          center,
          r * 0.66,
          Paint()..color = Colors.black.withValues(alpha: 0.42),
        );
      case FaceKind.typography:
        canvas.drawRect(
          Rect.fromLTWH(0, size.height * 0.485, size.width, 2),
          Paint()..color = Colors.white24,
        );
      case FaceKind.moonPhase:
        _stars(canvas, size, 70);
        final moonCenter = Offset(center.dx, size.height * 0.30);
        canvas.drawCircle(
          moonCenter,
          r * 0.34,
          Paint()
            ..color = accent.withValues(alpha: 0.30)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
        );
        canvas.drawCircle(moonCenter, r * 0.27, Paint()..color = accent);
        canvas.drawCircle(
          moonCenter + Offset(r * 0.13, -r * 0.05),
          r * 0.24,
          Paint()..color = face.background,
        );
        for (final crater in [
          Offset(-0.12, 0.08),
          Offset(-0.02, -0.14),
          Offset(-0.16, -0.06),
        ]) {
          canvas.drawCircle(
            moonCenter + crater * r,
            r * 0.035,
            Paint()..color = Colors.black.withValues(alpha: 0.14),
          );
        }
      // ---- Kurdish collection ----
      case FaceKind.newrozSunrise:
        _bgGradient(canvas, rect, const [
          Color(0xFF2B1055),
          Color(0xFFB83A5E),
          Color(0xFFFF8A3D),
        ]);
        _sun(
          canvas,
          Offset(center.dx, size.height * 0.58),
          r * 0.34,
          const Color(0xFFFFC400),
          rays: 12,
        );
        _mountains(canvas, size, 0.78, 0.30, const Color(0xFF3A1C4D), 3);
        _mountains(canvas, size, 0.92, 0.26, const Color(0xFF1E3A24), 7);
        for (var i = 0; i < 14; i++) {
          _flower(
            canvas,
            Offset(
              size.width * (0.08 + 0.065 * i),
              size.height * (0.90 + 0.04 * (i % 3)),
            ),
            r * 0.045,
            i.isEven ? Colors.white : const Color(0xFFFF6EC7),
            const Color(0xFFFFC400),
          );
        }
        _label(
          canvas,
          'Newroz Pîroz',
          Offset(center.dx, size.height * 0.16),
          r * 0.20,
          Colors.white,
        );
      case FaceKind.rojSun:
        _bgGradient(canvas, rect, const [
          Color(0xFF7F1010),
          Color(0xFF3A0D1E),
          Color(0xFF0B3D2E),
        ]);
        _sun(canvas, center, r * 0.42, const Color(0xFFFFC400), rays: 21);
        for (var i = 0; i < 3; i++) {
          canvas.drawRect(
            Rect.fromLTWH(
              0,
              size.height * (0.86 + i * 0.045),
              size.width,
              size.height * 0.045,
            ),
            Paint()
              ..color = const [
                Color(0xFFD32F2F),
                Colors.white,
                Color(0xFF2E7D32),
              ][i],
          );
        }
      case FaceKind.zagrosMountains:
        _bgGradient(canvas, rect, const [
          Color(0xFF1A2340),
          Color(0xFF5E35B1),
          Color(0xFFFF8A65),
        ]);
        _sun(
          canvas,
          Offset(size.width * 0.76, size.height * 0.22),
          r * 0.16,
          const Color(0xFFFFCC80),
        );
        _mountains(canvas, size, 0.66, 0.34, const Color(0xFF4A3A75), 2);
        _mountains(canvas, size, 0.82, 0.36, const Color(0xFF2C2450), 5);
        _mountains(canvas, size, 1.0, 0.34, const Color(0xFF14102E), 9);
      case FaceKind.erbilCitadel:
        _bgGradient(canvas, rect, const [
          Color(0xFF2A1538),
          Color(0xFF8E3B63),
          Color(0xFFFF9E57),
        ]);
        _sun(
          canvas,
          Offset(size.width * 0.22, size.height * 0.24),
          r * 0.15,
          const Color(0xFFFFCC80),
        );
        // Mound
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(center.dx, size.height * 1.02),
            width: size.width * 1.25,
            height: size.height * 0.62,
          ),
          Paint()..color = const Color(0xFF4E342E),
        );
        // Citadel wall and towers
        final wall = Paint()..color = const Color(0xFF8D6E63);
        canvas.drawRect(
          Rect.fromLTWH(
            size.width * 0.24,
            size.height * 0.52,
            size.width * 0.52,
            size.height * 0.20,
          ),
          wall,
        );
        for (final x in [0.24, 0.44, 0.64]) {
          canvas.drawRect(
            Rect.fromLTWH(
              size.width * x,
              size.height * 0.42,
              size.width * 0.12,
              size.height * 0.30,
            ),
            wall,
          );
          for (var i = 0; i < 3; i++) {
            canvas.drawRect(
              Rect.fromLTWH(
                size.width * x + i * size.width * 0.045,
                size.height * 0.395,
                size.width * 0.026,
                size.height * 0.03,
              ),
              wall,
            );
          }
        }
        // Lit windows
        for (var i = 0; i < 12; i++) {
          canvas.drawRect(
            Rect.fromLTWH(
              size.width * (0.28 + 0.04 * (i % 6)),
              size.height * (0.47 + 0.07 * (i ~/ 6) + (i.isEven ? 0.1 : 0)),
              size.width * 0.018,
              size.height * 0.028,
            ),
            Paint()..color = const Color(0xFFFFE082),
          );
        }
      case FaceKind.hawraman:
        _bgGradient(canvas, rect, const [
          Color(0xFFB3E5FC),
          Color(0xFF81C784),
          Color(0xFF2E7D32),
        ]);
        for (var i = 0; i < 6; i++) {
          final y = size.height * (0.46 + i * 0.09);
          final inset = size.width * (0.04 + 0.05 * (i % 3));
          canvas.drawRect(
            Rect.fromLTWH(
              inset,
              y,
              size.width - inset * 2,
              size.height * 0.075,
            ),
            Paint()
              ..color = Color.lerp(
                const Color(0xFF558B2F),
                const Color(0xFF8D6E63),
                i / 6,
              )!,
          );
          for (var j = 0; j < 4; j++) {
            final hx = inset + size.width * (0.08 + 0.2 * j);
            canvas.drawRect(
              Rect.fromLTWH(
                hx,
                y - size.height * 0.045,
                size.width * 0.09,
                size.height * 0.045,
              ),
              Paint()..color = const Color(0xFFEFEBE9),
            );
            canvas.drawRect(
              Rect.fromLTWH(
                hx - 2,
                y - size.height * 0.058,
                size.width * 0.09 + 4,
                size.height * 0.016,
              ),
              Paint()..color = const Color(0xFF6D4C41),
            );
          }
        }
        _sun(
          canvas,
          Offset(size.width * 0.82, size.height * 0.16),
          r * 0.14,
          const Color(0xFFFFF59D),
        );
      case FaceKind.sulaymaniyahPeaks:
        _bgGradient(canvas, rect, const [
          Color(0xFF101A3A),
          Color(0xFF3F51B5),
          Color(0xFF90CAF9),
        ]);
        _stars(canvas, size, 30);
        _mountains(
          canvas,
          size,
          0.74,
          0.42,
          const Color(0xFF283593),
          4,
          snow: true,
        );
        _mountains(canvas, size, 0.92, 0.34, const Color(0xFF141C4A), 8);
        for (var i = 0; i < 18; i++) {
          canvas.drawCircle(
            Offset(
              size.width * (0.06 + 0.05 * i),
              size.height * (0.90 + 0.035 * (i % 3)),
            ),
            2.2,
            Paint()..color = const Color(0xFFFFE082),
          );
        }
      case FaceKind.duhok:
        _bgGradient(canvas, rect, const [
          Color(0xFF0A2A4A),
          Color(0xFF0277BD),
          Color(0xFF81D4FA),
        ]);
        _sun(
          canvas,
          Offset(size.width * 0.78, size.height * 0.18),
          r * 0.15,
          const Color(0xFFFFF59D),
        );
        _mountains(canvas, size, 0.62, 0.34, const Color(0xFF1B4F72), 6);
        canvas.drawRect(
          Rect.fromLTWH(0, size.height * 0.62, size.width, size.height * 0.38),
          Paint()..color = const Color(0xFF01579B).withValues(alpha: 0.85),
        );
        for (var i = 0; i < 5; i++) {
          canvas.drawLine(
            Offset(
              size.width * (0.12 + 0.06 * i),
              size.height * (0.70 + 0.06 * i),
            ),
            Offset(
              size.width * (0.55 + 0.06 * i),
              size.height * (0.70 + 0.06 * i),
            ),
            Paint()
              ..color = Colors.white.withValues(alpha: 0.45)
              ..strokeWidth = 2.5
              ..strokeCap = StrokeCap.round,
          );
        }
      case FaceKind.kilimPattern:
        const kilim = [
          Color(0xFFB71C1C),
          Color(0xFFFFF3E0),
          Color(0xFF2E7D32),
          Color(0xFF283593),
          Color(0xFFFFC400),
        ];
        for (var row = 0; row < 7; row++) {
          for (var col = 0; col < 5; col++) {
            final c = Offset(
              size.width * (0.1 + col * 0.2),
              size.height * (0.08 + row * 0.145),
            );
            _diamond(canvas, c, r * 0.17, kilim[(row + col) % kilim.length]);
            _diamond(
              canvas,
              c,
              r * 0.09,
              kilim[(row + col + 2) % kilim.length],
            );
            _diamond(canvas, c, r * 0.04, const Color(0xFF3E2723));
          }
        }
        canvas.drawCircle(
          center,
          r * 0.62,
          Paint()..color = Colors.black.withValues(alpha: 0.55),
        );
      case FaceKind.nergizFlowers:
        _bgGradient(canvas, rect, const [
          Color(0xFF14301F),
          Color(0xFF1B5E20),
          Color(0xFF33691E),
        ]);
        for (var i = 0; i < 12; i++) {
          final x = size.width * (0.1 + 0.075 * i);
          final top = size.height * (0.62 + 0.1 * ((i * 37) % 3) / 2);
          canvas.drawLine(
            Offset(x, size.height),
            Offset(x, top),
            Paint()
              ..color = const Color(0xFF66BB6A)
              ..strokeWidth = 3,
          );
          _flower(
            canvas,
            Offset(x, top),
            r * 0.085,
            Colors.white,
            const Color(0xFFFFC400),
          );
        }
        _flower(
          canvas,
          Offset(size.width * 0.2, size.height * 0.22),
          r * 0.11,
          Colors.white,
          const Color(0xFFFFC400),
        );
        _flower(
          canvas,
          Offset(size.width * 0.82, size.height * 0.18),
          r * 0.09,
          const Color(0xFFFFF9C4),
          const Color(0xFFFF8F00),
        );
      case FaceKind.hinar:
        _bgGradient(canvas, rect, const [
          Color(0xFF330A14),
          Color(0xFF6A0F2B),
          Color(0xFF880E4F),
        ]);
        final fruit = Offset(center.dx, size.height * 0.62);
        canvas.drawCircle(
          fruit,
          r * 0.52,
          Paint()
            ..shader = RadialGradient(
              center: const Alignment(-0.4, -0.4),
              colors: const [
                Color(0xFFFF8A80),
                Color(0xFFC62828),
                Color(0xFF6A0F2B),
              ],
            ).createShader(Rect.fromCircle(center: fruit, radius: r * 0.52)),
        );
        // Crown
        final crown = Path()
          ..moveTo(fruit.dx - r * 0.16, fruit.dy - r * 0.5)
          ..lineTo(fruit.dx - r * 0.08, fruit.dy - r * 0.72)
          ..lineTo(fruit.dx, fruit.dy - r * 0.55)
          ..lineTo(fruit.dx + r * 0.08, fruit.dy - r * 0.72)
          ..lineTo(fruit.dx + r * 0.16, fruit.dy - r * 0.5)
          ..close();
        canvas.drawPath(crown, Paint()..color = const Color(0xFF8D4E2F));
        for (var i = 0; i < 22; i++) {
          final a = i * 2.4;
          canvas.drawCircle(
            fruit + Offset(math.cos(a), math.sin(a)) * r * (0.16 + 0.014 * i),
            r * 0.045,
            Paint()..color = const Color(0xFFFFCDD2).withValues(alpha: 0.85),
          );
        }
        for (final dx in [-0.62, 0.62]) {
          canvas.drawOval(
            Rect.fromCenter(
              center: fruit + Offset(dx * r, -r * 0.42),
              width: r * 0.5,
              height: r * 0.18,
            ),
            Paint()..color = const Color(0xFF43A047),
          );
        }
      case FaceKind.halgurdSnow:
        _bgGradient(canvas, rect, const [
          Color(0xFFB3E5FC),
          Color(0xFF5E92C4),
          Color(0xFF274156),
        ]);
        _sun(
          canvas,
          Offset(size.width * 0.8, size.height * 0.16),
          r * 0.14,
          Colors.white,
        );
        _mountains(
          canvas,
          size,
          0.86,
          0.58,
          const Color(0xFF546E8A),
          11,
          snow: true,
        );
        _mountains(
          canvas,
          size,
          1.0,
          0.34,
          const Color(0xFF22384F),
          13,
          snow: true,
        );
        for (var i = 0; i < 36; i++) {
          final v = math.sin(i * 91.7) * 43758.5;
          canvas.drawCircle(
            Offset(
              (v - v.floorToDouble()) * size.width,
              size.height * ((i * 29) % 70) / 100,
            ),
            2,
            Paint()..color = Colors.white.withValues(alpha: 0.8),
          );
        }
      case FaceKind.silavTypography:
        for (var i = 0; i < 3; i++) {
          canvas.drawRect(
            Rect.fromLTWH(
              0,
              size.height * (0.86 + i * 0.045),
              size.width,
              size.height * 0.045,
            ),
            Paint()
              ..color = const [
                Color(0xFFD32F2F),
                Colors.white,
                Color(0xFF2E7D32),
              ][i],
          );
        }
        _sun(
          canvas,
          Offset(center.dx, size.height * 0.72),
          r * 0.16,
          const Color(0xFFFFC400),
          rays: 21,
        );
        _label(
          canvas,
          'سڵاو',
          Offset(center.dx, size.height * 0.20),
          r * 0.52,
          const Color(0xFFB71C1C),
        );
        _label(
          canvas,
          'SILAV',
          Offset(center.dx, size.height * 0.80),
          r * 0.17,
          const Color(0xFF2E7D32),
        );
      case FaceKind.kurdishNumerals:
        _ticks(canvas, center, r * 0.94, 60, Colors.white38, r * 0.06, 1.5);
        canvas.drawCircle(
          center,
          r * 0.86,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = accent.withValues(alpha: 0.6),
        );
        const numerals = [
          '١٢',
          '١',
          '٢',
          '٣',
          '٤',
          '٥',
          '٦',
          '٧',
          '٨',
          '٩',
          '١٠',
          '١١',
        ];
        for (var i = 0; i < 12; i++) {
          final angle = -math.pi / 2 + i * math.pi / 6;
          final p =
              center + Offset(math.cos(angle), math.sin(angle)) * r * 0.68;
          _label(
            canvas,
            numerals[i],
            p,
            r * 0.20,
            i == 0 ? accent : Colors.white,
          );
        }
        _hands(canvas, center, r * 0.52, Colors.white, accent);
      case FaceKind.temboor:
        _bgGradient(canvas, rect, const [
          Color(0xFF2E1A0F),
          Color(0xFF5D3317),
          Color(0xFF8D5A2B),
        ]);
        final body = Offset(size.width * 0.38, size.height * 0.72);
        canvas.drawOval(
          Rect.fromCenter(center: body, width: r * 0.85, height: r * 1.05),
          Paint()
            ..shader = RadialGradient(
              center: const Alignment(-0.4, -0.4),
              colors: const [Color(0xFFD7A86E), Color(0xFF8D5A2B)],
            ).createShader(Rect.fromCircle(center: body, radius: r * 0.55)),
        );
        canvas.drawCircle(
          body,
          r * 0.13,
          Paint()..color = const Color(0xFF2E1A0F),
        );
        final neckEnd = Offset(size.width * 0.88, size.height * 0.10);
        canvas.drawLine(
          body + Offset(r * 0.18, -r * 0.4),
          neckEnd,
          Paint()
            ..color = const Color(0xFF6D421F)
            ..strokeWidth = r * 0.11
            ..strokeCap = StrokeCap.round,
        );
        for (var i = -1; i <= 1; i++) {
          canvas.drawLine(
            body + Offset(i * r * 0.05, r * 0.3),
            neckEnd + Offset(i * r * 0.03, 0),
            Paint()
              ..color = const Color(0xFFFFE0B2).withValues(alpha: 0.9)
              ..strokeWidth = 1.6,
          );
        }
        for (var i = 0; i < 3; i++) {
          canvas.drawArc(
            Rect.fromCircle(
              center: Offset(size.width * 0.72, size.height * 0.34),
              radius: r * (0.2 + i * 0.14),
            ),
            -0.7,
            1.4,
            false,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.5
              ..color = accent.withValues(alpha: 0.8 - i * 0.2),
          );
        }
      case FaceKind.kurdishChai:
        _bgGradient(canvas, rect, const [
          Color(0xFF07332F),
          Color(0xFF0B5563),
          Color(0xFF128091),
        ]);
        final glass = Path()
          ..moveTo(center.dx - r * 0.34, size.height * 0.52)
          ..quadraticBezierTo(
            center.dx - r * 0.2,
            size.height * 0.66,
            center.dx - r * 0.26,
            size.height * 0.80,
          )
          ..lineTo(center.dx + r * 0.26, size.height * 0.80)
          ..quadraticBezierTo(
            center.dx + r * 0.2,
            size.height * 0.66,
            center.dx + r * 0.34,
            size.height * 0.52,
          )
          ..close();
        canvas.drawPath(
          glass,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: const [Color(0xFFFFB74D), Color(0xFFB34700)],
            ).createShader(rect),
        );
        canvas.drawPath(
          glass,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = Colors.white.withValues(alpha: 0.85),
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(center.dx, size.height * 0.85),
            width: r * 1.05,
            height: r * 0.2,
          ),
          Paint()..color = Colors.white.withValues(alpha: 0.9),
        );
        for (final dx in [-0.18, 0.0, 0.18]) {
          final steam = Path()
            ..moveTo(center.dx + dx * r, size.height * 0.46)
            ..quadraticBezierTo(
              center.dx + (dx + 0.12) * r,
              size.height * 0.38,
              center.dx + dx * r,
              size.height * 0.30,
            );
          canvas.drawPath(
            steam,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3
              ..strokeCap = StrokeCap.round
              ..color = Colors.white.withValues(alpha: 0.75),
          );
        }
        _label(
          canvas,
          'CHAI',
          Offset(center.dx, size.height * 0.16),
          r * 0.16,
          Colors.white,
        );
      case FaceKind.goldenWheat:
        _bgGradient(canvas, rect, const [
          Color(0xFF3A1C07),
          Color(0xFFB35C1E),
          Color(0xFFFFB300),
        ]);
        _sun(
          canvas,
          Offset(center.dx, size.height * 0.46),
          r * 0.3,
          const Color(0xFFFFE082),
        );
        canvas.drawRect(
          Rect.fromLTWH(0, size.height * 0.66, size.width, size.height * 0.34),
          Paint()..color = const Color(0xFF7A4A12),
        );
        for (var i = 0; i < 15; i++) {
          final x = size.width * (0.05 + 0.065 * i);
          final top = size.height * (0.58 + 0.05 * (i % 3));
          canvas.drawLine(
            Offset(x, size.height),
            Offset(x, top),
            Paint()
              ..color = const Color(0xFFFFD54F)
              ..strokeWidth = 2.6,
          );
          for (var j = 0; j < 4; j++) {
            for (final side in [-1, 1]) {
              canvas.drawOval(
                Rect.fromCenter(
                  center: Offset(x + side * r * 0.05, top + j * r * 0.09),
                  width: r * 0.11,
                  height: r * 0.05,
                ),
                Paint()..color = const Color(0xFFFFECB3),
              );
            }
          }
        }
      // ---- More general faces ----
      case FaceKind.aurora:
        _stars(canvas, size, 60);
        for (var band = 0; band < 3; band++) {
          final path = Path()..moveTo(0, size.height * (0.22 + band * 0.13));
          for (var x = 0; x <= 10; x++) {
            path.lineTo(
              size.width * x / 10,
              size.height *
                  (0.22 + band * 0.13 + 0.07 * math.sin(x * 1.1 + band * 2)),
            );
          }
          path
            ..lineTo(size.width, size.height * (0.42 + band * 0.13))
            ..lineTo(0, size.height * (0.42 + band * 0.13))
            ..close();
          canvas.drawPath(
            path,
            Paint()
              ..color = const [
                Color(0xFF69F0AE),
                Color(0xFF40C4FF),
                Color(0xFFB388FF),
              ][band].withValues(alpha: 0.34)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
          );
        }
        _mountains(canvas, size, 1.0, 0.3, const Color(0xFF020A14), 4);
      case FaceKind.galaxy:
        _stars(canvas, size, 90);
        canvas.save();
        canvas.translate(center.dx, center.dy);
        canvas.rotate(-0.5);
        for (var i = 0; i < 4; i++) {
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset.zero,
              width: r * (1.75 - i * 0.34),
              height: r * (0.72 - i * 0.13),
            ),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = r * 0.13
              ..color = const [
                Color(0xFF7C4DFF),
                Color(0xFF40C4FF),
                Color(0xFFFF6EC7),
                Color(0xFFFFE082),
              ][i].withValues(alpha: 0.5)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
          );
        }
        canvas.restore();
        canvas.drawCircle(
          center,
          r * 0.16,
          Paint()..color = const Color(0xFFFFF9C4),
        );
      case FaceKind.oceanDeep:
        _bgGradient(canvas, rect, const [
          Color(0xFF4FC3F7),
          Color(0xFF0277BD),
          Color(0xFF012A4A),
        ]);
        for (var i = 0; i < 4; i++) {
          final ray = Path()
            ..moveTo(size.width * (0.12 + i * 0.22), 0)
            ..lineTo(size.width * (0.3 + i * 0.22), 0)
            ..lineTo(size.width * (0.48 + i * 0.22), size.height)
            ..lineTo(size.width * (0.3 + i * 0.22), size.height)
            ..close();
          canvas.drawPath(
            ray,
            Paint()..color = Colors.white.withValues(alpha: 0.13),
          );
        }
        for (var i = 0; i < 24; i++) {
          final v = math.sin(i * 53.3) * 43758.5;
          canvas.drawCircle(
            Offset(
              (v - v.floorToDouble()) * size.width,
              size.height * ((i * 37) % 92) / 100,
            ),
            2 + (i % 4) * 1.6,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.6
              ..color = Colors.white.withValues(alpha: 0.65),
          );
        }
      case FaceKind.desertDunes:
        _bgGradient(canvas, rect, const [
          Color(0xFFFFE0B2),
          Color(0xFFFFAB40),
          Color(0xFFB35C1E),
        ]);
        _sun(
          canvas,
          Offset(size.width * 0.74, size.height * 0.2),
          r * 0.2,
          Colors.white,
        );
        for (var i = 0; i < 3; i++) {
          final path = Path()
            ..moveTo(0, size.height * (0.52 + i * 0.15))
            ..quadraticBezierTo(
              size.width * 0.35,
              size.height * (0.36 + i * 0.15),
              size.width,
              size.height * (0.58 + i * 0.15),
            )
            ..lineTo(size.width, size.height)
            ..lineTo(0, size.height)
            ..close();
          canvas.drawPath(
            path,
            Paint()
              ..color = const [
                Color(0xFFFFCC80),
                Color(0xFFFFA726),
                Color(0xFF8D5A2B),
              ][i],
          );
        }
      case FaceKind.forest:
        _bgGradient(canvas, rect, const [
          Color(0xFF0A2018),
          Color(0xFF14532D),
          Color(0xFF1B5E20),
        ]);
        canvas.drawCircle(
          Offset(size.width * 0.8, size.height * 0.16),
          r * 0.14,
          Paint()..color = const Color(0xFFFFF9C4),
        );
        _stars(canvas, size, 36);
        for (var layer = 0; layer < 3; layer++) {
          final base = size.height * (0.62 + layer * 0.16);
          for (var i = 0; i < 7; i++) {
            final x = size.width * (0.04 + i * 0.15 + layer * 0.04);
            final h = size.height * (0.3 - layer * 0.04);
            final pine = Path()
              ..moveTo(x, base - h)
              ..lineTo(x - r * 0.16, base)
              ..lineTo(x + r * 0.16, base)
              ..close();
            canvas.drawPath(
              pine,
              Paint()
                ..color = Color.lerp(
                  const Color(0xFF2E7D32),
                  const Color(0xFF081A10),
                  layer / 2,
                )!,
            );
          }
        }
      case FaceKind.sakura:
        _bgGradient(canvas, rect, const [
          Color(0xFFFCE4EC),
          Color(0xFFF48FB1),
          Color(0xFFAD1457),
        ]);
        canvas.drawLine(
          Offset(-10, size.height * 0.18),
          Offset(size.width * 0.85, size.height * 0.42),
          Paint()
            ..color = const Color(0xFF4E342E)
            ..strokeWidth = r * 0.09
            ..strokeCap = StrokeCap.round,
        );
        for (var i = 0; i < 26; i++) {
          final v = math.sin(i * 71.3) * 43758.5;
          final w = math.sin(i * 39.7) * 12543.1;
          _flower(
            canvas,
            Offset(
              (v - v.floorToDouble()) * size.width,
              (w - w.floorToDouble()) * size.height,
            ),
            r * (0.05 + (i % 3) * 0.02),
            const Color(0xFFFFF0F5),
            const Color(0xFFFF80AB),
          );
        }
      case FaceKind.autumnLeaves:
        _bgGradient(canvas, rect, const [
          Color(0xFF331407),
          Color(0xFF7A2E0E),
          Color(0xFFB35C1E),
        ]);
        for (var i = 0; i < 30; i++) {
          final v = math.sin(i * 61.9) * 43758.5;
          final w = math.sin(i * 23.1) * 12543.1;
          canvas.save();
          canvas.translate(
            (v - v.floorToDouble()) * size.width,
            (w - w.floorToDouble()) * size.height,
          );
          canvas.rotate(i * 0.7);
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset.zero,
              width: r * 0.2,
              height: r * 0.1,
            ),
            Paint()
              ..color = const [
                Color(0xFFFFAB91),
                Color(0xFFFFCC80),
                Color(0xFFEF5350),
                Color(0xFFFF8A65),
              ][i % 4].withValues(alpha: 0.9),
          );
          canvas.restore();
        }
      case FaceKind.winterSnow:
        _bgGradient(canvas, rect, const [
          Color(0xFF90CAF9),
          Color(0xFF5E92C4),
          Color(0xFF35506B),
        ]);
        for (var i = 0; i < 60; i++) {
          final v = math.sin(i * 83.1) * 43758.5;
          canvas.drawCircle(
            Offset(
              (v - v.floorToDouble()) * size.width,
              size.height * ((i * 31) % 88) / 100,
            ),
            1.6 + (i % 3),
            Paint()..color = Colors.white.withValues(alpha: 0.9),
          );
        }
        final pine = Path()
          ..moveTo(size.width * 0.2, size.height * 0.42)
          ..lineTo(size.width * 0.05, size.height * 0.84)
          ..lineTo(size.width * 0.35, size.height * 0.84)
          ..close();
        canvas.drawPath(pine, Paint()..color = const Color(0xFF14532D));
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(center.dx, size.height * 1.04),
            width: size.width * 1.3,
            height: size.height * 0.4,
          ),
          Paint()..color = Colors.white,
        );
      case FaceKind.sunset:
        _bgGradient(canvas, rect, const [
          Color(0xFF2B1055),
          Color(0xFFB83A5E),
          Color(0xFFFF8A3D),
        ]);
        _sun(
          canvas,
          Offset(center.dx, size.height * 0.58),
          r * 0.44,
          const Color(0xFFFFD54F),
        );
        canvas.drawRect(
          Rect.fromLTWH(0, size.height * 0.62, size.width, size.height * 0.38),
          Paint()..color = const Color(0xFF1A2340).withValues(alpha: 0.92),
        );
        for (var i = 0; i < 5; i++) {
          canvas.drawLine(
            Offset(
              size.width * (0.3 - i * 0.03),
              size.height * (0.68 + i * 0.06),
            ),
            Offset(
              size.width * (0.7 + i * 0.03),
              size.height * (0.68 + i * 0.06),
            ),
            Paint()
              ..color = const Color(0xFFFFB74D).withValues(alpha: 0.75)
              ..strokeWidth = 3
              ..strokeCap = StrokeCap.round,
          );
        }
      case FaceKind.marble:
        for (var i = 0; i < 9; i++) {
          final vein = Path()
            ..moveTo(size.width * (i / 8), 0)
            ..quadraticBezierTo(
              size.width * ((i + 2) / 8),
              size.height * 0.4,
              size.width * ((i - 1) / 8),
              size.height,
            );
          canvas.drawPath(
            vein,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = i == 4 ? 2.6 : 1.5
              ..color = i == 4
                  ? const Color(0xFFB7791F).withValues(alpha: 0.8)
                  : const Color(0xFF9E9E9E).withValues(alpha: 0.55),
          );
        }
        canvas.drawCircle(
          center,
          r * 0.8,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..color = accent.withValues(alpha: 0.65),
        );
      case FaceKind.carbonFiber:
        const cols = 8;
        const rows = 11;
        for (var x = 0; x < cols; x++) {
          for (var y = 0; y < rows; y++) {
            canvas.drawRect(
              Rect.fromLTWH(
                x * size.width / cols,
                y * size.height / rows,
                size.width / cols,
                size.height / rows,
              ),
              Paint()
                ..color = (x + y).isEven
                    ? const Color(0xFF1C2128)
                    : const Color(0xFF0B0D10),
            );
          }
        }
        canvas.drawCircle(
          center,
          r * 0.84,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = r * 0.05
            ..color = accent,
        );
        _ticks(canvas, center, r * 0.74, 12, Colors.white70, r * 0.09, 3);
      case FaceKind.goldLuxury:
        _sun(
          canvas,
          center,
          r * 0.3,
          const Color(0xFFFFD700).withValues(alpha: 0.25),
          rays: 24,
        );
        canvas.drawCircle(
          center,
          r * 0.88,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = const Color(0xFFFFD700),
        );
        canvas.drawCircle(
          center,
          r * 0.78,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..color = const Color(0xFFFFD700).withValues(alpha: 0.6),
        );
        _ticks(
          canvas,
          center,
          r * 0.82,
          12,
          const Color(0xFFFFD700),
          r * 0.12,
          3.5,
        );
        _label(
          canvas,
          'MYFaces',
          Offset(center.dx, size.height * 0.24),
          r * 0.15,
          const Color(0xFFFFD700),
        );
      case FaceKind.circuitTech:
        for (var i = 0; i < 14; i++) {
          final y = size.height * (0.08 + 0.065 * i);
          final x0 = size.width * (0.06 + 0.08 * (i % 4));
          final x1 = size.width * (0.55 + 0.09 * (i % 5));
          canvas.drawLine(
            Offset(x0, y),
            Offset(x1, y),
            Paint()
              ..color = accent.withValues(alpha: 0.65)
              ..strokeWidth = 2,
          );
          canvas.drawLine(
            Offset(x1, y),
            Offset(x1, y + size.height * 0.05),
            Paint()
              ..color = accent.withValues(alpha: 0.65)
              ..strokeWidth = 2,
          );
          canvas.drawCircle(
            Offset(x1, y + size.height * 0.05),
            3.5,
            Paint()..color = accent,
          );
          canvas.drawCircle(Offset(x0, y), 3, Paint()..color = Colors.white70);
        }
        canvas.drawCircle(
          center,
          r * 0.6,
          Paint()..color = Colors.black.withValues(alpha: 0.5),
        );
      case FaceKind.aviator:
        _ticks(canvas, center, r * 0.92, 60, Colors.white54, r * 0.06, 1.5);
        _ticks(canvas, center, r * 0.9, 12, Colors.white, r * 0.15, 4);
        final tri = Path()
          ..moveTo(center.dx, center.dy - r * 0.92)
          ..lineTo(center.dx - r * 0.13, center.dy - r * 0.68)
          ..lineTo(center.dx + r * 0.13, center.dy - r * 0.68)
          ..close();
        canvas.drawPath(tri, Paint()..color = accent);
        _label(
          canvas,
          'MYFaces',
          Offset(center.dx, size.height * 0.3),
          r * 0.14,
          Colors.white70,
        );
        _hands(canvas, center, r * 0.86, Colors.white, accent);
      case FaceKind.diver:
        canvas.drawCircle(
          center,
          r * 0.94,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = r * 0.13
            ..color = const Color(0xFF0D47A1),
        );
        _ticks(canvas, center, r * 0.94, 12, Colors.white, r * 0.13, 5);
        for (var i = 0; i < 12; i++) {
          final angle = -math.pi / 2 + i * math.pi / 6;
          canvas.drawCircle(
            center + Offset(math.cos(angle), math.sin(angle)) * r * 0.72,
            i % 3 == 0 ? r * 0.055 : r * 0.04,
            Paint()..color = const Color(0xFFE1F5FE),
          );
        }
        _label(
          canvas,
          '200m',
          Offset(center.dx, size.height * 0.68),
          r * 0.15,
          accent,
        );
        _hands(canvas, center, r * 0.68, Colors.white, accent);
      case FaceKind.bauhaus:
        canvas.drawCircle(
          Offset(size.width * 0.28, size.height * 0.26),
          r * 0.3,
          Paint()..color = const Color(0xFFE53935),
        );
        canvas.drawRect(
          Rect.fromLTWH(
            size.width * 0.58,
            size.height * 0.12,
            r * 0.52,
            r * 0.52,
          ),
          Paint()..color = const Color(0xFF1E5AA8),
        );
        final tri = Path()
          ..moveTo(size.width * 0.24, size.height * 0.86)
          ..lineTo(size.width * 0.5, size.height * 0.6)
          ..lineTo(size.width * 0.76, size.height * 0.86)
          ..close();
        canvas.drawPath(tri, Paint()..color = const Color(0xFFFFC400));
        canvas.drawCircle(
          center,
          r * 0.88,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = const Color(0xFF212121),
        );
        _hands(
          canvas,
          center,
          r * 0.8,
          const Color(0xFF212121),
          const Color(0xFFE53935),
        );
      // ---- Kurdish Cities: illustrated city symbols ----
      case FaceKind.erbilCity:
        _bgGradient(canvas, rect, const [
          Color(0xFF2A1538),
          Color(0xFF8E3B63),
          Color(0xFFFF9E57),
        ]);
        _sun(
          canvas,
          Offset(size.width * 0.18, size.height * 0.3),
          r * 0.14,
          const Color(0xFFFFCC80),
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(center.dx, size.height * 1.04),
            width: size.width * 1.3,
            height: size.height * 0.66,
          ),
          Paint()..color = const Color(0xFF4E342E),
        );
        _citadel(canvas, size, 0.16, 0.5, 0.56);
        // Choli Minaret
        final mx = size.width * 0.84;
        canvas.drawRect(
          Rect.fromLTWH(
            mx,
            size.height * 0.34,
            size.width * 0.045,
            size.height * 0.42,
          ),
          Paint()..color = const Color(0xFFA1887F),
        );
        canvas.drawRect(
          Rect.fromLTWH(
            mx - size.width * 0.025,
            size.height * 0.46,
            size.width * 0.095,
            size.height * 0.035,
          ),
          Paint()..color = const Color(0xFF8D6E63),
        );
        final cap = Path()
          ..moveTo(mx - size.width * 0.02, size.height * 0.34)
          ..lineTo(mx + size.width * 0.022, size.height * 0.24)
          ..lineTo(mx + size.width * 0.065, size.height * 0.34)
          ..close();
        canvas.drawPath(cap, Paint()..color = const Color(0xFF2E7D6B));
        _cityLabel(canvas, size, 'ERBIL · Hewlêr', 'هەولێر');
      case FaceKind.sulaymaniyahCity:
        _bgGradient(canvas, rect, const [
          Color(0xFF101A3A),
          Color(0xFF3F51B5),
          Color(0xFF7E57C2),
        ]);
        _stars(canvas, size, 34);
        canvas.drawCircle(
          Offset(size.width * 0.82, size.height * 0.2),
          r * 0.13,
          Paint()..color = const Color(0xFFFFF9C4),
        );
        _mountains(
          canvas,
          size,
          0.8,
          0.46,
          const Color(0xFF283593),
          4,
          snow: true,
        );
        _cityLights(canvas, size, 0.8);
        _cityLabel(canvas, size, 'SULAYMANIYAH · Silêmanî', 'سلێمانی');
      case FaceKind.duhokCity:
        _bgGradient(canvas, rect, const [
          Color(0xFF81D4FA),
          Color(0xFF29B6F6),
          Color(0xFF0277BD),
        ]);
        _sun(
          canvas,
          Offset(size.width * 0.2, size.height * 0.2),
          r * 0.15,
          const Color(0xFFFFF59D),
        );
        _mountains(canvas, size, 0.58, 0.36, const Color(0xFF1B5E20), 6);
        // Dam wall
        canvas.drawArc(
          Rect.fromCenter(
            center: Offset(center.dx, size.height * 0.42),
            width: size.width * 1.15,
            height: size.height * 0.62,
          ),
          0.25,
          math.pi - 0.5,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = r * 0.16
            ..color = const Color(0xFF90A4AE),
        );
        canvas.drawRect(
          Rect.fromLTWH(0, size.height * 0.68, size.width, size.height * 0.32),
          Paint()..color = const Color(0xFF01579B).withValues(alpha: 0.9),
        );
        for (var i = 0; i < 4; i++) {
          canvas.drawLine(
            Offset(
              size.width * (0.18 + 0.08 * i),
              size.height * (0.76 + 0.06 * i),
            ),
            Offset(
              size.width * (0.62 + 0.08 * i),
              size.height * (0.76 + 0.06 * i),
            ),
            Paint()
              ..color = Colors.white.withValues(alpha: 0.5)
              ..strokeWidth = 2.5
              ..strokeCap = StrokeCap.round,
          );
        }
        _cityLabel(canvas, size, 'DUHOK', 'دهۆک');
      case FaceKind.zakhoCity:
        _bgGradient(canvas, rect, const [
          Color(0xFFFFE0B2),
          Color(0xFF81C784),
          Color(0xFF2E7D32),
        ]);
        _sun(
          canvas,
          Offset(size.width * 0.8, size.height * 0.18),
          r * 0.15,
          const Color(0xFFFFF59D),
        );
        _mountains(canvas, size, 0.52, 0.3, const Color(0xFF33691E), 3);
        // Khabur river
        canvas.drawRect(
          Rect.fromLTWH(0, size.height * 0.72, size.width, size.height * 0.28),
          Paint()..color = const Color(0xFF0277BD),
        );
        // Delal Bridge: great stone arch + deck + piers
        canvas.drawArc(
          Rect.fromCenter(
            center: Offset(center.dx, size.height * 0.78),
            width: size.width * 0.78,
            height: size.height * 0.52,
          ),
          math.pi,
          math.pi,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = r * 0.17
            ..color = const Color(0xFFBCAAA4),
        );
        canvas.drawRect(
          Rect.fromLTWH(
            size.width * 0.04,
            size.height * 0.5,
            size.width * 0.92,
            size.height * 0.055,
          ),
          Paint()..color = const Color(0xFFA1887F),
        );
        for (final x in [0.08, 0.86]) {
          canvas.drawRect(
            Rect.fromLTWH(
              size.width * x,
              size.height * 0.55,
              size.width * 0.07,
              size.height * 0.3,
            ),
            Paint()..color = const Color(0xFF8D6E63),
          );
        }
        for (var i = 0; i < 7; i++) {
          canvas.drawRect(
            Rect.fromLTWH(
              size.width * (0.14 + i * 0.11),
              size.height * 0.515,
              size.width * 0.05,
              size.height * 0.025,
            ),
            Paint()..color = const Color(0xFF6D4C41),
          );
        }
        _cityLabel(canvas, size, 'ZAKHO · Delal Bridge', 'زاخۆ');
      case FaceKind.amediCity:
        _bgGradient(canvas, rect, const [
          Color(0xFF2E1A2E),
          Color(0xFF7B3F61),
          Color(0xFFFFAB91),
        ]);
        _sun(
          canvas,
          Offset(size.width * 0.18, size.height * 0.22),
          r * 0.14,
          const Color(0xFFFFCC80),
        );
        _mountains(canvas, size, 1.0, 0.3, const Color(0xFF2E4A34), 5);
        // Plateau cliff
        final cliff = Path()
          ..moveTo(size.width * 0.22, size.height * 0.5)
          ..lineTo(size.width * 0.78, size.height * 0.5)
          ..lineTo(size.width * 0.66, size.height * 0.96)
          ..lineTo(size.width * 0.34, size.height * 0.96)
          ..close();
        canvas.drawPath(cliff, Paint()..color = const Color(0xFF8D6E63));
        for (var i = 0; i < 5; i++) {
          canvas.drawLine(
            Offset(size.width * (0.3 + i * 0.1), size.height * 0.56),
            Offset(size.width * (0.36 + i * 0.08), size.height * 0.92),
            Paint()
              ..color = const Color(0xFF6D4C41).withValues(alpha: 0.6)
              ..strokeWidth = 3,
          );
        }
        _houses(canvas, size, 0.5, 5);
        // Minaret + gate
        canvas.drawRect(
          Rect.fromLTWH(
            size.width * 0.66,
            size.height * 0.3,
            size.width * 0.04,
            size.height * 0.2,
          ),
          Paint()..color = const Color(0xFFD7CCC8),
        );
        final gate = Path()
          ..moveTo(size.width * 0.4, size.height * 0.5)
          ..lineTo(size.width * 0.4, size.height * 0.42)
          ..quadraticBezierTo(
            size.width * 0.47,
            size.height * 0.36,
            size.width * 0.54,
            size.height * 0.42,
          )
          ..lineTo(size.width * 0.54, size.height * 0.5)
          ..close();
        canvas.drawPath(gate, Paint()..color = const Color(0xFF5D4037));
        _cityLabel(canvas, size, 'AMEDI · Amêdî', 'ئامێدی');
      case FaceKind.akreCity:
        _bgGradient(canvas, rect, const [
          Color(0xFF1E1033),
          Color(0xFF6A1B4D),
          Color(0xFFFF7043),
        ]);
        _stars(canvas, size, 30);
        // Slope
        final slope = Path()
          ..moveTo(0, size.height)
          ..lineTo(0, size.height * 0.78)
          ..lineTo(size.width, size.height * 0.34)
          ..lineTo(size.width, size.height)
          ..close();
        canvas.drawPath(slope, Paint()..color = const Color(0xFF2E1A2E));
        // Houses stepping up the slope
        for (var i = 0; i < 7; i++) {
          final x = size.width * (0.06 + i * 0.13);
          final y = size.height * (0.78 - i * 0.062);
          canvas.drawRect(
            Rect.fromLTWH(
              x,
              y - size.height * 0.07,
              size.width * 0.1,
              size.height * 0.07,
            ),
            Paint()..color = const Color(0xFFEFEBE9),
          );
          canvas.drawRect(
            Rect.fromLTWH(
              x + size.width * 0.035,
              y - size.height * 0.05,
              size.width * 0.03,
              size.height * 0.03,
            ),
            Paint()..color = const Color(0xFFFFE082),
          );
        }
        // Newroz torches climbing the cliff
        for (var i = 0; i < 9; i++) {
          final p = Offset(
            size.width * (0.1 + i * 0.1),
            size.height * (0.66 - i * 0.045),
          );
          canvas.drawCircle(
            p,
            r * 0.075,
            Paint()
              ..color = const Color(0xFFFF8A3D).withValues(alpha: 0.45)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
          );
          final flame = Path()
            ..moveTo(p.dx, p.dy - r * 0.11)
            ..quadraticBezierTo(p.dx + r * 0.06, p.dy, p.dx, p.dy + r * 0.05)
            ..quadraticBezierTo(p.dx - r * 0.06, p.dy, p.dx, p.dy - r * 0.11);
          canvas.drawPath(flame, Paint()..color = const Color(0xFFFFB300));
        }
        _cityLabel(canvas, size, 'AKRE · Newroz Fire', 'ئاکرێ');
      case FaceKind.rawandizCity:
        _bgGradient(canvas, rect, const [
          Color(0xFFB3E5FC),
          Color(0xFF4FC3F7),
          Color(0xFF0D2B3E),
        ]);
        // Canyon walls
        for (final side in [0, 1]) {
          final wall = Path();
          if (side == 0) {
            wall
              ..moveTo(0, 0)
              ..lineTo(size.width * 0.38, size.height * 0.3)
              ..lineTo(size.width * 0.3, size.height)
              ..lineTo(0, size.height)
              ..close();
          } else {
            wall
              ..moveTo(size.width, 0)
              ..lineTo(size.width * 0.62, size.height * 0.3)
              ..lineTo(size.width * 0.7, size.height)
              ..lineTo(size.width, size.height)
              ..close();
          }
          canvas.drawPath(
            wall,
            Paint()
              ..color = side == 0
                  ? const Color(0xFF5D4037)
                  : const Color(0xFF4E342E),
          );
        }
        // Gali Ali Beg waterfall
        for (var i = 0; i < 5; i++) {
          canvas.drawRect(
            Rect.fromLTWH(
              size.width * (0.42 + i * 0.035),
              size.height * 0.34,
              size.width * 0.026,
              size.height * 0.48,
            ),
            Paint()
              ..color = (i.isEven ? Colors.white : const Color(0xFF81D4FA))
                  .withValues(alpha: 0.92),
          );
        }
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(center.dx, size.height * 0.88),
            width: size.width * 0.52,
            height: size.height * 0.16,
          ),
          Paint()..color = const Color(0xFF29B6F6).withValues(alpha: 0.9),
        );
        _cityLabel(canvas, size, 'RAWANDIZ · Gali Ali Beg', 'ڕەواندز');
      case FaceKind.korekCity:
        _bgGradient(canvas, rect, const [
          Color(0xFFB3E5FC),
          Color(0xFF5E92C4),
          Color(0xFF274156),
        ]);
        _sun(
          canvas,
          Offset(size.width * 0.16, size.height * 0.18),
          r * 0.14,
          Colors.white,
        );
        _mountains(
          canvas,
          size,
          0.94,
          0.62,
          const Color(0xFF546E8A),
          11,
          snow: true,
        );
        // Cable lines + cars
        final a = Offset(size.width * 0.06, size.height * 0.86);
        final b = Offset(size.width * 0.82, size.height * 0.3);
        for (final dy in [0.0, 0.035]) {
          canvas.drawLine(
            a + Offset(0, size.height * dy),
            b + Offset(0, size.height * dy),
            Paint()
              ..color = const Color(0xFF263238)
              ..strokeWidth = 2.4,
          );
        }
        for (final t in [0.25, 0.55, 0.85]) {
          final p = Offset.lerp(a, b, t)!;
          canvas.drawLine(
            p,
            p + Offset(0, size.height * 0.05),
            Paint()
              ..color = const Color(0xFF263238)
              ..strokeWidth = 3,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(
                p.dx - size.width * 0.07,
                p.dy + size.height * 0.05,
                size.width * 0.14,
                size.height * 0.09,
              ),
              const Radius.circular(8),
            ),
            Paint()..color = const Color(0xFFD32F2F),
          );
          canvas.drawRect(
            Rect.fromLTWH(
              p.dx - size.width * 0.055,
              p.dy + size.height * 0.065,
              size.width * 0.11,
              size.height * 0.035,
            ),
            Paint()..color = const Color(0xFFB3E5FC),
          );
        }
        _cityLabel(canvas, size, 'KOREK · Teleferic', 'کۆڕەک');
      case FaceKind.kirkukCity:
        _bgGradient(canvas, rect, const [
          Color(0xFF2B1408),
          Color(0xFF7A2E0E),
          Color(0xFFFF8A3D),
        ]);
        _sun(
          canvas,
          Offset(size.width * 0.8, size.height * 0.2),
          r * 0.15,
          const Color(0xFFFFCC80),
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(center.dx, size.height * 1.05),
            width: size.width * 1.35,
            height: size.height * 0.7,
          ),
          Paint()..color = const Color(0xFF6D4C41),
        );
        _citadel(canvas, size, 0.2, 0.44, 0.6);
        // Baba Gurgur eternal flame
        final flameBase = Offset(size.width * 0.78, size.height * 0.86);
        for (final (scale, color) in [
          (1.0, const Color(0xFFFF6D00)),
          (0.68, const Color(0xFFFFB300)),
          (0.4, const Color(0xFFFFF59D)),
        ]) {
          final flame = Path()
            ..moveTo(flameBase.dx, flameBase.dy - r * 0.42 * scale)
            ..quadraticBezierTo(
              flameBase.dx + r * 0.2 * scale,
              flameBase.dy - r * 0.12 * scale,
              flameBase.dx,
              flameBase.dy,
            )
            ..quadraticBezierTo(
              flameBase.dx - r * 0.2 * scale,
              flameBase.dy - r * 0.12 * scale,
              flameBase.dx,
              flameBase.dy - r * 0.42 * scale,
            );
          canvas.drawPath(flame, Paint()..color = color);
        }
        _cityLabel(canvas, size, 'KIRKUK · Baba Gurgur', 'کەرکووک');
      case FaceKind.halabjaCity:
        _bgGradient(canvas, rect, const [
          Color(0xFFC8E6C9),
          Color(0xFF66BB6A),
          Color(0xFF0E2E1F),
        ]);
        _mountains(canvas, size, 0.6, 0.34, const Color(0xFF2E7D32), 3);
        // Ahmad Awa waterfall
        for (var i = 0; i < 4; i++) {
          canvas.drawRect(
            Rect.fromLTWH(
              size.width * (0.44 + i * 0.035),
              size.height * 0.4,
              size.width * 0.026,
              size.height * 0.36,
            ),
            Paint()
              ..color = (i.isEven ? Colors.white : const Color(0xFF81D4FA))
                  .withValues(alpha: 0.95),
          );
        }
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(center.dx, size.height * 0.82),
            width: size.width * 0.56,
            height: size.height * 0.15,
          ),
          Paint()..color = const Color(0xFF29B6F6).withValues(alpha: 0.9),
        );
        // Pomegranate foreground
        final fruit = Offset(size.width * 0.16, size.height * 0.84);
        canvas.drawCircle(
          fruit,
          r * 0.2,
          Paint()..color = const Color(0xFFC62828),
        );
        canvas.drawCircle(
          fruit + Offset(-r * 0.06, -r * 0.06),
          r * 0.06,
          Paint()..color = const Color(0xFFFFCDD2),
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: fruit + Offset(r * 0.14, -r * 0.2),
            width: r * 0.3,
            height: r * 0.11,
          ),
          Paint()..color = const Color(0xFF43A047),
        );
        _cityLabel(canvas, size, 'HALABJA · Ahmad Awa', 'هەڵەبجە');
    }
    if (face.category == FaceCategory.kurdish ||
        face.category == FaceCategory.kurdishCities) {
      _premiumFinish(canvas, size);
    }
  }

  /// Rich depth for Kurdish faces: top glow, vignette and fine grain,
  /// so code-rendered artwork feels premium rather than flat.
  void _premiumFinish(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.75),
          radius: 1.15,
          colors: [
            accent.withValues(alpha: 0.20),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.42),
          ],
          stops: const [0, 0.55, 1],
        ).createShader(rect),
    );
    for (var i = 0; i < 260; i++) {
      final v1 = math.sin(i * 127.1) * 43758.5453;
      final v2 = math.sin(i * 311.7) * 12543.123;
      canvas.drawCircle(
        Offset(
          (v1 - v1.floorToDouble()) * size.width,
          (v2 - v2.floorToDouble()) * size.height,
        ),
        0.9,
        Paint()
          ..color = (i.isEven ? Colors.white : Colors.black).withValues(
            alpha: 0.05,
          ),
      );
    }
    canvas.drawRect(
      Rect.fromLTWH(0, size.height * 0.82, size.width, size.height * 0.18),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.35)],
        ).createShader(rect),
    );
  }

  /// City name in English + Sorani at the top of a city face.
  void _cityLabel(Canvas canvas, Size size, String english, String sorani) {
    final r = size.width / 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          size.width * 0.08,
          size.height * 0.045,
          size.width * 0.84,
          size.height * 0.145,
        ),
        Radius.circular(r * 0.09),
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.38),
    );
    _label(
      canvas,
      english,
      Offset(size.width / 2, size.height * 0.095),
      r * 0.145,
      Colors.white,
    );
    _label(
      canvas,
      sorani,
      Offset(size.width / 2, size.height * 0.155),
      r * 0.17,
      const Color(0xFFFFE082),
    );
  }

  /// A citadel wall with towers and lit windows. [left]/[width] are
  /// fractions of the face width; [baseY] is where the wall sits.
  void _citadel(
    Canvas canvas,
    Size size,
    double left,
    double width,
    double baseY,
  ) {
    final wall = Paint()..color = const Color(0xFF8D6E63);
    canvas.drawRect(
      Rect.fromLTWH(
        size.width * left,
        size.height * (baseY - 0.16),
        size.width * width,
        size.height * 0.16,
      ),
      wall,
    );
    for (var t = 0; t < 3; t++) {
      final x = size.width * (left + t * width / 2.4);
      canvas.drawRect(
        Rect.fromLTWH(
          x,
          size.height * (baseY - 0.26),
          size.width * 0.11,
          size.height * 0.26,
        ),
        wall,
      );
      for (var i = 0; i < 3; i++) {
        canvas.drawRect(
          Rect.fromLTWH(
            x + i * size.width * 0.04,
            size.height * (baseY - 0.285),
            size.width * 0.024,
            size.height * 0.028,
          ),
          wall,
        );
      }
    }
    for (var i = 0; i < 10; i++) {
      canvas.drawRect(
        Rect.fromLTWH(
          size.width * (left + 0.04 + 0.045 * (i % 5) * (width / 0.5)),
          size.height * (baseY - 0.2 + 0.07 * (i ~/ 5)),
          size.width * 0.018,
          size.height * 0.028,
        ),
        Paint()..color = const Color(0xFFFFE082),
      );
    }
  }

  void _houses(Canvas canvas, Size size, double baseY, int count) {
    for (var i = 0; i < count; i++) {
      final x = size.width * (0.26 + i * 0.11);
      canvas.drawRect(
        Rect.fromLTWH(
          x,
          size.height * (baseY - 0.07),
          size.width * 0.09,
          size.height * 0.07,
        ),
        Paint()..color = const Color(0xFFEFEBE9),
      );
      canvas.drawRect(
        Rect.fromLTWH(
          x - 2,
          size.height * (baseY - 0.085),
          size.width * 0.09 + 4,
          size.height * 0.018,
        ),
        Paint()..color = const Color(0xFF6D4C41),
      );
      canvas.drawRect(
        Rect.fromLTWH(
          x + size.width * 0.032,
          size.height * (baseY - 0.05),
          size.width * 0.026,
          size.height * 0.026,
        ),
        Paint()..color = const Color(0xFFFFE082),
      );
    }
  }

  void _cityLights(Canvas canvas, Size size, double topY) {
    canvas.drawRect(
      Rect.fromLTWH(
        0,
        size.height * topY,
        size.width,
        size.height * (1 - topY),
      ),
      Paint()..color = const Color(0xFF0B1026),
    );
    for (var i = 0; i < 9; i++) {
      final x = size.width * (0.04 + i * 0.11);
      final h = size.height * (0.06 + 0.03 * ((i * 37) % 3));
      canvas.drawRect(
        Rect.fromLTWH(
          x,
          size.height * topY + size.height * 0.14 - h,
          size.width * 0.085,
          h + size.height * 0.06,
        ),
        Paint()..color = const Color(0xFF1A2340),
      );
      for (var j = 0; j < 4; j++) {
        canvas.drawRect(
          Rect.fromLTWH(
            x + size.width * (0.015 + 0.03 * (j % 2)),
            size.height * topY + size.height * (0.1 + 0.035 * (j ~/ 2)),
            size.width * 0.016,
            size.height * 0.02,
          ),
          Paint()..color = const Color(0xFFFFE082),
        );
      }
    }
  }

  void _bgGradient(Canvas canvas, Rect rect, List<Color> colors) {
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
        ).createShader(rect),
    );
  }

  void _sun(
    Canvas canvas,
    Offset center,
    double radius,
    Color color, {
    int rays = 0,
  }) {
    if (rays > 0) {
      for (var i = 0; i < rays; i++) {
        final angle = i / rays * math.pi * 2;
        canvas.drawLine(
          center + Offset(math.cos(angle), math.sin(angle)) * radius * 1.12,
          center + Offset(math.cos(angle), math.sin(angle)) * radius * 1.5,
          Paint()
            ..color = color
            ..strokeWidth = radius * 0.09
            ..strokeCap = StrokeCap.round,
        );
      }
    }
    canvas.drawCircle(
      center,
      radius * 1.25,
      Paint()
        ..color = color.withValues(alpha: 0.3)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );
    canvas.drawCircle(center, radius, Paint()..color = color);
  }

  /// A jagged mountain silhouette whose peaks reach [peak] of the height
  /// and whose base sits at [baseY] of the height.
  void _mountains(
    Canvas canvas,
    Size size,
    double baseY,
    double peak,
    Color color,
    int seed, {
    bool snow = false,
  }) {
    final path = Path()..moveTo(0, size.height * baseY);
    const segments = 6;
    final peaks = <Offset>[];
    for (var i = 0; i <= segments; i++) {
      final x = size.width * i / segments;
      final h = peak * (0.45 + 0.55 * ((i * seed * 37) % 10) / 10);
      final y = size.height * (baseY - h);
      peaks.add(Offset(x, y));
      path.lineTo(x, y);
      if (i < segments) {
        path.lineTo(
          size.width * (i + 0.5) / segments,
          size.height * (baseY - peak * 0.28),
        );
      }
    }
    path
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
    if (snow) {
      for (final p in peaks) {
        if (p.dy < size.height * (baseY - peak * 0.72)) {
          final cap = Path()
            ..moveTo(p.dx - size.width * 0.045, p.dy + size.height * 0.045)
            ..lineTo(p.dx, p.dy)
            ..lineTo(p.dx + size.width * 0.045, p.dy + size.height * 0.045)
            ..lineTo(p.dx + size.width * 0.015, p.dy + size.height * 0.03)
            ..lineTo(p.dx - size.width * 0.015, p.dy + size.height * 0.055)
            ..close();
          canvas.drawPath(cap, Paint()..color = Colors.white);
        }
      }
    }
  }

  void _flower(
    Canvas canvas,
    Offset center,
    double radius,
    Color petal,
    Color middle,
  ) {
    for (var i = 0; i < 6; i++) {
      final angle = i / 6 * math.pi * 2;
      canvas.drawCircle(
        center + Offset(math.cos(angle), math.sin(angle)) * radius * 0.75,
        radius * 0.62,
        Paint()..color = petal,
      );
    }
    canvas.drawCircle(center, radius * 0.5, Paint()..color = middle);
  }

  void _diamond(Canvas canvas, Offset center, double radius, Color color) {
    final path = Path()
      ..moveTo(center.dx, center.dy - radius)
      ..lineTo(center.dx + radius * 0.72, center.dy)
      ..lineTo(center.dx, center.dy + radius)
      ..lineTo(center.dx - radius * 0.72, center.dy)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  void _label(
    Canvas canvas,
    String text,
    Offset center,
    double fontSize,
    Color color,
  ) {
    // Export: no clock numerals or fake numeric data (e.g. Kurdish
    // numerals, diver '200m'). Artwork words (city names, MYFaces) stay.
    if (forExport &&
        RegExp(r'[0-9\u0660-\u0669\u06F0-\u06F9]').hasMatch(text)) {
      return;
    }
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.5,
          fontFamilyFallback: const ['NotoSansArabic'],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      center - Offset(painter.width / 2, painter.height / 2),
    );
  }

  void _stars(Canvas canvas, Size size, int count) {
    for (var i = 0; i < count; i++) {
      final v1 = math.sin(i * 127.1) * 43758.5453;
      final v2 = math.sin(i * 311.7) * 12543.123;
      final x = (v1 - v1.floorToDouble()) * size.width;
      final y = (v2 - v2.floorToDouble()) * size.height;
      canvas.drawCircle(
        Offset(x, y),
        i % 7 == 0 ? 2.2 : 1.2,
        Paint()..color = Colors.white.withValues(alpha: 0.55),
      );
    }
  }

  void _ticks(
    Canvas canvas,
    Offset center,
    double radius,
    int count,
    Color color,
    double length,
    double width,
  ) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < count; i++) {
      final angle = i / count * math.pi * 2 - math.pi / 2;
      final outer = center + Offset(math.cos(angle), math.sin(angle)) * radius;
      final inner =
          center + Offset(math.cos(angle), math.sin(angle)) * (radius - length);
      canvas.drawLine(inner, outer, paint);
    }
  }

  void _hands(
    Canvas canvas,
    Offset center,
    double radius,
    Color handColor,
    Color secondColor,
  ) {
    if (forExport) return; // watch draws its own hands
    final hourAngle =
        ((now.hour % 12) + now.minute / 60) / 12 * math.pi * 2 - math.pi / 2;
    final minuteAngle =
        (now.minute + now.second / 60) / 60 * math.pi * 2 - math.pi / 2;
    final secondAngle = now.second / 60 * math.pi * 2 - math.pi / 2;

    void hand(double angle, double length, double width, Color color) {
      canvas.drawLine(
        center,
        center + Offset(math.cos(angle), math.sin(angle)) * length,
        Paint()
          ..color = color
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round,
      );
    }

    hand(hourAngle, radius * 0.52, radius * 0.075, handColor);
    hand(minuteAngle, radius * 0.78, radius * 0.055, handColor);
    hand(secondAngle, radius * 0.86, radius * 0.022, secondColor);
    canvas.drawCircle(center, radius * 0.055, Paint()..color = secondColor);
    canvas.drawCircle(center, radius * 0.028, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_FacePainter oldDelegate) =>
      oldDelegate.face != face ||
      oldDelegate.accent != accent ||
      oldDelegate.now != now ||
      oldDelegate.forExport != forExport;
}

// ---------------------------------------------------------------------------
// Detail / customizer
// ---------------------------------------------------------------------------

class FaceDetailPage extends StatefulWidget {
  const FaceDetailPage({
    super.key,
    required this.face,
    required this.isFavorite,
    required this.onToggleFavorite,
    required this.onSaveDesign,
    this.design,
  });

  final WatchFaceStyle face;
  final bool isFavorite;
  final VoidCallback onToggleFavorite;
  final ValueChanged<SavedDesign> onSaveDesign;

  /// When reopening a saved design, its customization is restored.
  final SavedDesign? design;

  @override
  State<FaceDetailPage> createState() => _FaceDetailPageState();
}

class _FaceDetailPageState extends State<FaceDetailPage> {
  /// Native iOS bridge implemented in ios/Runner/WatchFaceChannel.swift.
  /// On web/Android there is no handler, which we handle gracefully.
  static const MethodChannel _channel = MethodChannel('myfaces/clockkit');

  late Color _accent;
  late Color _bandColor;
  late Color _caseColor;
  bool _alwaysOnDim = false;
  late bool _isFavorite;
  DateTime _now = DateTime.now();
  Timer? _timer;
  bool? _watchPaired;
  bool _adding = false;
  bool _exporting = false;
  bool _hasWatchfaceFile = false;
  Set<String> _bundledNames = {};
  final GlobalKey _faceExportKey = GlobalKey();

  late final Set<Complication> _complications;

  static const _bandOptions = [
    Color(0xFF1C1C22),
    Color(0xFF7C4DFF),
    Color(0xFF0061A4),
    Color(0xFF00A676),
    Color(0xFFFF7A59),
    Color(0xFFFF5C8A),
    Color(0xFFF5F0E6),
    Color(0xFF8D6E63),
  ];

  static const _caseOptions = [
    Color(0xFF2A2A32),
    Color(0xFFC0C4CC),
    Color(0xFFD4AF37),
    Color(0xFF3E5C76),
    Color(0xFF7A2E2E),
  ];

  bool get _isNativeIOS =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    final design = widget.design;
    _accent = design == null ? widget.face.accent : Color(design.accentValue);
    _bandColor = design == null
        ? const Color(0xFF1C1C22)
        : Color(design.bandValue);
    _caseColor = design == null
        ? const Color(0xFF2A2A32)
        : Color(design.caseValue);
    _complications = design == null
        ? {Complication.heartRate, Complication.weather}
        : Complication.values
              .where((c) => design.complications.contains(c.name))
              .toSet();
    _isFavorite = widget.isFavorite;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    _checkPairedWatch();
    _checkBundledWatchface();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _checkPairedWatch() async {
    if (!_isNativeIOS) return;
    try {
      final paired = await _channel.invokeMethod<bool>('isWatchPaired');
      if (mounted) setState(() => _watchPaired = paired);
    } on MissingPluginException {
      // Native bridge not registered (should not happen on iOS builds).
    } on PlatformException {
      // Leave status unknown; the Add button explains the situation.
    }
  }

  /// Ask native iOS which real .watchface files are in the bundle.
  /// Automatic: adding a new face-id.watchface file is enough,
  /// no code change. Non-iOS / missing bridge = no file.
  Future<void> _checkBundledWatchface() async {
    if (!_isNativeIOS) return;
    try {
      final names = await _channel.invokeListMethod<String>(
        'bundledWatchFaces',
      );
      if (mounted) {
        setState(() {
          _bundledNames = (names ?? []).toSet();
          _hasWatchfaceFile = _bundledNames.contains(widget.face.id);
        });
      }
    } on MissingPluginException {
      // No native bridge in this build.
    } on PlatformException {
      // Leave hidden; photo route remains available.
    }
  }

  Future<void> _addToAppleWatch([String? faceFileId]) async {
    if (!_isNativeIOS) {
      await _showInfoDialog(
        title: 'Open on your iPhone',
        body:
            'Adding a face works from the iPhone app with a paired Apple '
            'Watch. This preview is running on '
            '${kIsWeb ? 'the web' : 'a non-iOS device'}, so there is no '
            'watch to send “${widget.face.name}” to yet.\n\n'
            'When you publish the iOS build, this button calls Apple\'s '
            'ClockKit to add the bundled .watchface file to the Watch app.',
      );
      return;
    }

    setState(() => _adding = true);
    try {
      final added = await _channel.invokeMethod<bool>('addWatchFace', {
        'name': faceFileId ?? widget.face.id,
      });
      if (!mounted) return;
      if (added == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '“${widget.face.name}” was sent to the Watch app. '
              'Confirm there to add it to your watch.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      final details = e.details;
      await _showInfoDialog(
        title: 'Could not add this face',
        body:
            '${e.message ?? 'ClockKit could not add this face.'}\n\n'
            'Error domain: '
            '${details is Map ? details['domain'] : e.code}\n'
            'Error code: '
            '${details is Map ? details['code'] : e.code}\n'
            'Message: ${e.message ?? '(none)'}',
      );
    } on MissingPluginException {
      if (!mounted) return;
      await _showInfoDialog(
        title: 'Native bridge unavailable',
        body:
            'The iOS ClockKit bridge is not registered in this build. '
            'Check WatchFaceChannel.swift in ios/Runner.',
      );
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  void _randomize() {
    final random = math.Random();
    setState(() {
      _accent = widget.face.palette[random.nextInt(widget.face.palette.length)];
      _bandColor = _bandOptions[random.nextInt(_bandOptions.length)];
      _caseColor = _caseOptions[random.nextInt(_caseOptions.length)];
      _complications
        ..clear()
        ..addAll(Complication.values.where((_) => random.nextBool()));
    });
  }

  void _reset() {
    setState(() {
      _accent = widget.face.accent;
      _bandColor = const Color(0xFF1C1C22);
      _caseColor = const Color(0xFF2A2A32);
      _alwaysOnDim = false;
      _complications
        ..clear()
        ..addAll({Complication.heartRate, Complication.weather});
    });
  }

  Future<void> _saveDesign() async {
    final controller = TextEditingController(
      text: widget.design?.name ?? 'My ${widget.face.name}',
    );
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Save to My Collection'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Design name'),
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty || !mounted) return;
    widget.onSaveDesign(
      SavedDesign(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: name.trim(),
        faceId: widget.face.id,
        accentValue: _accent.toARGB32(),
        bandValue: _bandColor.toARGB32(),
        caseValue: _caseColor.toARGB32(),
        complications: _complications.map((c) => c.name).toList(),
        createdAt: DateTime.now(),
      ),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Saved “${name.trim()}” to My Collection.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _saveFacePhotoForWatch() async {
    setState(() => _exporting = true);
    try {
      final bytes = await captureFacePhotoPng(_faceExportKey);
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              bytes,
              name: '${widget.face.id}-watch-face.png',
              mimeType: 'image/png',
            ),
          ],
          text:
              'Save this photo, then open Watch app > Face Gallery > '
              'Photos > choose this photo > Add.',
        ),
      );
      if (!mounted) return;
      await _showPhotoFaceInstructions();
    } catch (e) {
      if (!mounted) return;
      await _showInfoDialog(
        title: 'Could not save face photo',
        body: 'Please try again. Error: $e',
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _showPhotoFaceInstructions() {
    return _showInfoDialog(
      title: 'Add this face to Apple Watch',
      body:
          '1. In the share menu, tap Save Image. The face photo is now '
          'in Photos.\n\n'
          '2. Open the Watch app on your iPhone.\n\n'
          '3. Tap Face Gallery, then Photos.\n\n'
          '4. Choose the face photo you saved.\n\n'
          '5. Tap Add. The face goes to your Apple Watch.\n\n'
          'Apple does not allow apps to add a real custom face directly, '
          'so the Photos face is the working way.',
    );
  }

  Future<void> _showInfoDialog({required String title, required String body}) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(body)),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final face = widget.face;

    final preview = Stack(
      clipBehavior: Clip.none,
      children: [
        // Export render: artwork only at watch aspect ratio (0.82),
        // captured by _saveFacePhotoForWatch. It must be PAINTED to
        // capture, so no Offstage/Visibility(visible:false): it is
        // positioned far off-screen instead, painted but not visible.
        Positioned(
          left: -2000,
          top: 0,
          width: 410,
          height: 500,
          child: RepaintBoundary(
            key: _faceExportKey,
            child: WatchFacePreview(
              face: face,
              accent: _accent,
              now: _now,
              complications: const {},
              forExport: true,
            ),
          ),
        ),
        Column(
          children: [
            _WatchMockup(
              face: face,
              accent: _accent,
              bandColor: _bandColor,
              caseColor: _caseColor,
              dimmed: _alwaysOnDim,
              now: _now,
              complications: _complications,
            ),
            const SizedBox(height: 14),
            if (_isNativeIOS && _watchPaired != null)
              Chip(
                avatar: Icon(
                  _watchPaired! ? Icons.watch : Icons.watch_off_outlined,
                  size: 18,
                ),
                label: Text(
                  _watchPaired!
                      ? 'Apple Watch paired'
                      : 'No paired Apple Watch found',
                ),
              ),
          ],
        ),
      ],
    );

    final controls = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    face.name,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    face.category.label,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            IconButton.filledTonal(
              tooltip: _isFavorite ? 'Remove favorite' : 'Add favorite',
              icon: Icon(
                _isFavorite ? Icons.favorite : Icons.favorite_border,
                color: _isFavorite ? const Color(0xFFFF5C8A) : null,
              ),
              onPressed: () {
                setState(() => _isFavorite = !_isFavorite);
                widget.onToggleFavorite();
              },
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          face.description,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 28),
        Text(
          'Accent color',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 14,
          runSpacing: 14,
          children: [
            for (final color in face.palette)
              InkWell(
                borderRadius: BorderRadius.circular(99),
                onTap: () => setState(() => _accent = color),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _accent == color
                          ? theme.colorScheme.onSurface
                          : theme.colorScheme.outlineVariant,
                      width: _accent == color ? 3 : 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: color.withValues(alpha: 0.45),
                        blurRadius: _accent == color ? 16 : 6,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: _accent == color
                      ? Icon(
                          Icons.check,
                          color: color.computeLuminance() > 0.6
                              ? Colors.black
                              : Colors.white,
                        )
                      : null,
                ),
              ),
          ],
        ),
        const SizedBox(height: 28),
        Text(
          'Band color',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 14),
        _ColorSwatchRow(
          colors: _bandOptions,
          selected: _bandColor,
          onSelected: (color) => setState(() => _bandColor = color),
        ),
        const SizedBox(height: 24),
        Text(
          'Case color',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 14),
        _ColorSwatchRow(
          colors: _caseOptions,
          selected: _caseColor,
          onSelected: (color) => setState(() => _caseColor = color),
        ),
        const SizedBox(height: 20),
        Card(
          child: SwitchListTile(
            secondary: const Icon(Icons.nightlight_outlined),
            title: const Text('Always-on dim preview'),
            subtitle: const Text('See how the face looks dimmed on the wrist.'),
            value: _alwaysOnDim,
            onChanged: (value) => setState(() => _alwaysOnDim = value),
          ),
        ),
        const SizedBox(height: 30),
        Text(
          'Complications',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Preview only here. On a real watch these come from apps '
          'with a valid App Store ID.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 14),
        Card(
          child: Column(
            children: [
              for (var i = 0; i < Complication.values.length; i++) ...[
                if (i > 0) const Divider(height: 1, indent: 20, endIndent: 20),
                SwitchListTile(
                  secondary: Icon(Complication.values[i].icon),
                  title: Text(Complication.values[i].label),
                  subtitle: Text(
                    'Sample value: ${Complication.values[i].sampleValue}',
                  ),
                  value: _complications.contains(Complication.values[i]),
                  onChanged: (enabled) {
                    setState(() {
                      if (enabled) {
                        _complications.add(Complication.values[i]);
                      } else {
                        _complications.remove(Complication.values[i]);
                      }
                    });
                  },
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 26),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            OutlinedButton.icon(
              onPressed: _randomize,
              icon: const Icon(Icons.shuffle),
              label: const Text('Randomize'),
            ),
            OutlinedButton.icon(
              onPressed: _reset,
              icon: const Icon(Icons.restart_alt),
              label: const Text('Reset'),
            ),
            FilledButton.tonalIcon(
              onPressed: _saveDesign,
              icon: const Icon(Icons.bookmark_add_outlined),
              label: const Text('Save design'),
            ),
          ],
        ),
        const SizedBox(height: 22),
        if (_hasWatchfaceFile) ...[
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _adding ? null : _addToAppleWatch,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 18),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                textStyle: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              icon: _adding
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    )
                  : const Icon(Icons.watch_outlined),
              label: const Text('Add to Apple Watch'),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Note: color and complication changes you make here are '
            'not sent by "Add to Apple Watch". It adds the ready-made '
            'face file exactly as it is. Customize it after adding, '
            'in the Watch app.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          // Ready-made complication presets (Photos face top/bottom slots,
          // like Calendar/Weather/Activity in real shared .watchface files).
          for (final preset in const [
            ('info', 'Add with Calendar + Weather'),
            ('activity', 'Add with Weather + Activity rings'),
          ])
            if (_bundledNames.contains('${widget.face.id}-${preset.$1}')) ...[
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _adding
                      ? null
                      : () =>
                            _addToAppleWatch('${widget.face.id}-${preset.$1}'),
                  icon: const Icon(Icons.watch_outlined),
                  label: Text(preset.$2),
                ),
              ),
              const SizedBox(height: 10),
            ],
          Text(
            'Photos faces have top and bottom complication slots. '
            'Chronograph, Meridian and Infograph are Apple clock styles '
            'with their own slots (Activity, Weather, Timer and more); '
            'customize those in the Watch app after adding.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
        ],
        SizedBox(
          width: double.infinity,
          child: _hasWatchfaceFile
              ? OutlinedButton.icon(
                  onPressed: _exporting ? null : _saveFacePhotoForWatch,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  icon: const Icon(Icons.photo_outlined),
                  label: const Text('Save face photo for Apple Watch'),
                )
              : FilledButton.icon(
                  onPressed: _exporting ? null : _saveFacePhotoForWatch,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  icon: _exporting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        )
                      : const Icon(Icons.watch_outlined),
                  label: const Text('Save face photo for Apple Watch'),
                ),
        ),
        const SizedBox(height: 10),
        Text(
          'Save the photo, then Watch app > Face Gallery > Photos > '
          'choose the photo > Add. The saved image is artwork only '
          '(no case, band, hands or clock digits) so it fits the '
          'watch screen and the watch shows the real time on top.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Not affiliated with Apple Inc. Apple Watch is a trademark '
          'of Apple Inc.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );

    return Scaffold(
      appBar: AppBar(title: Text(face.name)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 860) {
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 40),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 340, child: preview),
                      const SizedBox(width: 44),
                      Expanded(child: controls),
                    ],
                  ),
                );
              }
              return ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 320),
                      child: preview,
                    ),
                  ),
                  const SizedBox(height: 30),
                  controls,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// A watch mockup: band, case, crown and the live face inside.
class _WatchMockup extends StatelessWidget {
  const _WatchMockup({
    required this.face,
    required this.accent,
    required this.now,
    required this.complications,
    this.bandColor = const Color(0xFF1C1C22),
    this.caseColor = const Color(0xFF2A2A32),
    this.dimmed = false,
  });

  final WatchFaceStyle face;
  final Color accent;
  final DateTime now;
  final Set<Complication> complications;
  final Color bandColor;
  final Color caseColor;

  /// Always-on display simulation: the face is shown dimmed.
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final bandColors = [bandColor, Color.lerp(bandColor, Colors.black, 0.45)!];

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final bandWidth = w * 0.62;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: bandWidth,
              height: w * 0.27,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: bandColors.reversed.toList(),
                ),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
              ),
            ),
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  padding: EdgeInsets.all(w * 0.035),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color.lerp(caseColor, Colors.white, 0.35)!,
                        caseColor,
                        Color.lerp(caseColor, Colors.black, 0.35)!,
                      ],
                    ),
                    borderRadius: BorderRadius.circular(w * 0.34),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.45),
                        blurRadius: 34,
                        offset: const Offset(0, 18),
                      ),
                    ],
                  ),
                  child: Stack(
                    children: [
                      WatchFacePreview(
                        face: face,
                        accent: accent,
                        now: now,
                        complications: complications,
                      ),
                      if (dimmed)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.62),
                                borderRadius: BorderRadius.circular(w * 0.30),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                // Digital crown
                Positioned(
                  right: -w * 0.028,
                  top: w * 0.30,
                  child: Container(
                    width: w * 0.045,
                    height: w * 0.17,
                    decoration: BoxDecoration(
                      color: Color.lerp(caseColor, Colors.white, 0.3),
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
                // Side button
                Positioned(
                  right: -w * 0.018,
                  top: w * 0.55,
                  child: Container(
                    width: w * 0.03,
                    height: w * 0.24,
                    decoration: BoxDecoration(
                      color: Color.lerp(caseColor, Colors.black, 0.15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
              ],
            ),
            Container(
              width: bandWidth,
              height: w * 0.27,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: bandColors,
                ),
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(28),
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (var i = 0; i < 3; i++)
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.35),
                        shape: BoxShape.circle,
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// About / Settings
// ---------------------------------------------------------------------------

class AboutPage extends StatelessWidget {
  const AboutPage({
    super.key,
    required this.data,
    required this.onDataChanged,
    required this.onThemeModeChanged,
  });

  final AppData data;
  final VoidCallback onDataChanged;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    Widget sectionTitle(String text) => Padding(
      padding: const EdgeInsets.only(top: 30, bottom: 14),
      child: Text(
        text,
        style: theme.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
      ),
    );

    Widget step(int number, String title, String body) => Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 17,
            backgroundColor: scheme.primaryContainer,
            child: Text(
              '$number',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: scheme.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  body,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 40),
          children: [
            Text(
              'Settings',
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -0.6,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'MYFaces — ${kWatchFaces.length} original styles to preview, '
              'customize and add to your watch.',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            sectionTitle('Appearance'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Theme',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Dark looks best for watch faces, but light is '
                      'there when you want it.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<ThemeMode>(
                        segments: const [
                          ButtonSegment(
                            value: ThemeMode.system,
                            icon: Icon(Icons.phone_android_outlined),
                            label: Text('System'),
                          ),
                          ButtonSegment(
                            value: ThemeMode.light,
                            icon: Icon(Icons.light_mode_outlined),
                            label: Text('Light'),
                          ),
                          ButtonSegment(
                            value: ThemeMode.dark,
                            icon: Icon(Icons.dark_mode_outlined),
                            label: Text('Dark'),
                          ),
                        ],
                        selected: {data.themeMode},
                        onSelectionChanged: (selection) {
                          onThemeModeChanged(selection.first);
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            sectionTitle('App accent color'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: _ColorSwatchRow(
                  colors: const [
                    Color(0xFF7C4DFF),
                    Color(0xFF0061A4),
                    Color(0xFF006A60),
                    Color(0xFF386A20),
                    Color(0xFF9C4221),
                    Color(0xFF984061),
                  ],
                  selected: data.seedColor,
                  onSelected: (color) {
                    data.seedColor = color;
                    onDataChanged();
                  },
                ),
              ),
            ),
            sectionTitle('Clock & language'),
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    secondary: const Icon(Icons.schedule_outlined),
                    title: const Text('24-hour clock'),
                    subtitle: Text(
                      data.use24HourClock
                          ? 'Showing 24-hour time (14:30)'
                          : 'Showing 12-hour time (2:30)',
                    ),
                    value: data.use24HourClock,
                    onChanged: (value) {
                      data.use24HourClock = value;
                      onDataChanged();
                    },
                  ),
                  const Divider(height: 1, indent: 20, endIndent: 20),
                  const ListTile(
                    leading: Icon(Icons.language_outlined),
                    title: Text('Language'),
                    subtitle: Text(
                      'English — Arabic and Kurdish are planned '
                      'for a future update.',
                    ),
                    trailing: Chip(label: Text('EN')),
                  ),
                ],
              ),
            ),
            sectionTitle('MYFaces Pro'),
            Card(
              child: ListTile(
                leading: const Icon(Icons.workspace_premium_outlined),
                title: const Text('Go Pro'),
                subtitle: const Text(
                  'Unlock every style, unlimited saved designs '
                  'and future face packs.',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const ProPage()),
                  );
                },
              ),
            ),
            sectionTitle('Privacy'),
            Card(
              child: Column(
                children: [
                  const ListTile(
                    leading: Icon(Icons.lock_outline),
                    title: Text('Your data stays on this device'),
                    subtitle: Text(
                      'Favorites, saved designs and settings are '
                      'stored locally. MYFaces has no account, no '
                      'analytics and no ads, and collects no data.',
                    ),
                  ),
                  const Divider(height: 1, indent: 20, endIndent: 20),
                  ListTile(
                    leading: const Icon(Icons.replay_outlined),
                    title: const Text('Replay welcome tour'),
                    subtitle: const Text('See the MYFaces introduction again.'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      data.onboardingSeen = false;
                      onDataChanged();
                    },
                  ),
                ],
              ),
            ),
            sectionTitle('How faces get on your watch'),
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 4),
                child: Column(
                  children: [
                    step(
                      1,
                      'Pick and customize a face',
                      'Choose a style in the gallery, set its accent '
                          'color and complications.',
                    ),
                    step(
                      2,
                      'Tap “Save face photo for Apple Watch”',
                      'Tap Save Image in the share menu. The face '
                          'photo goes to Photos on your iPhone.',
                    ),
                    step(
                      3,
                      'Open Watch app > Face Gallery > Photos',
                      'Choose the saved face photo, then tap Add. '
                          'The face goes to your Apple Watch.',
                    ),
                    step(
                      4,
                      'Designs with a ready-made face file',
                      'Those show an “Add to Apple Watch” button. '
                          'Color and complication changes here are '
                          'not sent by that button; customize in '
                          'the Watch app after adding.',
                    ),
                  ],
                ),
              ),
            ),
            sectionTitle('For the developer (mohammed)'),
            Card(
              child: Column(
                children: [
                  const ListTile(
                    leading: Icon(Icons.rocket_launch_outlined),
                    title: Text('Ready to publish later'),
                    subtitle: Text(
                      'See PUBLISHING.md in the project for the full '
                      'App Store checklist.',
                    ),
                  ),
                  const Divider(height: 1, indent: 20, endIndent: 20),
                  const ListTile(
                    leading: Icon(Icons.badge_outlined),
                    title: Text('Bundle ID placeholder'),
                    subtitle: Text(
                      'com.mohammed.myfaces — confirm or change it '
                      'before registering in App Store Connect.',
                    ),
                  ),
                  const Divider(height: 1, indent: 20, endIndent: 20),
                  const ListTile(
                    leading: Icon(Icons.watch_outlined),
                    title: Text('.watchface files still needed'),
                    subtitle: Text(
                      'Create them on a Mac/iPhone and bundle them — '
                      'see ios/WatchFaces/README.md.',
                    ),
                  ),
                ],
              ),
            ),
            sectionTitle('Disclaimer'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  'MYFaces is an independent app and is not '
                  'affiliated with, endorsed by, or sponsored by Apple '
                  'Inc. Apple, Apple Watch, iPhone and App Store are '
                  'trademarks of Apple Inc. All face artwork in this app '
                  'is original and drawn in code.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            Center(
              child: Text(
                'Version 1.0.0 • Built with Flutter & Dart',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared advanced widgets
// ---------------------------------------------------------------------------

class _ColorSwatchRow extends StatelessWidget {
  const _ColorSwatchRow({
    required this.colors,
    required this.selected,
    required this.onSelected,
  });

  final List<Color> colors;
  final Color selected;
  final ValueChanged<Color> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(
      spacing: 14,
      runSpacing: 14,
      children: [
        for (final color in colors)
          InkWell(
            borderRadius: BorderRadius.circular(99),
            onTap: () => onSelected(color),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected == color
                      ? theme.colorScheme.onSurface
                      : theme.colorScheme.outlineVariant,
                  width: selected == color ? 3 : 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: color.withValues(alpha: 0.45),
                    blurRadius: selected == color ? 16 : 6,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: selected == color
                  ? Icon(
                      Icons.check,
                      color: color.computeLuminance() > 0.6
                          ? Colors.black
                          : Colors.white,
                    )
                  : null,
            ),
          ),
      ],
    );
  }
}

class FaceList extends StatelessWidget {
  const FaceList({
    super.key,
    required this.faces,
    required this.now,
    required this.favorites,
    required this.onToggleFavorite,
    required this.onOpenFace,
  });

  final List<WatchFaceStyle> faces;
  final DateTime now;
  final Set<String> favorites;
  final ValueChanged<WatchFaceStyle> onToggleFavorite;
  final ValueChanged<WatchFaceStyle> onOpenFace;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        for (final face in faces) ...[
          Card(
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onOpenFace(face),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    SizedBox(
                      width: 74,
                      child: WatchFacePreview(
                        face: face,
                        accent: face.accent,
                        now: now,
                        complications: const {},
                      ),
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            face.name,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            face.description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 7),
                          Row(
                            children: [
                              Chip(
                                label: Text(face.category.label),
                                visualDensity: VisualDensity.compact,
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                Icons.local_fire_department_outlined,
                                size: 16,
                                color: theme.colorScheme.primary,
                              ),
                              const SizedBox(width: 3),
                              Text('${face.popularity}'),
                            ],
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: favorites.contains(face.id)
                          ? 'Remove favorite'
                          : 'Add favorite',
                      icon: Icon(
                        favorites.contains(face.id)
                            ? Icons.favorite
                            : Icons.favorite_border,
                        color: favorites.contains(face.id)
                            ? const Color(0xFFFF5C8A)
                            : null,
                      ),
                      onPressed: () => onToggleFavorite(face),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Onboarding
// ---------------------------------------------------------------------------

class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final PageController _controller = PageController();
  int _page = 0;
  DateTime _now = DateTime.now();
  Timer? _timer;

  static const _pages = [
    (
      faceId: 'newroz-sunrise',
      title: 'Welcome to MYFaces',
      body:
          '60 original watch face styles, including Kurdish and '
          'Kurdish Cities collections made for our people. Live '
          'real time.',
    ),
    (
      faceId: 'sport-rings',
      title: 'Make every face yours',
      body:
          'Pick accent, band and case colors, choose complications, '
          'randomize, and save designs to your collection.',
    ),
    (
      faceId: 'moon-phase',
      title: 'Add it to your watch',
      body:
          'Tap “Save face photo for Apple Watch”, save it to '
          'Photos, then add it in Watch app > Face Gallery > Photos. '
          'Designs with a ready-made face file also show an '
          '“Add to Apple Watch” button.',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLast = _page == _pages.length - 1;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: widget.onDone,
                    child: const Text('Skip'),
                  ),
                ),
                Expanded(
                  child: PageView.builder(
                    controller: _controller,
                    itemCount: _pages.length,
                    onPageChanged: (i) => setState(() => _page = i),
                    itemBuilder: (context, i) {
                      final page = _pages[i];
                      final face = kWatchFaces.firstWhere(
                        (f) => f.id == page.faceId,
                      );
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 250),
                              child: _WatchMockup(
                                face: face,
                                accent: face.accent,
                                now: _now,
                                complications: const {
                                  Complication.heartRate,
                                  Complication.weather,
                                },
                              ),
                            ),
                            const SizedBox(height: 36),
                            Text(
                              page.title,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.5,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              page.body,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < _pages.length; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        width: i == _page ? 28 : 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: i == _page
                              ? theme.colorScheme.primary
                              : theme.colorScheme.outlineVariant,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 24),
                Padding(
                  padding: const EdgeInsets.fromLTRB(32, 0, 32, 32),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () {
                        if (isLast) {
                          widget.onDone();
                        } else {
                          _controller.nextPage(
                            duration: const Duration(milliseconds: 450),
                            curve: Curves.easeOutCubic,
                          );
                        }
                      },
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: Text(isLast ? 'Get started' : 'Next'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Home
// ---------------------------------------------------------------------------

class HomePage extends StatelessWidget {
  const HomePage({
    super.key,
    required this.now,
    required this.favorites,
    required this.onToggleFavorite,
    required this.onOpenFace,
    required this.onOpenGallery,
    required this.onOpenStudio,
  });

  final DateTime now;
  final Set<String> favorites;
  final ValueChanged<WatchFaceStyle> onToggleFavorite;
  final ValueChanged<WatchFaceStyle> onOpenFace;
  final void Function({String filter, String query}) onOpenGallery;
  final VoidCallback onOpenStudio;

  WatchFaceStyle get _featured {
    final dayOfYear = now.difference(DateTime(now.year)).inDays;
    return kWatchFaces[dayOfYear % kWatchFaces.length];
  }

  List<WatchFaceStyle> get _trending {
    final sorted = [...kWatchFaces]
      ..sort((a, b) => b.popularity.compareTo(a.popularity));
    return sorted.take(8).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final featured = _featured;

    Widget sectionTitle(String text, {String? action, VoidCallback? onAction}) {
      return Padding(
        padding: const EdgeInsets.only(top: 30, bottom: 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
            ),
            if (action != null)
              TextButton(onPressed: onAction, child: Text(action)),
          ],
        ),
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1180),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 40),
          children: [
            Text(
              'Hello, mohammed',
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -0.6,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'It is ${formatTime(now)}:${_two(now.second)} — '
              'a perfect time for a new face.',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            SearchBar(
              hintText: 'Search ${kWatchFaces.length} face styles…',
              leading: const Icon(Icons.search),
              elevation: const WidgetStatePropertyAll(0),
              onSubmitted: (value) => onOpenGallery(query: value.trim()),
              onTap: () {},
            ),

            const SizedBox(height: 20),
            Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => onOpenGallery(filter: 'Kurdish'),
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFFB71C1C),
                        Color(0xFF6D1B3A),
                        Color(0xFF14532D),
                      ],
                    ),
                  ),
                  padding: const EdgeInsets.all(22),
                  child: Row(
                    children: [
                      Container(
                        width: 58,
                        height: 58,
                        decoration: const BoxDecoration(
                          color: Color(0xFFFFC400),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.wb_sunny,
                          color: Color(0xFF7A4D00),
                          size: 34,
                        ),
                      ),
                      const SizedBox(width: 18),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Kurdish Collection',
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '16 faces for our people — Newroz, Zagros, '
                              'Erbil, Hawraman, kilim patterns and more. '
                              'No other app has Kurdish faces.',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: Colors.white.withValues(alpha: 0.92),
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.arrow_forward, color: Colors.white),
                    ],
                  ),
                ),
              ),
            ),

            const SizedBox(height: 14),
            Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => onOpenGallery(filter: 'Kurdish Cities'),
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFF0D47A1), Color(0xFF14532D)],
                    ),
                  ),
                  padding: const EdgeInsets.all(18),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.location_city,
                        color: Colors.white,
                        size: 36,
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Kurdish Cities',
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Illustrated symbols of our cities: Erbil '
                              'Citadel, Zakho Delal Bridge, Amedi, Akre, '
                              'Rawandiz, Korek and more.',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: Colors.white.withValues(alpha: 0.92),
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.arrow_forward, color: Colors.white),
                    ],
                  ),
                ),
              ),
            ),
            sectionTitle('Kurdistan'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '☀️ Newroz — ${_newrozDays(now)} days to 21 March',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '10 Kurdistan city photo faces can be added to '
                      'Apple Watch: Erbil, Sulaymaniyah, Duhok, Zakho, '
                      'Amedi, Akre, Rawandiz, Korek, Kirkuk and Halabja. '
                      'Erbil also has Calendar + Weather and Weather + '
                      'Activity rings versions.',
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final city in const [
                          'Erbil · هەولێر',
                          'Sulaymaniyah · سلێمانی',
                          'Duhok · دهۆک',
                          'Zakho · زاخۆ',
                          'Amedi · ئامێدی',
                          'Akre · ئاکرێ',
                          'Rawandiz · ڕەواندز',
                          'Korek · کۆڕەک',
                          'Kirkuk · کەرکووک',
                          'Halabja · هەڵەبجە',
                        ])
                          ActionChip(
                            label: Text(city),
                            onPressed: () =>
                                onOpenGallery(filter: 'Kurdish Cities'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            sectionTitle('Featured face of the day'),
            Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => onOpenFace(featured),
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        featured.background,
                        Color.lerp(featured.background, featured.accent, 0.45)!,
                      ],
                    ),
                  ),
                  padding: const EdgeInsets.all(24),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final wide = constraints.maxWidth >= 560;
                      final preview = ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 210),
                        child: _WatchMockup(
                          face: featured,
                          accent: featured.accent,
                          now: now,
                          complications: const {
                            Complication.heartRate,
                            Complication.weather,
                          },
                        ),
                      );
                      final text = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Chip(
                            avatar: const Icon(Icons.star, size: 16),
                            label: const Text('Face of the day'),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            featured.name,
                            style: theme.textTheme.headlineMedium?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            featured.description,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: Colors.white.withValues(alpha: 0.88),
                              height: 1.45,
                            ),
                          ),
                          const SizedBox(height: 20),
                          FilledButton.icon(
                            onPressed: () => onOpenFace(featured),
                            icon: const Icon(Icons.tune),
                            label: const Text('Customize this face'),
                          ),
                        ],
                      );
                      if (wide) {
                        return Row(
                          children: [
                            preview,
                            const SizedBox(width: 36),
                            Expanded(child: text),
                          ],
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Center(child: preview),
                          const SizedBox(height: 24),
                          text,
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
            sectionTitle(
              'Trending now',
              action: 'See all',
              onAction: () => onOpenGallery(),
            ),
            SizedBox(
              height: 252,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _trending.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (context, i) {
                  final face = _trending[i];
                  return SizedBox(
                    width: 168,
                    child: _FaceCard(
                      face: face,
                      now: now,
                      isFavorite: favorites.contains(face.id),
                      onToggleFavorite: () => onToggleFavorite(face),
                      onTap: () => onOpenFace(face),
                    ),
                  );
                },
              ),
            ),
            sectionTitle('Browse by category'),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final category in FaceCategory.values)
                  ActionChip(
                    avatar: Icon(switch (category) {
                      FaceCategory.kurdish => Icons.wb_sunny,
                      FaceCategory.kurdishCities => Icons.location_city,
                      FaceCategory.classic => Icons.watch_later_outlined,
                      FaceCategory.nature => Icons.eco_outlined,
                      FaceCategory.modern => Icons.bolt_outlined,
                      FaceCategory.colorful => Icons.palette_outlined,
                      FaceCategory.classicDigital => Icons.watch_outlined,
                      FaceCategory.aesthetic => Icons.local_florist_outlined,
                      FaceCategory.complications =>
                        Icons.dashboard_customize_outlined,
                    }, size: 18),
                    label: Text(category.label),
                    onPressed: () => onOpenGallery(filter: category.label),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.favorite, size: 18),
                  label: const Text('Favorites'),
                  onPressed: () => onOpenGallery(filter: 'Favorites'),
                ),
              ],
            ),
            const SizedBox(height: 30),
            Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onOpenStudio,
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFF7C4DFF), Color(0xFF00B0FF)],
                    ),
                  ),
                  padding: const EdgeInsets.all(24),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.palette_outlined,
                        color: Colors.white,
                        size: 40,
                      ),
                      const SizedBox(width: 18),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'MYFaces Studio',
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Design your own face from any style, '
                              'then save it to your collection.',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: Colors.white.withValues(alpha: 0.9),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.arrow_forward, color: Colors.white),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Studio (creator)
// ---------------------------------------------------------------------------

class StudioPage extends StatefulWidget {
  const StudioPage({super.key, required this.now, required this.onSaveDesign});

  final DateTime now;
  final ValueChanged<SavedDesign> onSaveDesign;

  @override
  State<StudioPage> createState() => _StudioPageState();
}

class _StudioPageState extends State<StudioPage> {
  WatchFaceStyle _face = kWatchFaces[1]; // Neon
  late Color _accent = _face.accent;
  Color _bandColor = const Color(0xFF7C4DFF);
  Color _caseColor = const Color(0xFF2A2A32);
  final Set<Complication> _complications = {
    Complication.heartRate,
    Complication.steps,
  };
  final TextEditingController _nameController = TextEditingController(
    text: 'My custom face',
  );

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _randomize() {
    final random = math.Random();
    setState(() {
      _face = kWatchFaces[random.nextInt(kWatchFaces.length)];
      _accent = _face.palette[random.nextInt(_face.palette.length)];
      _bandColor = Color(0xFF000000 | random.nextInt(0xFFFFFF))
          .withValues(alpha: 1);
      _complications
        ..clear()
        ..addAll(Complication.values.where((_) => random.nextBool()));
    });
  }

  void _save() {
    final name = _nameController.text.trim();
    widget.onSaveDesign(
      SavedDesign(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: name.isEmpty ? 'My ${_face.name}' : name,
        faceId: _face.id,
        accentValue: _accent.toARGB32(),
        bandValue: _bandColor.toARGB32(),
        caseValue: _caseColor.toARGB32(),
        complications: _complications.map((c) => c.name).toList(),
        createdAt: DateTime.now(),
      ),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Saved to My Collection. Find it in the Collection tab.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final preview = Column(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300),
          child: _WatchMockup(
            face: _face,
            accent: _accent,
            bandColor: _bandColor,
            caseColor: _caseColor,
            now: widget.now,
            complications: _complications,
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: _randomize,
              icon: const Icon(Icons.shuffle),
              label: const Text('Surprise me'),
            ),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.bookmark_add_outlined),
              label: const Text('Save to collection'),
            ),
          ],
        ),
      ],
    );

    final controls = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Base style',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 118,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: kWatchFaces.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, i) {
              final face = kWatchFaces[i];
              final selected = face.id == _face.id;
              return InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => setState(() {
                  _face = face;
                  _accent = face.accent;
                }),
                child: Container(
                  width: 76,
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: selected
                          ? theme.colorScheme.primary
                          : theme.colorScheme.outlineVariant,
                      width: selected ? 2.5 : 1,
                    ),
                    color: selected
                        ? theme.colorScheme.primaryContainer.withValues(
                            alpha: 0.45,
                          )
                        : null,
                  ),
                  child: Column(
                    children: [
                      Expanded(
                        child: WatchFacePreview(
                          face: face,
                          accent: face.accent,
                          now: widget.now,
                          complications: const {},
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        face.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: selected
                              ? FontWeight.w800
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 26),
        Text(
          'Accent color',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        _ColorSwatchRow(
          colors: _face.palette,
          selected: _accent,
          onSelected: (color) => setState(() => _accent = color),
        ),
        const SizedBox(height: 24),
        Text(
          'Band color',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        _ColorSwatchRow(
          colors: _FaceDetailPageState._bandOptions,
          selected: _bandColor,
          onSelected: (color) => setState(() => _bandColor = color),
        ),
        const SizedBox(height: 24),
        Text(
          'Case color',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        _ColorSwatchRow(
          colors: _FaceDetailPageState._caseOptions,
          selected: _caseColor,
          onSelected: (color) => setState(() => _caseColor = color),
        ),
        const SizedBox(height: 26),
        Text(
          'Complications',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final complication in Complication.values)
              FilterChip(
                avatar: Icon(complication.icon, size: 17),
                label: Text(complication.label),
                selected: _complications.contains(complication),
                onSelected: (selected) {
                  setState(() {
                    if (selected) {
                      _complications.add(complication);
                    } else {
                      _complications.remove(complication);
                    }
                  });
                },
              ),
          ],
        ),
        const SizedBox(height: 26),
        TextField(
          controller: _nameController,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            labelText: 'Design name',
            hintText: 'e.g. Neon Nights',
            filled: true,
            fillColor: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.55,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(20),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ],
    );

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1080),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final header = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'MYFaces Studio',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Create your own design: choose a style, colors and '
                  'complications, name it, and save it.',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 26),
              ],
            );
            if (constraints.maxWidth >= 860) {
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 14, 24, 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    header,
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(width: 320, child: preview),
                        const SizedBox(width: 44),
                        Expanded(child: controls),
                      ],
                    ),
                  ],
                ),
              );
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
              children: [
                header,
                Center(child: preview),
                const SizedBox(height: 30),
                controls,
              ],
            );
          },
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// My Collection (saved designs + favorites)
// ---------------------------------------------------------------------------

class CollectionPage extends StatefulWidget {
  const CollectionPage({
    super.key,
    required this.now,
    required this.designs,
    required this.favorites,
    required this.onToggleFavorite,
    required this.onOpenFace,
    required this.onOpenDesign,
    required this.onDeleteDesign,
    required this.onBrowse,
    required this.onOpenStudio,
  });

  final DateTime now;
  final List<SavedDesign> designs;
  final Set<String> favorites;
  final ValueChanged<WatchFaceStyle> onToggleFavorite;
  final ValueChanged<WatchFaceStyle> onOpenFace;
  final ValueChanged<SavedDesign> onOpenDesign;
  final ValueChanged<SavedDesign> onDeleteDesign;
  final VoidCallback onBrowse;
  final VoidCallback onOpenStudio;

  @override
  State<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends State<CollectionPage> {
  int _segment = 0; // 0 = saved designs, 1 = favorites, 2 = imported

  /// Native iOS bridge (ios/Runner/WatchFaceChannel.swift): saves
  /// imported .watchface files and adds them via ClockKit.
  static const MethodChannel _channel = MethodChannel('myfaces/clockkit');

  List<ImportedWatchFace> _imported = [];
  bool _importing = false;
  String? _addingPath;

  bool get _isNativeIOS =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    _loadImported();
  }

  Future<void> _loadImported() async {
    if (!_isNativeIOS) return;
    try {
      final list = await _channel.invokeListMethod<dynamic>(
        'listImportedWatchFaces',
      );
      if (!mounted) return;
      setState(() {
        _imported = (list ?? [])
            .whereType<Map<dynamic, dynamic>>()
            .map(ImportedWatchFace.fromChannelMap)
            .where((f) => f.path.isNotEmpty)
            .toList();
      });
    } on MissingPluginException {
      // Native bridge not registered in this build.
    } on PlatformException {
      // Leave the Imported section empty; import explains errors.
    }
  }

  /// Pick .watchface file(s) and save them into the app.
  /// They then appear in the Imported section, ready to add.
  Future<void> _importWatchFaces() async {
    if (!_isNativeIOS) {
      await _showImportedInfo(
        'Open on your iPhone',
        'Importing a .watchface file works in the iPhone app, '
            'where the file is saved in MYFaces and can be added '
            'to your paired Apple Watch.',
      );
      return;
    }
    setState(() => _importing = true);
    try {
      // FileType.any: .watchface has no standard UTI, a custom
      // extension filter can grey the file out in the picker.
      final result = await FilePicker.pickFiles(
        type: FileType.any,
        allowMultiple: true,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      var imported = 0;
      for (final file in result.files) {
        if (!file.name.toLowerCase().endsWith('.watchface')) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  '“${file.name}” is not a .watchface file, skipped.',
                ),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
          continue;
        }
        final bytes = file.bytes;
        if (bytes == null || bytes.isEmpty) continue;
        await _channel.invokeMethod<dynamic>('saveImportedWatchFace', {
          'name': file.name,
          'bytes': bytes,
        });
        imported++;
      }
      await _loadImported();
      if (!mounted) return;
      if (imported > 0) {
        setState(() => _segment = 2);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              imported == 1
                  ? 'Imported. Find it in the Imported section.'
                  : '$imported faces imported. Find them in Imported.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      await _showImportedInfo(
        'Could not import',
        '${e.message ?? 'The file could not be saved.'}\n\n'
            'Error domain: ${e.details is Map ? e.details['domain'] : e.code}\n'
            'Error code: ${e.details is Map ? e.details['code'] : e.code}',
      );
    } catch (e) {
      if (!mounted) return;
      await _showImportedInfo('Could not import', 'Please try again. $e');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  /// Add an imported face: ClockKit opens the Watch app, where
  /// the user still confirms adding it to the watch.
  Future<void> _addImportedToWatch(ImportedWatchFace face) async {
    if (!_isNativeIOS) {
      await _showImportedInfo(
        'Open on your iPhone',
        'Adding an imported face works from the iPhone app with '
            'a paired Apple Watch.',
      );
      return;
    }
    setState(() => _addingPath = face.path);
    try {
      final added = await _channel.invokeMethod<bool>('addWatchFaceAtPath', {
        'path': face.path,
      });
      if (!mounted) return;
      if (added == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '“${face.displayName}” was sent to the Watch app. '
              'Confirm there to add it to your watch.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      await _showImportedInfo(
        'Could not add this face',
        '${e.message ?? 'ClockKit could not add this face.'}\n\n'
            'Error domain: ${e.details is Map ? e.details['domain'] : e.code}\n'
            'Error code: ${e.details is Map ? e.details['code'] : e.code}\n'
            'Message: ${e.message ?? '(none)'}',
      );
    } on MissingPluginException {
      if (!mounted) return;
      await _showImportedInfo(
        'Native bridge unavailable',
        'The iOS ClockKit bridge is not registered in this build. '
            'Check WatchFaceChannel.swift in ios/Runner.',
      );
    } finally {
      if (mounted) setState(() => _addingPath = null);
    }
  }

  Future<void> _deleteImported(ImportedWatchFace face) async {
    try {
      await _channel.invokeMethod<bool>('deleteImportedWatchFace', {
        'path': face.path,
      });
    } on PlatformException {
      // Still refresh below; the list shows what really remains.
    } on MissingPluginException {
      // Nothing to delete outside iOS.
    }
    await _loadImported();
  }

  Future<void> _showImportedInfo(String title, String body) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(body)),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final favoriteFaces = kWatchFaces
        .where((f) => widget.favorites.contains(f.id))
        .toList();

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1180),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 40),
          children: [
            Text(
              'My Collection',
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -0.6,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${widget.designs.length} saved '
              '${widget.designs.length == 1 ? 'design' : 'designs'} · '
              '${favoriteFaces.length} favorites. '
              'Saved on this device.',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: _importing ? null : _importWatchFaces,
                icon: _importing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.upload_file_outlined),
                label: const Text('Import .watchface file'),
              ),
            ),
            const SizedBox(height: 20),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(
                  value: 0,
                  icon: Icon(Icons.bookmark_outline),
                  label: Text('Saved'),
                ),
                ButtonSegment(
                  value: 1,
                  icon: Icon(Icons.favorite_border),
                  label: Text('Favorites'),
                ),
                ButtonSegment(
                  value: 2,
                  icon: Icon(Icons.file_download_outlined),
                  label: Text('Imported'),
                ),
              ],
              selected: {_segment},
              onSelectionChanged: (selection) {
                setState(() => _segment = selection.first);
              },
            ),
            const SizedBox(height: 24),
            if (_segment == 2) ...[
              if (_imported.isEmpty) ...[
                const _EmptyState(
                  icon: Icons.file_download_outlined,
                  title: 'No imported faces yet',
                  message:
                      'Tap “Import .watchface file” and choose a '
                      '.watchface file. It is saved here in Imported, '
                      'then tap Add to Watch and confirm in the '
                      'Watch app.',
                ),
              ] else
                for (final face in _imported) ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Container(
                            width: 52,
                            height: 62,
                            decoration: BoxDecoration(
                              color: Colors.black,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: theme.colorScheme.outlineVariant,
                              ),
                            ),
                            child: const Icon(Icons.watch, color: Colors.white),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  face.displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Imported · ${face.sizeLabel}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                FilledButton.icon(
                                  onPressed: _addingPath == face.path
                                      ? null
                                      : () => _addImportedToWatch(face),
                                  icon: _addingPath == face.path
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.watch, size: 18),
                                  label: const Text('Add to Watch'),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Delete imported face',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => _deleteImported(face),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
            ] else if (_segment == 1) ...[
              if (favoriteFaces.isEmpty) ...[
                const _EmptyState(
                  icon: Icons.favorite_border,
                  title: 'No favorites yet',
                  message: 'Tap the heart on any face in the gallery.',
                ),
                const SizedBox(height: 18),
                Center(
                  child: FilledButton.icon(
                    onPressed: widget.onBrowse,
                    icon: const Icon(Icons.grid_view_rounded),
                    label: const Text('Browse the gallery'),
                  ),
                ),
              ] else
                FaceGrid(
                  faces: favoriteFaces,
                  now: widget.now,
                  favorites: widget.favorites,
                  onToggleFavorite: widget.onToggleFavorite,
                  onOpenFace: widget.onOpenFace,
                ),
            ] else if (widget.designs.isEmpty) ...[
              const _EmptyState(
                icon: Icons.collections_bookmark_outlined,
                title: 'No saved designs yet',
                message:
                    'Customize a face and tap “Save design”, or create '
                    'one in MYFaces Studio.',
              ),
              const SizedBox(height: 18),
              Center(
                child: FilledButton.icon(
                  onPressed: widget.onOpenStudio,
                  icon: const Icon(Icons.palette_outlined),
                  label: const Text('Open Studio'),
                ),
              ),
            ] else
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 980
                      ? 4
                      : constraints.maxWidth >= 640
                      ? 3
                      : 2;
                  return GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: widget.designs.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisSpacing: 16,
                      crossAxisSpacing: 16,
                      childAspectRatio: 0.68,
                    ),
                    itemBuilder: (context, i) {
                      final design = widget.designs[i];
                      return Card(
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => widget.onOpenDesign(design),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Stack(
                                    children: [
                                      Positioned.fill(
                                        child: Center(
                                          child: _WatchMockup(
                                            face: design.face,
                                            accent: Color(design.accentValue),
                                            bandColor: Color(design.bandValue),
                                            caseColor: Color(design.caseValue),
                                            now: widget.now,
                                            complications: Complication.values
                                                .where(
                                                  (c) => design.complications
                                                      .contains(c.name),
                                                )
                                                .toSet(),
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        top: 0,
                                        right: 0,
                                        child: Material(
                                          color: Colors.black.withValues(
                                            alpha: 0.35,
                                          ),
                                          shape: const CircleBorder(),
                                          child: IconButton(
                                            tooltip: 'Delete design',
                                            visualDensity:
                                                VisualDensity.compact,
                                            icon: const Icon(
                                              Icons.delete_outline,
                                              size: 19,
                                              color: Colors.white,
                                            ),
                                            onPressed: () =>
                                                widget.onDeleteDesign(design),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  design.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Based on ${design.face.name}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// MYFaces Pro (UI placeholder — no real payments yet)
// ---------------------------------------------------------------------------

class ProPage extends StatefulWidget {
  const ProPage({super.key});

  @override
  State<ProPage> createState() => _ProPageState();
}

class _ProPageState extends State<ProPage> {
  int _selectedPlan = 1;

  static const _plans = [
    (name: 'Monthly', price: '\$1.99', note: 'per month'),
    (name: 'Yearly', price: '\$9.99', note: 'per year · best value'),
    (name: 'Lifetime', price: '\$24.99', note: 'pay once, yours forever'),
  ];

  static const _perks = [
    (Icons.grid_view_rounded, 'Every face style unlocked'),
    (Icons.bookmark_added_outlined, 'Unlimited saved designs'),
    (Icons.palette_outlined, 'Studio pro colors and bands'),
    (Icons.new_releases_outlined, 'New face packs first'),
    (Icons.block_outlined, 'No ads, ever'),
  ];

  void _showPlaceholder() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Pro is not live yet'),
        content: const Text(
          'This is a preview of the MYFaces Pro screen. Real purchases '
          'need App Store in-app purchase setup (StoreKit) by the '
          'developer before anything can be charged — see '
          'PUBLISHING.md. Nothing was bought and no payment was taken.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('MYFaces Pro')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 40),
            children: [
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(28),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF7C4DFF), Color(0xFF00B0FF)],
                  ),
                ),
                padding: const EdgeInsets.all(28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.workspace_premium,
                      color: Colors.white,
                      size: 44,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'MYFaces Pro',
                      style: theme.textTheme.headlineMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Every style, unlimited designs, and new face '
                      'packs as they land.',
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: Colors.white.withValues(alpha: 0.92),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 26),
              for (final perk in _perks)
                ListTile(
                  leading: Icon(perk.$1, color: scheme.primary),
                  title: Text(perk.$2),
                  contentPadding: EdgeInsets.zero,
                ),
              const SizedBox(height: 18),
              for (var i = 0; i < _plans.length; i++) ...[
                Card(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                    side: BorderSide(
                      color: _selectedPlan == i
                          ? scheme.primary
                          : scheme.outlineVariant.withValues(alpha: 0.55),
                      width: _selectedPlan == i ? 2.5 : 1,
                    ),
                  ),
                  child: ListTile(
                    onTap: () => setState(() => _selectedPlan = i),
                    leading: Icon(
                      _selectedPlan == i
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      color: scheme.primary,
                    ),
                    title: Text(
                      _plans[i].name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(_plans[i].note),
                    trailing: Text(
                      _plans[i].price,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _showPlaceholder,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: const Text('Continue with Pro'),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Preview only: in-app purchases are not set up yet, '
                'so no payment can be taken. Prices are placeholders '
                'until StoreKit products are configured.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
