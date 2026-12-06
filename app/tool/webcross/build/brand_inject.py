"""Build-time WebCross brand, launch animation, splash color, and feel injector.

Runs inside `.webcross-build/preparing` via `with-app-id.py` so upstream source
files stay completely untouched in Git while every packaged build (Android, iOS,
HarmonyOS, IDE dev/prod) receives:
  1. WebCross OrbitalMark app & launch icons across all platforms (discovery-driven)
  2. In-app `BrandGlyph` & `AppIconArt` sync for Settings → Appearance icon picker
  3. Native launch window background colours (#F7F7F8 light / #101114 dark) & LaunchColors
  4. 2.9 s WebCross Pocket launch animation shims + 3.4 s preview rest
  5. Synced 5-beat `Haptic.launch` with launch audio disabled
"""

from __future__ import annotations

import json
from pathlib import Path
import re
import shutil

try:
    from .icon_rules import IOS_LAUNCH_POINTS, inject_all_icons
except ImportError:
    from icon_rules import IOS_LAUNCH_POINTS, inject_all_icons

ASSETS_REL = Path("app") / "tool" / "webcross" / "brand" / "assets"

LIGHT_BG = "#FFF7F7F8"
LIGHT_ICON_GROUND = "#FFF7F7F9"  # 1 LSB off LIGHT_BG to keep Android 12+ 160dp splash square.
DARK_BG = "#FF101114"
DARK_ICON_GROUND = "#FF101115"  # 1 LSB off DARK_BG for Android 12+.


def _replace_exact(path: Path, old: str, new: str, label: str) -> None:
    text = path.read_text(encoding="utf-8")
    if old not in text:
        raise ValueError(f"构建期品牌注入锚点缺失（{label}）：{path}")
    path.write_text(text.replace(old, new, 1), encoding="utf-8")


def _replace_regex(path: Path, pattern: str, replacement: str, label: str, flags: int = 0) -> None:
    text = path.read_text(encoding="utf-8")
    updated, count = re.subn(pattern, replacement, text, count=1, flags=flags)
    if count != 1:
        raise ValueError(f"构建期品牌注入正则匹配异常（{label}，命中 {count} 次）：{path}")
    path.write_text(updated, encoding="utf-8")


def _inject_launch_animation(stage: Path) -> list[dict]:
    records: list[dict] = []

    whale_motion = stage / "app" / "lib" / "launch" / "whale_motion.dart"
    whale_motion.write_text(
        "// Injected at build time by app/tool/webcross/build/brand_inject.py.\n"
        "// Redirects the host launch overlay to WebCross Pocket's 2.9 s timeline.\n"
        "import '../webcross/launch/webcross_motion.dart';\n\n"
        "abstract final class WhaleMotion {\n"
        "  static const total = WebCrossMotion.total;\n"
        "}\n",
        encoding="utf-8",
    )
    records.append({"category": "launch_animation", "path": whale_motion.relative_to(stage).as_posix()})

    whale_painter = stage / "app" / "lib" / "ui" / "launch" / "whale_painter.dart"
    whale_painter.write_text(
        "// Injected at build time by app/tool/webcross/build/brand_inject.py.\n"
        "// Redirects the host launch overlay and settings mini preview to WebCross.\n"
        "import '../../webcross/launch/webcross_painter.dart';\n\n"
        "typedef WhaleColours = WebCrossLaunchColours;\n"
        "typedef WhaleScene = WebCrossLaunchScene;\n"
        "typedef WhalePainter = WebCrossLaunchPainter;\n",
        encoding="utf-8",
    )
    records.append({"category": "launch_animation", "path": whale_painter.relative_to(stage).as_posix()})

    preview_page = stage / "app" / "lib" / "ui" / "launch" / "launch_preview_page.dart"
    _replace_exact(
        preview_page,
        "static const rest = Duration(milliseconds: 4800);",
        "static const rest = Duration(milliseconds: 3400);",
        "LaunchPreviewPage.rest",
    )
    records.append({"category": "launch_animation", "path": preview_page.relative_to(stage).as_posix()})
    return records


