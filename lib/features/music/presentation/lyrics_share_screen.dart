import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/utils/app_haptics.dart';
import '../../../core/utils/responsive.dart';

/// A Spotify-inspired lyrics sharing screen where users can select multiple
/// lyric lines, customize the card color theme, preview the card live, and
/// share it as a high-resolution PNG image.
class LyricsShareScreen extends StatefulWidget {
  final String title;
  final String artist;
  final String? artworkUrl;
  final List<String> lines;
  final int initialSelectedIndex;

  const LyricsShareScreen({
    super.key,
    required this.title,
    required this.artist,
    this.artworkUrl,
    required this.lines,
    this.initialSelectedIndex = 0,
  });

  @override
  State<LyricsShareScreen> createState() => _LyricsShareScreenState();
}

class _CardThemePreset {
  final String name;
  final Color background;
  final Color accent;
  final Color textColor;
  final Color secondaryTextColor;

  const _CardThemePreset({
    required this.name,
    required this.background,
    required this.accent,
    this.textColor = Colors.white,
    this.secondaryTextColor = const Color(0xCCFFFFFF),
  });
}

class _LyricsShareScreenState extends State<LyricsShareScreen> {
  static const List<_CardThemePreset> _presets = [
    _CardThemePreset(
      name: 'Charcoal',
      background: Color(0xFF18181B),
      accent: Color(0xFF27272A),
    ),
    _CardThemePreset(
      name: 'Crimson',
      background: Color(0xFF881337),
      accent: Color(0xFFBE123C),
    ),
    _CardThemePreset(
      name: 'Forest',
      background: Color(0xFF14532D),
      accent: Color(0xFF166534),
    ),
    _CardThemePreset(
      name: 'Indigo',
      background: Color(0xFF312E81),
      accent: Color(0xFF4338CA),
    ),
    _CardThemePreset(
      name: 'Teal',
      background: Color(0xFF134E4A),
      accent: Color(0xFF0F766E),
    ),
    _CardThemePreset(
      name: 'Sunset',
      background: Color(0xFF9A3412),
      accent: Color(0xFFC2410C),
    ),
    _CardThemePreset(
      name: 'Cream',
      background: Color(0xFFF5F0E6),
      accent: Color(0xFFE7DFCF),
      textColor: Color(0xFF1C1917),
      secondaryTextColor: Color(0xFF57534E),
    ),
  ];

  final GlobalKey _cardKey = GlobalKey();
  late final Set<int> _selectedIndices;
  int _selectedPresetIndex = 0;
  bool _isSharing = false;

  @override
  void initState() {
    super.initState();
    _selectedIndices = {};
    if (widget.lines.isNotEmpty) {
      final safeIndex = widget.initialSelectedIndex.clamp(0, widget.lines.length - 1);
      _selectedIndices.add(safeIndex);
    }
  }

  List<String> get _selectedLines {
    final sorted = _selectedIndices.toList()..sort();
    return sorted
        .where((i) => i >= 0 && i < widget.lines.length)
        .map((i) => widget.lines[i].trim())
        .where((l) => l.isNotEmpty)
        .toList();
  }

  void _toggleLine(int index) {
    AppHaptics.light(context);
    setState(() {
      if (_selectedIndices.contains(index)) {
        _selectedIndices.remove(index);
      } else {
        _selectedIndices.add(index);
      }
    });
  }

  Future<void> _shareCard() async {
    final selected = _selectedLines;
    if (selected.isEmpty || _isSharing) return;

    setState(() => _isSharing = true);
    try {
      final boundary =
          _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        throw StateError('Card preview not ready');
      }

      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        throw StateError('Could not encode image');
      }

      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/isai_lyrics_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await file.writeAsBytes(byteData.buffer.asUint8List());

