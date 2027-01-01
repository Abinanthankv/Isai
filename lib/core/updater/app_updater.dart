import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:dio/dio.dart';
import 'package:isai/core/network/network_module.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/theme/apple_music_theme.dart';

class AppUpdater {
  static const String localVersion = '1.0.0';
  static const String _methodChannelName = 'com.isai.music/updater';
  static const String _ignoredVersionKey = 'ignored_app_version';

  static const MethodChannel _channel = MethodChannel(_methodChannelName);

  /// Performs version comparison between local version and latest GitHub tag.
  /// Triggers update if latest > local or if strings differ (e.g. build number suffix / patch release).
  static bool _isUpdateAvailable(String local, String latest) {
    try {
      final cleanLocal = local.trim().toLowerCase();
      final cleanLatest = latest.trim().toLowerCase();

      if (cleanLocal == cleanLatest) return false;

      final localParts = cleanLocal.split('.').map((e) => int.tryParse(e.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0).toList();
      final latestParts = cleanLatest.split('.').map((e) => int.tryParse(e.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0).toList();

      for (int i = 0; i < latestParts.length || i < localParts.length; i++) {
        final latestPart = i < latestParts.length ? latestParts[i] : 0;
        final localPart = i < localParts.length ? localParts[i] : 0;
        if (latestPart > localPart) return true;
        if (latestPart < localPart) return false;
      }

      // If numeric version parts are identical (e.g. 1.0.15 vs 1.0.15-patch2), string inequality indicates a new build/release
      return cleanLocal != cleanLatest;
    } catch (_) {
      return local.trim() != latest.trim();
    }
  }

  /// Checks for updates on GitHub.
  /// If [silent] is true, it won't show anything unless there is an update (used on startup).
  /// If [silent] is false, it shows a loading spinner and alerts "Up to date" if no update is found.
  static Future<void> checkForUpdate(BuildContext context, {required bool silent}) async {
    // Only support Android for in-app updates
    if (!Platform.isAndroid) return;

    OverlayEntry? loadingOverlay;
    if (!silent) {
      loadingOverlay = OverlayEntry(
        builder: (context) => Container(
          color: Colors.black45,
          child: Center(
            child: CircularProgressIndicator(color: Theme.of(context).colorScheme.primary),
          ),
        ),
      );
      Overlay.of(context).insert(loadingOverlay);
    }

    try {
      final response = await NetworkModule.createAppDio().get('https://api.github.com/repos/Abinanthankv/Isai/releases/latest');
      loadingOverlay?.remove();

      if (response.statusCode == 200 && response.data != null) {
        final data = response.data as Map<String, dynamic>;
        final tag = data['tag_name']?.toString() ?? '';
        final cleanLatestVersion = tag.replaceAll('v', '');
        final releaseNotes = data['body']?.toString() ?? 'No release notes available.';

        // Retrieve local version dynamically from Gradle via MethodChannel
        String localVer = localVersion;
        try {
          localVer = await _channel.invokeMethod<String>('getAppVersion') ?? localVersion;
        } catch (e) {
          print('[AppUpdater] Failed to get local version: $e');
        }

        // Check if update is available
        final updateAvailable = _isUpdateAvailable(localVer, cleanLatestVersion);

        if (updateAvailable) {
          // Check if this version is ignored (only for silent checks)
          if (silent) {
            final prefs = await SharedPreferences.getInstance();
            final ignored = prefs.getString(_ignoredVersionKey);
            if (ignored == cleanLatestVersion) {
              return;
            }
          }

          // Retrieve device ABI
          String deviceAbi = '';
          try {
            deviceAbi = await _channel.invokeMethod<String>('getDeviceAbi') ?? '';
          } catch (e) {
            print('[AppUpdater] Failed to get device ABI: $e');
          }

          // Extract APK URL and details
          String? downloadUrl;
          String apkName = 'isai-release.apk';
          double fileSizeMb = 0.0;
          
          final assets = data['assets'] as List<dynamic>? ?? [];
          Map<String, dynamic>? targetAsset;

          // 1. Look for a split APK matching the device architecture first (saves bandwidth)
          if (deviceAbi.isNotEmpty) {
            final abiLower = deviceAbi.toLowerCase();
            String? preferredSig;
            if (abiLower.contains('arm64') || abiLower.contains('v8a')) {
              preferredSig = 'v8a'; // our build script maps arm64-v8a to v8a
            } else if (abiLower.contains('v7a') || abiLower.contains('armeabi')) {
              preferredSig = 'v7a'; // our build script maps armeabi-v7a to v7a
            } else if (abiLower.contains('x86_64')) {
              preferredSig = 'x86_64';
            } else if (abiLower.contains('x86')) {
              preferredSig = 'x86';
            }

            if (preferredSig != null) {
              for (final asset in assets) {
                final name = asset['name']?.toString()?.toLowerCase() ?? '';
                if (name.endsWith('.apk') && name.contains(preferredSig)) {
                  targetAsset = asset;
                  break;
                }
              }
            }
          }

          // 2. If no matching split APK is found, try to locate the universal/standard APK
          if (targetAsset == null) {
            final abiSignatures = ['v8a', 'v7a', 'arm64', 'arm', 'x86_64', 'x86'];
            for (final asset in assets) {
              final name = asset['name']?.toString()?.toLowerCase() ?? '';
              if (name.endsWith('.apk')) {
                final containsAbi = abiSignatures.any((sig) => name.contains(sig));
                if (!containsAbi) {
                  targetAsset = asset;
                  break;
                }
              }
            }
          }

          // 3. Fallback to any APK if still not found
          if (targetAsset == null && assets.isNotEmpty) {
            for (final asset in assets) {
              final name = asset['name']?.toString() ?? '';
              if (name.endsWith('.apk')) {
                targetAsset = asset;
                break;
              }
            }
          }

          if (targetAsset != null) {
            downloadUrl = targetAsset['browser_download_url']?.toString();
            apkName = targetAsset['name']?.toString() ?? apkName;
            final bytes = (targetAsset['size'] as num?)?.toDouble() ?? 0.0;
            fileSizeMb = bytes / (1024 * 1024);
          }

          if (downloadUrl != null && context.mounted) {
            _showUpdateModal(
              context,
              localVersion: localVer,
              versionName: tag,
              apkName: apkName,
              fileSizeMb: fileSizeMb,
              releaseNotes: releaseNotes,
              downloadUrl: downloadUrl,
              cleanLatestVersion: cleanLatestVersion,
            );
          }
        } else if (!silent && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('You are on the latest version!')),
          );
        }
      }
    } on DioException catch (e) {
      loadingOverlay?.remove();
      print('[AppUpdater] Update check failed: $e');
      if (!silent && context.mounted) {
        if (e.response?.statusCode == 404) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('You are on the latest version! (No releases found)')),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Failed to check for updates')),
          );
        }
      }
    } catch (e) {
      loadingOverlay?.remove();
      print('[AppUpdater] Update check failed: $e');
      if (!silent && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to check for updates')),
        );
      }
    }
  }

  static void _showUpdateModal(
    BuildContext context, {
    required String localVersion,
    required String versionName,
    required String apkName,
    required double fileSizeMb,
    required String releaseNotes,
    required String downloadUrl,
    required String cleanLatestVersion,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return _UpdateDialogContent(
          localVersion: localVersion,
          versionName: versionName,
          apkName: apkName,
          fileSizeMb: fileSizeMb,
          releaseNotes: releaseNotes,
          downloadUrl: downloadUrl,
          cleanLatestVersion: cleanLatestVersion,
        );
      },
    );
  }
}