def _inject_in_app_brand_mark(stage: Path) -> list[dict]:
    records: list[dict] = []

    brand_glyph = stage / "app" / "lib" / "ui" / "shell" / "brand_glyph.g.dart"
    brand_glyph.write_text(
        "// Injected at build time by app/tool/webcross/build/brand_inject.py.\n"
        "// Maps upstream BrandGlyph symbols to WebCross's OrbitalMark in the 108 grid.\n\n"
        "// dart format off\n"
        "import 'dart:ui' as ui;\n"
        "import 'dart:ui' show Color, Offset, Path, Rect, Shader;\n\n"
        "import '../../webcross/launch/webcross_glyph.g.dart';\n\n"
        "abstract final class BrandGlyph {\n"
        "  static const box = WebCrossGlyph.launcherBox;\n"
        "  static const aspect = WebCrossGlyph.launcherAspect;\n"
        "  static const centroid = WebCrossGlyph.launcherCentroid;\n"
        "  static const tileBox = Rect.fromLTWH(18, 18, 72, 72);\n\n"
        "  static final Path body = WebCrossGlyph.launcherMark;\n"
        "  static final Path fin = Path();\n"
        "  static final Path belly = Path();\n"
        "  static final Path bubble = Path();\n\n"
        "  static final Path tile = Path()\n"
        "    ..moveTo(34.58, 18)\n"
        "    ..cubicTo(31.39, 18.13, 29.27, 18.57, 27.14, 19.54)\n"
        "    ..cubicTo(23.87, 21.03, 21.03, 23.87, 19.54, 27.14)\n"
        "    ..cubicTo(18.57, 29.27, 18.13, 31.39, 18, 34.58)\n"
        "    ..lineTo(18, 73.42)\n"
        "    ..cubicTo(18.13, 76.61, 18.57, 78.73, 19.54, 80.86)\n"
        "    ..cubicTo(21.03, 84.13, 23.87, 86.97, 27.14, 88.46)\n"
        "    ..cubicTo(29.27, 89.43, 31.39, 89.87, 34.58, 90)\n"
        "    ..lineTo(73.42, 90)\n"
        "    ..cubicTo(76.61, 89.87, 78.73, 89.43, 80.86, 88.46)\n"
        "    ..cubicTo(84.13, 86.97, 86.97, 84.13, 88.46, 80.86)\n"
        "    ..cubicTo(89.43, 78.73, 89.87, 76.61, 90, 73.42)\n"
        "    ..lineTo(90, 34.58)\n"
        "    ..cubicTo(89.87, 31.39, 89.43, 29.27, 88.46, 27.14)\n"
        "    ..cubicTo(86.97, 23.87, 84.13, 21.03, 80.86, 19.54)\n"
        "    ..cubicTo(78.73, 18.57, 76.61, 18.13, 73.42, 18)\n"
        "    ..close();\n\n"
        "  static final Shader tileFill = ui.Gradient.linear(\n"
        "    const Offset(7.57, -5.87),\n"
        "    const Offset(100.43, 113.87),\n"
        "    const [Color(0xFF17181D), Color(0xFF101114)],\n"
        "    const [0, 1],\n"
        "  );\n\n"
        "  static final Shader tailLight = ui.Gradient.linear(\n"
        "    const Offset(22, 30),\n"
        "    const Offset(86, 78),\n"
        "    const [Color(0xFF0A0A0A), Color(0xFF0A0A0A)],\n"
        "    const [0, 1],\n"
        "  );\n"
        "  static final Shader finLight = tailLight;\n"
        "  static final Shader bellyLight = tailLight;\n"
        "  static final Shader bubbleLight = tailLight;\n"
        "  static final Shader tailDark = ui.Gradient.linear(\n"
        "    const Offset(22, 30),\n"
        "    const Offset(86, 78),\n"
        "    const [Color(0xFFF5F5F4), Color(0xFFF5F5F4)],\n"
        "    const [0, 1],\n"
        "  );\n"
        "  static final Shader finDark = tailDark;\n"
        "  static final Shader bellyDark = tailDark;\n"
        "  static final Shader bubbleDark = tailDark;\n"
        "}\n",
        encoding="utf-8",
    )
    records.append({"category": "in_app_brand", "path": brand_glyph.relative_to(stage).as_posix()})

    icon_picker = stage / "app" / "lib" / "ui" / "settings" / "appearance" / "app_icon_picker.dart"
    _replace_regex(
        icon_picker,
        r"static AppIconArt of\(AppIcon icon\) => switch \(icon\) \{.*?\};",
        "static AppIconArt of(AppIcon icon) => switch (icon) {\n"
        "    AppIcon.mist => const AppIconArt._(Color(0xFFFFFFFF), Color(0xFFF7F7F8), AppIconGlyph.mono, Color(0xFF0A0A0A)),\n"
        "    AppIcon.night => const AppIconArt._(Color(0xFF17181D), Color(0xFF101114), AppIconGlyph.mono, Color(0xFFF5F5F4)),\n"
        "    AppIcon.frost => const AppIconArt._(Color(0xFFFF6B35), Color(0xFFEA580C), AppIconGlyph.mono, Color(0xFFFFFFFF)),\n"
        "    AppIcon.ink => const AppIconArt._(Color(0xFF17181D), Color(0xFF101114), AppIconGlyph.mono, Color(0xFFFF8A4A)),\n"
        "  };",
        "AppIconArt.of",
        flags=re.S,
    )
    records.append({"category": "in_app_brand", "path": icon_picker.relative_to(stage).as_posix()})
    return records