      await Share.shareXFiles(
        [XFile(file.path)],
        text: '${selected.join('\n')}\n\n— ${widget.title} · ${widget.artist}',
      );
    } catch (_) {
      // Fallback to plain text sharing if image capture fails.
      await Share.share(
        '${selected.join('\n')}\n\n— ${widget.title} · ${widget.artist}',
      );
    } finally {
      if (mounted) {
        setState(() => _isSharing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final preset = _presets[_selectedPresetIndex];
    final selected = _selectedLines;
    final hPad = Responsive.horizontalPadding(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Share Lyrics'),
        actions: [
          if (_selectedIndices.isNotEmpty)
            TextButton(
              onPressed: () {
                AppHaptics.light(context);
                setState(() => _selectedIndices.clear());
              },
              child: const Text('Clear'),
            ),
        ],
      ),
      body: Responsive.constrainWidth(
        Column(
          children: [
            // Live Spotify-inspired card preview
            Padding(
              padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 12),
              child: RepaintBoundary(
                key: _cardKey,
                child: _LyricsPreviewCard(
                  title: widget.title,
                  artist: widget.artist,
                  artworkUrl: widget.artworkUrl,
                  lines: selected,
                  preset: preset,
                ),
              ),
            ),

            // Color theme preset selector
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: hPad),
                itemCount: _presets.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final p = _presets[index];
                  final isSelected = index == _selectedPresetIndex;
                  return GestureDetector(
                    onTap: () {
                      AppHaptics.light(context);
                      setState(() => _selectedPresetIndex = index);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: p.background,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: isSelected
                              ? Theme.of(context).colorScheme.primary
                              : (isDark ? Colors.white24 : Colors.black12),
                          width: isSelected ? 2.5 : 1,
                        ),
                      ),
                      child: Center(
                        child: Text(
                          p.name,
                          style: TextStyle(
                            color: p.textColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

            const SizedBox(height: 12),

            // Selection hint header
            Padding(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              child: Row(
                children: [
                  Text(
                    'Select lines',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const Spacer(),
                  Text(
                    '${_selectedIndices.length} selected',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),

            // Multi-select lyric lines list
            Expanded(
              child: widget.lines.isEmpty
                  ? const Center(child: Text('No lyrics available to share.'))
                  : ListView.separated(
                      padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 16),
                      itemCount: widget.lines.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (context, index) {
                        final line = widget.lines[index].trim();
                        if (line.isEmpty) return const SizedBox.shrink();
                        final isSelected = _selectedIndices.contains(index);
                        final colorScheme = Theme.of(context).colorScheme;
                        return InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => _toggleLine(index),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? colorScheme.primaryContainer
                                  : colorScheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isSelected
                                    ? colorScheme.primary
                                    : colorScheme.outlineVariant
                                        .withValues(alpha: 0.35),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  isSelected
                                      ? Icons.check_circle_rounded
                                      : Icons.circle_outlined,
                                  size: 20,
                                  color: isSelected
                                      ? colorScheme.primary
                                      : colorScheme.onSurfaceVariant,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    line,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: isSelected
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: isSelected
                                          ? colorScheme.onPrimaryContainer
                                          : colorScheme.onSurface,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
        maxWidth: 680,
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 12),
          child: FilledButton.icon(
            onPressed: selected.isEmpty || _isSharing ? null : _shareCard,
            icon: _isSharing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.share_rounded),
            label: Text(_isSharing ? 'Preparing card...' : 'Share Lyrics Card'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LyricsPreviewCard extends StatelessWidget {
  final String title;
  final String artist;
  final String? artworkUrl;
  final List<String> lines;
  final _CardThemePreset preset;

  const _LyricsPreviewCard({
    required this.title,
    required this.artist,
    this.artworkUrl,
    required this.lines,
    required this.preset,
  });

  @override
  Widget build(BuildContext context) {
    final hasArtwork = artworkUrl != null && artworkUrl!.isNotEmpty;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [preset.background, preset.accent],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: preset.background.withValues(alpha: 0.4),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header: artwork + track info
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: hasArtwork
                      ? CachedNetworkImage(
                          imageUrl: artworkUrl!,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => _fallbackArt(),
                        )
                      : _fallbackArt(),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: preset.textColor,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: preset.secondaryTextColor,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Selected lyrics
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72, maxHeight: 200),
            child: SingleChildScrollView(
              physics: const NeverScrollableScrollPhysics(),
              child: Text(
                lines.isEmpty
                    ? 'Tap lines below to build your lyrics card.'
                    : lines.join('\n'),
                style: TextStyle(
                  color: lines.isEmpty
                      ? preset.secondaryTextColor
                      : preset.textColor,
                  fontSize: lines.length > 4 ? 17 : 20,
                  height: 1.38,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Footer brand mark
          Row(
            children: [
              Icon(
                Icons.music_note_rounded,
                size: 14,
                color: preset.secondaryTextColor,
              ),
              const SizedBox(width: 4),
              Text(
                'ISAI',
                style: TextStyle(
                  color: preset.secondaryTextColor,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2.5,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _fallbackArt() {
    return Container(
      color: Colors.black26,
      child: Icon(
        Icons.music_note_rounded,
        color: preset.textColor.withValues(alpha: 0.7),
      ),
    );
  }
}