class _UpdateDialogContent extends StatefulWidget {
  final String localVersion;
  final String versionName;
  final String apkName;
  final double fileSizeMb;
  final String releaseNotes;
  final String downloadUrl;
  final String cleanLatestVersion;

  const _UpdateDialogContent({
    required this.localVersion,
    required this.versionName,
    required this.apkName,
    required this.fileSizeMb,
    required this.releaseNotes,
    required this.downloadUrl,
    required this.cleanLatestVersion,
  });

  @override
  State<_UpdateDialogContent> createState() => _UpdateDialogContentState();
}

class _UpdateDialogContentState extends State<_UpdateDialogContent> {
  bool _isDownloading = false;
  double _downloadProgress = 0.0;
  String _statusText = 'A new version is ready to install.';
  CancelToken? _cancelToken;

  @override
  void dispose() {
    _cancelToken?.cancel();
    super.dispose();
  }

  Future<void> _startDownload() async {
    setState(() {
      _isDownloading = true;
      _statusText = 'Downloading update...';
      _downloadProgress = 0.0;
    });

    try {
      final tempDir = await getTemporaryDirectory();
      final apkPath = '${tempDir.path}/${widget.apkName}';
      
      _cancelToken = CancelToken();
      await NetworkModule.createAppDio().download(
        widget.downloadUrl,
        apkPath,
        cancelToken: _cancelToken,
        onReceiveProgress: (received, total) {
          if (total != -1) {
            setState(() {
              _downloadProgress = received / total;
            });
          }
        },
      );

      // Trigger installation
      setState(() {
        _statusText = 'Installing update...';
      });
      
      final success = await AppUpdater._channel.invokeMethod('installApk', {'path': apkPath});
      if (success == true) {
        if (mounted) Navigator.pop(context);
      } else {
        throw Exception('Native installation returned false');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _statusText = 'A new version is ready to install.';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to download or install update: $e')),
      );
    }
  }