def _inject_activity_glyph(stage: Path) -> list[dict]:
    records: list[dict] = []

    pubspec = stage / "app" / "pubspec.yaml"
    _replace_exact(pubspec, "    - assets/whale/\n", "", "pubspec assets/whale/")
    records.append({"category": "activity_glyph", "path": pubspec.relative_to(stage).as_posix()})

    whale_assets = stage / "app" / "assets" / "whale"
    if whale_assets.exists():
        shutil.rmtree(whale_assets)
    records.append({"category": "activity_glyph_removed", "path": whale_assets.relative_to(stage).as_posix()})

    whale_tail = stage / "app" / "lib" / "ui" / "chat" / "widgets" / "whale_tail.dart"
    whale_tail.write_text(
        "// Injected at build time by app/tool/webcross/build/brand_inject.py.\n"
        "// Replaces the upstream DeepSeek whale-tail sprites with WebCross's vector OrbitalMark.\n\n"
        "import 'dart:async';\n"
        "import 'dart:math' as math;\n"
        "import 'dart:ui' as ui;\n\n"
        "import 'package:flutter/foundation.dart';\n"
        "import 'package:flutter/scheduler.dart';\n"
        "import 'package:flutter/widgets.dart';\n\n"
        "import '../../../performance/refresh_rate.dart';\n"
        "import '../../../webcross/launch/webcross_glyph.g.dart';\n\n"
        "const deepSeekBlue = Color(0xFF4D6BFE);\n"
        "const deepSeekBlueDark = Color(0xFF7A98FB);\n\n"
        "Color whaleColorFor(Brightness brightness) =>\n"
        "    brightness == Brightness.dark ? deepSeekBlueDark : deepSeekBlue;\n\n"
        "class WhaleSheet {\n"
        "  const WhaleSheet(this.image, this.frames, this.frameMs);\n"
        "  final ui.Image image;\n"
        "  final int frames;\n"
        "  final int frameMs;\n\n"
        "  Duration get loop => Duration(milliseconds: frames * frameMs);\n"
        "}\n\n"
        "class WhaleAtlas {\n"
        "  const WhaleAtlas({\n"
        "    required this.frameWidth,\n"
        "    required this.frameHeight,\n"
        "    required this.columns,\n"
        "    required this.levels,\n"
        "  });\n\n"
        "  final int frameWidth;\n"
        "  final int frameHeight;\n"
        "  final int columns;\n"
        "  final Map<int, WhaleSheet> levels;\n\n"
        "  double get aspect => frameWidth / frameHeight;\n"
        "}\n\n"
        "abstract final class WhaleSprites {\n"
        "  static const manifest = '';\n"
        "  static const aspect = WebCrossGlyph.launcherAspect;\n\n"
        "  static WhaleAtlas? _atlas;\n"
        "  static Future<WhaleAtlas>? _loading;\n\n"
        "  static WhaleAtlas? get cached => _atlas;\n\n"
        "  static Future<WhaleAtlas> load([AssetBundle? bundle]) => _loading ??= SynchronousFuture(\n"
        "    _atlas = const WhaleAtlas(frameWidth: 132, frameHeight: 100, columns: 1, levels: {}),\n"
        "  );\n\n"
        "  @visibleForTesting\n"
        "  static void reset() {\n"
        "    _atlas = null;\n"
        "    _loading = null;\n"
        "  }\n"
        "}\n\n"
        "class WhaleTail extends StatefulWidget {\n"
        "  const WhaleTail({super.key, this.level = 1, required this.color, this.height = 20, this.still = false});\n\n"
        "  final int level;\n"
        "  final Color color;\n"
        "  final double height;\n"
        "  final bool still;\n\n"
        "  @override\n"
        "  State<WhaleTail> createState() => WhaleTailState();\n"
        "}\n\n"
        "class WhaleTailState extends State<WhaleTail> with SingleTickerProviderStateMixin {\n"
        "  late final Ticker _ticker = createTicker(_onTick);\n"
        "  final _repaint = ValueNotifier<int>(0);\n"
        "  final _passive = PassiveMotionHandle();\n"
        "  bool _reduced = false;\n"
        "  bool _tickersEnabled = true;\n"
        "  double _phase = 0;\n"
        "  double _rate = 0;\n"
        "  Duration _last = Duration.zero;\n\n"
        "  static double rateOf(int level) => switch (level) {\n"
        "    <= 0 => 0.3,\n"
        "    1 => 0.5,\n"
        "    _ => 1.0,\n"
        "  };\n\n"
        "  @override\n"
        "  void initState() {\n"
        "    super.initState();\n"
        "    _rate = rateOf(widget.level);\n"
        "  }\n\n"
        "  @override\n"
        "  void didChangeDependencies() {\n"
        "    super.didChangeDependencies();\n"
        "    _reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;\n"
        "    _tickersEnabled = TickerMode.valuesOf(context).enabled;\n"
        "    _sync();\n"
        "  }\n\n"
        "  @override\n"
        "  void didUpdateWidget(WhaleTail oldWidget) {\n"
        "    super.didUpdateWidget(oldWidget);\n"
        "    _sync();\n"
        "  }\n\n"
        "  @override\n"
        "  void dispose() {\n"
        "    _passive.dispose();\n"
        "    _ticker.dispose();\n"
        "    _repaint.dispose();\n"
        "    super.dispose();\n"
        "  }\n\n"
        "  bool get _moving => !widget.still && !_reduced;\n\n"
        "  @visibleForTesting\n"
        "  int get shownForm => _moving ? widget.level.clamp(2, 4) : 1;\n\n"
        "  @visibleForTesting\n"
        "  double get rate => _rate;\n\n"
        "  @visibleForTesting\n"
        "  int get frame => (_phase * 24).floor();\n\n"
        "  void _sync() {\n"
        "    if (_moving && !_ticker.isActive) {\n"
        "      _last = Duration.zero;\n"
        "      _ticker.start();\n"
        "    } else if (!_moving && _ticker.isActive) {\n"
        "      _ticker.stop();\n"
        "      _repaint.value++;\n"
        "    }\n"
        "    _passive.setActive(_ticker.isActive && _tickersEnabled && widget.level <= 1);\n"
        "  }\n\n"
        "  void _onTick(Duration elapsed) {\n"
        "    final dt = (elapsed - _last).inMicroseconds / 1e6;\n"
        "    _last = elapsed;\n"
        "    if (dt <= 0) return;\n"
        "    final target = rateOf(widget.level);\n"
        "    _rate += (target - _rate) * (1 - math.exp(-dt / 0.35));\n"
        "    _phase = (_phase + dt * 0.45 * _rate) % 1.0;\n"
        "    _repaint.value++;\n"
        "  }\n\n"
        "  @override\n"
        "  Widget build(BuildContext context) {\n"
        "    final size = Size(widget.height * WhaleSprites.aspect, widget.height);\n"
        "    return ExcludeSemantics(\n"
        "      child: SizedBox.fromSize(\n"
        "        size: size,\n"
        "        child: CustomPaint(\n"
        "          painter: _OrbitalActivityPainter(state: this, repaint: _repaint, color: widget.color),\n"
        "        ),\n"
        "      ),\n"
        "    );\n"
        "  }\n"
        "}\n\n"
        "class _OrbitalActivityPainter extends CustomPainter {\n"
        "  _OrbitalActivityPainter({required this.state, required Listenable repaint, required this.color})\n"
        "    : super(repaint: repaint);\n\n"
        "  final WhaleTailState state;\n"
        "  final Color color;\n\n"
        "  @override\n"
        "  void paint(Canvas canvas, Size size) {\n"
        "    const box = WebCrossGlyph.markBox;\n"
        "    final scale = math.min(size.width / box.width, size.height / box.height);\n"
        "    canvas.save();\n"
        "    canvas.translate(size.width / 2, size.height / 2);\n"
        "    if (state._moving) {\n"
        "      canvas.rotate(state._phase * 2 * math.pi);\n"
        "    }\n"
        "    canvas.scale(scale);\n"
        "    canvas.translate(-box.center.dx, -box.center.dy);\n"
        "    canvas.drawPath(WebCrossGlyph.mark, Paint()..color = color);\n"
        "    canvas.restore();\n"
        "  }\n\n"
        "  @override\n"
        "  bool shouldRepaint(_OrbitalActivityPainter old) => old.state != state || old.color != color;\n"
        "}\n",
        encoding="utf-8",
    )
    records.append({"category": "activity_glyph", "path": whale_tail.relative_to(stage).as_posix()})
    return records


