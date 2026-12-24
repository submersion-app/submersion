import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/services/export/shared/file_export_utils.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/share_anchor.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/services/certification_card_renderer.dart';
import 'package:submersion/features/certifications/presentation/services/certification_file_names.dart';
import 'package:submersion/features/certifications/presentation/certification_title_l10n.dart';
import 'package:submersion/features/certifications/domain/certification_title.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_context.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/features/demo_mode/presentation/demo_seal_guard.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';

/// Bottom sheet for sharing a certification as an image.
///
/// Provides two sharing options:
/// - Share as Card: Generates a credit card-style certification image
/// - Share as Certificate: Generates a formal certificate document
class CertificationShareSheet extends ConsumerStatefulWidget {
  /// The certification to share.
  final Certification certification;

  /// The name of the diver holding this certification.
  final String diverName;

  const CertificationShareSheet({
    super.key,
    required this.certification,
    required this.diverName,
  });

  @override
  ConsumerState<CertificationShareSheet> createState() =>
      _CertificationShareSheetState();
}

class _CertificationShareSheetState
    extends ConsumerState<CertificationShareSheet> {
  bool _isExporting = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // The subtitle titles a custom level through the catalog, which can
    // arrive after the first frame (issue #690).
    ref.watch(certificationCatalogSyncProvider);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Title
            Text(
              context.l10n.certifications_share_title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),

            // Subtitle with certification name
            Text(
              certificationTitleL10n(
                widget.certification,
                context.l10n,
                catalog: context.certificationCatalog,
              ),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 24),

            // Share options
            _ShareOptionTile(
              icon: Icons.credit_card,
              title: context.l10n.certifications_share_option_card_title,
              subtitle: context.l10n.certifications_share_option_card_subtitle,
              onTap: _isExporting ? null : _shareAsCard,
              isLoading: _isExporting,
            ),
            const SizedBox(height: 12),
            _ShareOptionTile(
              icon: Icons.article_outlined,
              title: context.l10n.certifications_share_option_certificate_title,
              subtitle:
                  context.l10n.certifications_share_option_certificate_subtitle,
              onTap: _isExporting ? null : _shareAsCertificate,
              isLoading: _isExporting,
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Future<void> _shareAsCard(Rect? anchor) async {
    if (!demoSealGuard(context, DemoSealedFeature.share)) {
      return;
    }
    // Read before the first await: the context is not used across gaps.
    final catalog = context.certificationCatalog;
    setState(() => _isExporting = true);

    try {
      final bytes = await CertificationCardRenderer.generateCardImage(
        certification: widget.certification,
        diverName: widget.diverName,
        l10n: context.l10n,
        catalog: catalog,
      );
      if (bytes == null) {
        throw Exception('Failed to generate card image');
      }

      final filename = certificationImageFileName(
        certificationTitle(widget.certification, catalog: catalog),
        CertificationImage.card,
      );

      // No temp folder or share sheet in a browser: it downloads.
      if (HostPlatform.isWeb) {
        if (mounted) Navigator.of(context).pop();
        await saveAndShareFileBytes(bytes, filename, 'image/png');
        return;
      }

      if (!canShareFiles) return await _saveImage(bytes, filename);

      // Save to temp file
      final tempDir = await getTemporaryDirectory();
      final file = File(p.join(tempDir.path, filename));
      await file.writeAsBytes(bytes);

      // Pop before sharing to avoid UI issues
      if (mounted) Navigator.of(context).pop();

      // Share the file
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'image/png')],
          sharePositionOrigin: anchor,
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _isExporting = false);
        _showError(context.l10n.certifications_share_error_card('$e'));
      }
    }
  }

  Future<void> _shareAsCertificate(Rect? anchor) async {
    if (!demoSealGuard(context, DemoSealedFeature.share)) {
      return;
    }
    // Read before the first await: the context is not used across gaps.
    final catalog = context.certificationCatalog;
    setState(() => _isExporting = true);

    try {
      final cert = widget.certification;
      final bytes = await CertificationCardRenderer.generateCertificateImage(
        certification: cert,
        diverName: widget.diverName,
        l10n: context.l10n,
        dateFormat: ref.read(dateFormatProvider),
        catalog: catalog,
      );
      if (bytes == null) {
        throw Exception('Failed to generate certificate image');
      }

      final filename = certificationImageFileName(
        certificationTitle(widget.certification, catalog: catalog),
        CertificationImage.certificate,
      );

      // No temp folder or share sheet in a browser: it downloads.
      if (HostPlatform.isWeb) {
        if (mounted) Navigator.of(context).pop();
        await saveAndShareFileBytes(bytes, filename, 'image/png');
        return;
      }

      if (!canShareFiles) return await _saveImage(bytes, filename);

      // Save to temp file
      final tempDir = await getTemporaryDirectory();
      final file = File(p.join(tempDir.path, filename));
      await file.writeAsBytes(bytes);

      // Pop before sharing to avoid UI issues
      if (mounted) Navigator.of(context).pop();

      // Share the file
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'image/png')],
          sharePositionOrigin: anchor,
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _isExporting = false);
        _showError(context.l10n.certifications_share_error_certificate('$e'));
      }
    }
  }

  /// Closes this sheet and saves the image where the diver picks, where the
  /// share sheet takes no files (Linux, issue #3606).
  Future<void> _saveImage(List<int> bytes, String filename) async {
    if (!mounted) return;
    // Taken before the pop: the result is reported after this sheet is gone.
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    final errorColor = Theme.of(context).colorScheme.error;
    Navigator.of(context).pop();
    try {
      final saved = await saveImageToFile(
        bytes,
        filename,
        dialogTitle: l10n.transfer_export_optionSaveTitle,
      );
      if (saved == null) return;
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.media_overlayExport_saved)),
      );
    } on Object catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.media_siteAttachment_saveError('$e')),
          backgroundColor: errorColor,
        ),
      );
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }
}

/// A tile widget for share options.
class _ShareOptionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  /// Receives the tile's screen rect, so the iPad share popover can anchor to
  /// the tapped option. Captured at tap time because this sheet dismisses
  /// itself before the share sheet opens.
  final void Function(Rect? anchor)? onTap;
  final bool isLoading;

  const _ShareOptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Semantics(
      button: true,
      label: '$title. $subtitle',
      child: Card(
        margin: EdgeInsets.zero,
        child: InkWell(
          onTap: onTap == null ? null : () => onTap!(shareAnchorFrom(context)),
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    icon,
                    color: theme.colorScheme.onPrimaryContainer,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isLoading)
                  const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  Icon(
                    Icons.chevron_right,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