  List<({bool isHeader, String text, String? emoji})> _parseReleaseEntries(String raw) {
    final entries = <({bool isHeader, String text, String? emoji})>[];
    for (final rawLine in raw.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;

      final headerMatch = RegExp(r'^#{1,4}\s+(.+)$').firstMatch(line);
      if (headerMatch != null) {
        final title = headerMatch.group(1)!.replaceAll('**', '').trim();
        final lower = title.toLowerCase();
        String emoji = '📝';
        if (lower.contains('add') || lower.contains('new') || lower.contains('feat')) {
          emoji = '✨';
        } else if (lower.contains('fix') || lower.contains('bug')) {
          emoji = '🐛';
        } else if (lower.contains('improv') || lower.contains('optim') || lower.contains('perf') || lower.contains('enhanc')) {
          emoji = '⚡';
        } else if (lower.contains('remov') || lower.contains('clean') || lower.contains('delet')) {
          emoji = '🗑️';
        } else if (lower.contains('chang') || lower.contains('updat')) {
          emoji = '🔄';
        } else if (lower.contains('secur')) {
          emoji = '🔒';
        }
        entries.add((isHeader: true, text: title, emoji: emoji));
        continue;
      }

      final cleaned = line
          .replaceFirst(RegExp(r'^[-*•]\s+'), '')
          .replaceAll('**', '')
          .trim();
      if (cleaned.isNotEmpty) {
        entries.add((isHeader: false, text: cleaned, emoji: null));
      }
    }
    if (entries.isEmpty) {
      return const [(isHeader: false, text: 'Bug fixes and performance improvements.', emoji: null)];
    }
    return entries;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final entries = _parseReleaseEntries(widget.releaseNotes);
    final sizeLabel = widget.fileSizeMb > 0
        ? '${widget.fileSizeMb.toStringAsFixed(1)} MB'
        : widget.versionName;

    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.86,
        ),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(32),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.5 : 0.16),
              blurRadius: 28,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Drag handle + circular close button
              Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: IconButton.filledTonal(
                      onPressed: _isDownloading ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded, size: 18),
                      style: IconButton.styleFrom(
                        minimumSize: const Size(34, 34),
                        padding: EdgeInsets.zero,
                        backgroundColor: colorScheme.surfaceContainerHigh,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Hero gradient card
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF5B21B6),
                      Color(0xFF312E81),
                      Color(0xFF172554),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: Colors.black,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.35),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.music_note_rounded,
                        color: Color(0xFFC084FC),
                        size: 32,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Text(
                                'Isai',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.4,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Text(
                                  'Update',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 6,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  widget.localVersion,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const Icon(Icons.chevron_right_rounded, color: Colors.white70, size: 18),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  widget.cleanLatestVersion,
                                  style: const TextStyle(
                                    color: Color(0xFF1E1B4B),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Maintainer card
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: const Color(0xFF8B5CF6),
                      child: const Text(
                        'AK',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Abinanthankv',
                            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          Text(
                            _isDownloading ? _statusText : 'Made this version for you',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '@Abinanthankv',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // What's new header + size
              Row(
                children: [
                  Text(
                    "What's new",
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                  ),
                  const Spacer(),
                  Text(
                    sizeLabel,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Scrollable checkmark highlights
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_isDownloading) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 14),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      widget.apkName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ),
                                  Text(
                                    '${(_downloadProgress * 100).toInt()}%',
                                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                          color: colorScheme.primary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: LinearProgressIndicator(
                                  value: _downloadProgress > 0 ? _downloadProgress : null,
                                  minHeight: 6,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      ...entries.map((entry) {
                        if (entry.isHeader) {
                          return Padding(
                            padding: const EdgeInsets.only(top: 10, bottom: 8),
                            child: Row(
                              children: [
                                Text(
                                  entry.emoji ?? '📝',
                                  style: const TextStyle(fontSize: 15),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  entry.text,
                                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        color: colorScheme.primary,
                                        letterSpacing: -0.1,
                                      ),
                                ),
                              ],
                            ),
                          );
                        }

                        final colonIndex = entry.text.indexOf(':');
                        final hasLeadTitle = colonIndex > 0 && colonIndex < 48;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10, left: 4),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                margin: const EdgeInsets.only(top: 7),
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: colorScheme.primary.withValues(alpha: 0.75),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: hasLeadTitle
                                    ? Text.rich(
                                        TextSpan(
                                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                                height: 1.4,
                                                color: colorScheme.onSurface,
                                              ),
                                          children: [
                                            TextSpan(
                                              text: entry.text.substring(0, colonIndex + 1),
                                              style: const TextStyle(fontWeight: FontWeight.w700),
                                            ),
                                            TextSpan(
                                              text: entry.text.substring(colonIndex + 1),
                                            ),
                                          ],
                                        ),
                                      )
                                    : Text(
                                        entry.text,
                                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                              height: 1.4,
                                              color: colorScheme.onSurface,
                                            ),
                                      ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Bottom pill action row: Later + Download
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: OutlinedButton(
                      onPressed: _isDownloading ? null : () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                        side: BorderSide(color: colorScheme.outlineVariant),
                        shape: const StadiumBorder(),
                      ),
                      child: const Text(
                        'Later',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 3,
                    child: FilledButton.icon(
                      onPressed: _isDownloading ? null : _startDownload,
                      icon: _isDownloading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download_rounded, size: 20),
                      label: Text(
                        _isDownloading ? 'Downloading...' : 'Download',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                        shape: const StadiumBorder(),
                        backgroundColor: isDark ? colorScheme.primary : const Color(0xFF14181F),
                        foregroundColor: isDark ? colorScheme.onPrimary : Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
              Center(
                child: TextButton(
                  onPressed: _isDownloading
                      ? null
                      : () async {
                          final prefs = await SharedPreferences.getInstance();
                          await prefs.setString(
                            AppUpdater._ignoredVersionKey,
                            widget.cleanLatestVersion,
                          );
                          if (mounted) Navigator.pop(context);
                        },
                  child: Text(
                    'Ignore this version',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