def _inject_launch_colors(stage: Path) -> list[dict]:
    records: list[dict] = []

    # 1. Android values & values-night colors.xml
    android_light = stage / "app" / "android" / "app" / "src" / "main" / "res" / "values" / "colors.xml"
    _replace_regex(
        android_light,
        r'(<color name="launch_background_top">)[^<]+(</color>)',
        rf"\g<1>{LIGHT_BG}\g<2>",
        "android light launch_background_top",
    )
    _replace_regex(
        android_light,
        r'(<color name="launch_background_bottom">)[^<]+(</color>)',
        rf"\g<1>{LIGHT_BG}\g<2>",
        "android light launch_background_bottom",
    )
    _replace_regex(
        android_light,
        r'(<color name="launch_icon_ground">)[^<]+(</color>)',
        rf"\g<1>{LIGHT_ICON_GROUND}\g<2>",
        "android light launch_icon_ground",
    )
    records.append({"category": "launch_colors", "path": android_light.relative_to(stage).as_posix()})

    android_dark = stage / "app" / "android" / "app" / "src" / "main" / "res" / "values-night" / "colors.xml"
    _replace_regex(
        android_dark,
        r'(<color name="launch_background_top">)[^<]+(</color>)',
        rf"\g<1>{DARK_BG}\g<2>",
        "android dark launch_background_top",
    )
    _replace_regex(
        android_dark,
        r'(<color name="launch_background_bottom">)[^<]+(</color>)',
        rf"\g<1>{DARK_BG}\g<2>",
        "android dark launch_background_bottom",
    )
    _replace_regex(
        android_dark,
        r'(<color name="launch_icon_ground">)[^<]+(</color>)',
        rf"\g<1>{DARK_ICON_GROUND}\g<2>",
        "android dark launch_icon_ground",
    )
    records.append({"category": "launch_colors", "path": android_dark.relative_to(stage).as_posix()})

    android_styles_v31 = stage / "app" / "android" / "app" / "src" / "main" / "res" / "values-v31" / "styles.xml"
    _replace_exact(
        android_styles_v31,
        '    <style name="LaunchTheme.Mist">\n'
        '        <item name="android:windowSplashScreenAnimatedIcon">@mipmap/ic_launcher</item>\n'
        '    </style>\n'
        '    <style name="LaunchTheme.Night">\n'
        '        <item name="android:windowSplashScreenAnimatedIcon">@mipmap/ic_launcher_night</item>\n'
        '    </style>\n'
        '    <style name="LaunchTheme.Frost">\n'
        '        <item name="android:windowSplashScreenAnimatedIcon">@mipmap/ic_launcher_frost</item>\n'
        '    </style>\n'
        '    <style name="LaunchTheme.Ink">\n'
        '        <item name="android:windowSplashScreenAnimatedIcon">@mipmap/ic_launcher_ink</item>\n'
        '    </style>',
        '    <style name="LaunchTheme.Mist">\n'
        '        <item name="android:windowSplashScreenAnimatedIcon">@drawable/launch_splash_icon</item>\n'
        '    </style>\n'
        '    <style name="LaunchTheme.Night">\n'
        '        <item name="android:windowSplashScreenAnimatedIcon">@drawable/launch_splash_icon</item>\n'
        '    </style>\n'
        '    <style name="LaunchTheme.Frost">\n'
        '        <item name="android:windowSplashScreenAnimatedIcon">@drawable/launch_splash_icon</item>\n'
        '    </style>\n'
        '    <style name="LaunchTheme.Ink">\n'
        '        <item name="android:windowSplashScreenAnimatedIcon">@drawable/launch_splash_icon</item>\n'
        '    </style>',
        "android values-v31 splash icon themes",
    )
    records.append({"category": "launch_colors", "path": android_styles_v31.relative_to(stage).as_posix()})

    android_launch_screen = (
        stage
        / "app"
        / "android"
        / "app"
        / "src"
        / "main"
        / "kotlin"
        / "io"
        / "github"
        / "ccch1mneyyy"
        / "dsh_app"
        / "launch"
        / "LaunchScreen.kt"
    )
    _replace_exact(
        android_launch_screen,
        '    /** The launcher icon\'s own resource for a 桌面图标 [variant] (LauncherIcons.mipmapOf). */\n'
        '    private fun mipmapOf(variant: String): Int = when (LauncherIcons.mipmapOf(variant)) {\n'
        '        "ic_launcher_night" -> R.mipmap.ic_launcher_night\n'
        '        "ic_launcher_frost" -> R.mipmap.ic_launcher_frost\n'
        '        "ic_launcher_ink" -> R.mipmap.ic_launcher_ink\n'
        '        else -> R.mipmap.ic_launcher\n'
        '    }',
        '    /** WebCross transparent adaptive splash mark (drawable-v26/launch_splash_icon.xml + drawable{,-night}/launch_splash_icon_foreground.xml). */\n'
        '    private fun mipmapOf(@Suppress("UNUSED_PARAMETER") variant: String): Int = R.drawable.launch_splash_icon',
        "android LaunchScreen.kt splash mark resource",
    )
    records.append({"category": "launch_animation", "path": android_launch_screen.relative_to(stage).as_posix()})

    # 2. iOS LaunchBackground.colorset + LaunchScreen.storyboard + LaunchChannel.swift
    colorset_dir = stage / "app" / "ios" / "Runner" / "Assets.xcassets" / "LaunchBackground.colorset"
    colorset_dir.mkdir(parents=True, exist_ok=True)
    colorset_json = colorset_dir / "Contents.json"
    colorset_json.write_text(
        json.dumps(
            {
                "colors": [
                    {
                        "color": {
                            "color-space": "srgb",
                            "components": {"alpha": "1.000", "blue": "0xF8", "green": "0xF7", "red": "0xF7"},
                        },
                        "idiom": "universal",
                    },
                    {
                        "appearances": [{"appearance": "luminosity", "value": "dark"}],
                        "color": {
                            "color-space": "srgb",
                            "components": {"alpha": "1.000", "blue": "0x14", "green": "0x11", "red": "0x10"},
                        },
                        "idiom": "universal",
                    },
                ],
                "info": {"author": "xcode", "version": 1},
            },
            indent=2,
        )
        + "\n",
        encoding="utf-8",
    )
    records.append({"category": "launch_colors", "path": colorset_json.relative_to(stage).as_posix()})

    storyboard = stage / "app" / "ios" / "Runner" / "Base.lproj" / "LaunchScreen.storyboard"
    _replace_exact(
        storyboard,
        '<color key="backgroundColor" systemColor="systemBackgroundColor"/>',
        '<color key="backgroundColor" name="LaunchBackground"/>',
        "iOS LaunchScreen.storyboard backgroundColor",
    )
    _replace_regex(
        storyboard,
        r'<image name="LaunchImage" width="\d+" height="\d+"/>',
        f'<image name="LaunchImage" width="{IOS_LAUNCH_POINTS}" height="{IOS_LAUNCH_POINTS}"/>',
        "iOS LaunchScreen.storyboard mark size",
    )
    _replace_exact(
        storyboard,
        '        <systemColor name="systemBackgroundColor">\n'
        '            <color white="1" alpha="1" colorSpace="custom" customColorSpace="genericGamma22GrayColorSpace"/>\n'
        '        </systemColor>',
        '        <namedColor name="LaunchBackground">\n'
        '            <color red="0.96862745098039216" green="0.96862745098039216" blue="0.97254901960784312" alpha="1" colorSpace="custom" customColorSpace="sRGB"/>\n'
        '        </namedColor>',
        "iOS LaunchScreen.storyboard resources",
    )
    records.append({"category": "launch_colors", "path": storyboard.relative_to(stage).as_posix()})

    launch_channel = stage / "app" / "ios" / "Runner" / "LaunchChannel.swift"
    _replace_regex(
        launch_channel,
        r"// iOS's own launch screen is a fixed storyboard:.*?\n  private let channel:",
        "// iOS dismisses LaunchScreen while Flutter draws the same LaunchImage.\n"
        "final class LaunchChannel {\n"
        f"  private static let iconPoints: CGFloat = {IOS_LAUNCH_POINTS}\n\n"
        "  private let channel:",
        "iOS LaunchChannel.swift mark constants",
        flags=re.S,
    )
    _replace_exact(
        launch_channel,
        "let dark = (scene?.traitCollection ?? UITraitCollection.current).userInterfaceStyle == .dark",
        "let traits = scene?.traitCollection ?? UITraitCollection.current\n"
        "    let dark = traits.userInterfaceStyle == .dark",
        "iOS LaunchChannel.swift appearance",
    )
    _replace_exact(
        launch_channel,
        "let page = dark ? 0xFF00_0000 : 0xFFFF_FFFF",
        "let page = dark ? 0xFF10_1114 : 0xFFF7_F7F8",
        "iOS LaunchChannel.swift page colour",
    )
    _replace_exact(
        launch_channel,
        "var reply: [String: Any] = [",
        "let pixels = iconPixels(side: side, traits: traits)\n    var reply: [String: Any] = [",
        "iOS LaunchChannel.swift prepare mark",
    )
    _replace_exact(
        launch_channel,
        '"systemIcon": false,',
        '"systemIcon": pixels != nil,',
        "iOS LaunchChannel.swift mark visibility",
    )
    _replace_exact(
        launch_channel,
        'if let pixels = iconPixels(side: side) { reply["icon"] = FlutterStandardTypedData(bytes: pixels) }',
        'if let pixels { reply["icon"] = FlutterStandardTypedData(bytes: pixels) }',
        "iOS LaunchChannel.swift send mark",
    )
    _replace_regex(
        launch_channel,
        r"  /// The chosen icon as Dart's motion draws it:.*?\n    var pixels = Data",
        "  private static func iconPixels(side: Int, traits: UITraitCollection) -> Data? {\n"
        "    guard side > 0,\n"
        '      let icon = UIImage(named: "LaunchImage", in: .main, compatibleWith: traits)?.cgImage\n'
        "    else { return nil }\n"
        "    var pixels = Data",
        "iOS LaunchChannel.swift read storyboard asset",
        flags=re.S,
    )
    _replace_exact(
        launch_channel,
        "      context.addPath(UIBezierPath(roundedRect: square, cornerRadius: CGFloat(side) * iconCorner).cgPath)\n"
        "      context.clip()\n",
        "",
        "iOS LaunchChannel.swift keep transparent mark bounds",
    )
    _replace_regex(
        launch_channel,
        r"\n  /// Image sets of their own:.*?\n  private static func chosenIcon\(\).*?\n  }\n",
        "",
        "iOS LaunchChannel.swift remove launcher icon selection",
        flags=re.S,
    )
    records.append({"category": "launch_animation", "path": launch_channel.relative_to(stage).as_posix()})

    # 3. HarmonyOS start_window_background
    for rel, hex_val in (
        ("app/ohos/entry/src/main/resources/base/element/color.json", "#F7F7F8"),
        ("app/ohos/entry/src/main/resources/dark/element/color.json", "#101114"),
    ):
        cpath = stage / rel
        data = json.loads(cpath.read_text(encoding="utf-8"))
        matched = False
        for item in data.get("color", []):
            if item.get("name") == "start_window_background":
                item["value"] = hex_val
                matched = True
        if not matched:
            raise ValueError(f"Missing start_window_background in {cpath}")
        cpath.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
        records.append({"category": "launch_colors", "path": rel})

    # 4. Flutter LaunchColors in custom_launch.dart
    custom_launch = stage / "app" / "lib" / "launch" / "custom_launch.dart"
    _replace_regex(
        custom_launch,
        r"abstract final class LaunchColors \{.*?\}",
        "abstract final class LaunchColors {\n"
        "  static const mistTop = Color(0xFFF7F7F8);\n"
        "  static const mistBottom = Color(0xFFF7F7F8);\n"
        "  static const nightTop = Color(0xFF101114);\n"
        "  static const nightBottom = Color(0xFF101114);\n\n"
        "  /// The wordmark: WebCross default ink and paper.\n"
        "  static const ink = Color(0xFF0A0A0A);\n"
        "  static const paper = Color(0xFFF5F5F4);\n"
        "}",
        "Flutter LaunchColors",
        flags=re.S,
    )
    records.append({"category": "launch_colors", "path": custom_launch.relative_to(stage).as_posix()})
    return records


def _inject_feel(stage: Path) -> list[dict]:
    records: list[dict] = []

    feel_dart = stage / "app" / "lib" / "feel" / "feel.dart"
    _replace_exact(
        feel_dart,
        "    haptic(Haptic.launch);\n"
        "    final ready = prefs.value.launchSound && await settled(_launchReady);\n"
        "    if (!identical(pending, _pendingLaunch)) return;\n"
        "    _pendingLaunch = null;\n"
        "    if (ready && _launchLoaded && prefs.value.launchSound) cue(Cue.launch);",
        "    haptic(Haptic.launch);\n"
        "    _pendingLaunch = null;",
        "Feel.launch disable launch audio",
    )
    records.append({"category": "feel", "path": feel_dart.relative_to(stage).as_posix()})

    feel_patterns = stage / "app" / "lib" / "feel" / "feel_patterns.dart"
    _replace_regex(
        feel_patterns,
        r"\blaunch\(\[.*?\]\),",
        "launch([\n"
        "    Beat(120, .20, .55),\n"
        "    Beat(340, .34, .70),\n"
        "    Beat.swell(860, 440, .36, .42),\n"
        "    Beat(1320, .66, .62),\n"
        "    Beat(1860, .22, .68),\n"
        "  ]),",
        "Haptic.launch",
        flags=re.S,
    )
    records.append({"category": "feel", "path": feel_patterns.relative_to(stage).as_posix()})
    return records


def apply_brand_bundle(stage: Path, name_records: list[dict]) -> int:
    """Injects WebCross icons, launch animation, splash colours, and haptics into `stage`."""
    assets_dir = stage / ASSETS_REL
    if not assets_dir.is_dir():
        raise ValueError(f"Missing WebCross brand assets directory: {assets_dir}")

    icon_records = inject_all_icons(stage, assets_dir)
    in_app_records = _inject_in_app_brand_mark(stage)
    activity_records = _inject_activity_glyph(stage)
    color_records = _inject_launch_colors(stage)
    anim_records = _inject_launch_animation(stage)
    feel_records = _inject_feel(stage)

    all_records = [
        *name_records,
        *icon_records,
        *in_app_records,
        *activity_records,
        *color_records,
        *anim_records,
        *feel_records,
    ]
    manifest = {
        "brand": "WebCross Pocket",
        "launchDurationMs": 2900,
        "counts": {
            "appName": len(name_records),
            "icons": len([r for r in icon_records if "path" in r]),
            "inAppBrand": len(in_app_records),
            "activityGlyph": len(activity_records),
            "launchColors": len(color_records),
            "launchAnimation": len(anim_records),
            "feel": len(feel_records),
        },
        "files": all_records,
    }
    (stage / "webcross-brand.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    return len([r for r in all_records if "path" in r])
