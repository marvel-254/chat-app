import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/app_release.dart';
import '../../models/app_review_submission.dart';
import '../../app_constants.dart';
import '../../services/app_review_service.dart';
import '../../services/app_update.dart';
import '../../services/release_history_service.dart';
import '../../services/supabase.dart';
import '../../ui/errors.dart';
import '../../widgets/responsive_app_shell.dart';

typedef ReleaseHistoryLoader = Future<List<AppRelease>> Function();

class AboutAppScreen extends StatefulWidget {
  const AboutAppScreen({
    super.key,
    this.loadReleases,
    this.reviewService,
  });

  final ReleaseHistoryLoader? loadReleases;
  final AppReviewService? reviewService;

  @override
  State<AboutAppScreen> createState() => _AboutAppScreenState();
}

class _AboutAppScreenState extends State<AboutAppScreen> {
  List<AppRelease> _releases = const [];
  bool _loadingRelease = true;
  String? _releaseError;

  String? _reviewError;
  String? _reviewSuccess;
  bool _submittingReview = false;
  int _selectedRating = 0;
  final _reviewController = TextEditingController();
  bool _consentPublic = false;
  bool _hasExistingReview = false;

  @override
  void initState() {
    super.initState();
    _loadLatestRelease();
    _loadExistingReview();
  }

  @override
  void dispose() {
    _reviewController.dispose();
    super.dispose();
  }

  Future<void> _loadExistingReview() async {
    try {
      final user = Supa.currentUser;
      if (user == null) return;
      final response = await Supa.client
          .from('app_reviews')
          .select('rating, text, consent_public_testimonial, moderation_status')
          .eq('user_id', user.id)
          .maybeSingle();
      if (response != null && response['moderation_status'] == 'pending') {
        if (!mounted) return;
        setState(() {
          _selectedRating = response['rating'] as int;
          _reviewController.text = response['text'] as String;
          _consentPublic = response['consent_public_testimonial'] as bool;
          _hasExistingReview = true;
        });
      }
    } catch (_) {
      // Ignore - no existing review or error loading
    }
  }

  Future<void> _loadLatestRelease() async {
    if (!mounted) return;
    setState(() {
      _loadingRelease = true;
      _releaseError = null;
    });
    try {
      final releases = await (widget.loadReleases?.call() ??
          ReleaseHistoryService().fetchReleases());
      if (!mounted) return;
      setState(() {
        _releases = releases;
        _loadingRelease = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingRelease = false;
        _releaseError =
            'Could not load release notes. ${friendlyErrorMessage(e)}';
      });
    }
  }

  Future<void> _submitReview() async {
    if (_selectedRating == 0) {
      setState(() => _reviewError = 'Please select a rating.');
      return;
    }
    if (_reviewController.text.trim().isEmpty) {
      setState(() => _reviewError = 'Please write a review.');
      return;
    }
    setState(() {
      _submittingReview = true;
      _reviewError = null;
      _reviewSuccess = null;
    });

    try {
      final submission = AppReviewSubmission(
        rating: _selectedRating,
        text: _reviewController.text,
        consentPublicTestimonial: _consentPublic,
      );
      await (widget.reviewService ?? AppReviewService.supabase())
          .submit(submission);
      if (!mounted) return;
      setState(() {
        _submittingReview = false;
        _hasExistingReview = true;
        _reviewSuccess = _hasExistingReview
            ? (_consentPublic
                ? 'Your review has been updated and remains pending admin approval.'
                : 'Your review has been updated and remains pending admin approval.')
            : (_consentPublic
                ? 'Your review is pending admin approval. If approved, it may be shown as an anonymized testimonial.'
                : 'Your review is pending admin approval and will not be used as a public testimonial.');
        _selectedRating = 0;
        _reviewController.clear();
        _consentPublic = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submittingReview = false;
        _reviewError = 'Failed to submit review: ${friendlyErrorMessage(e)}';
      });
    }
  }

  Future<void> _openLink(Uri uri) async {
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open that page.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open that page.')),
        );
      }
    }
  }

  Future<void> _openRelease(String? url) async {
    final trimmedUrl = url?.trim();
    final fallback = Uri.parse(
      'https://github.com/marvel-254/chat-app/releases',
    );
    final uri = trimmedUrl == null || trimmedUrl.isEmpty
        ? fallback
        : Uri.tryParse(trimmedUrl) ?? fallback;
    try {
      final launched =
          await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open the release page.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open the release page.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => ResponsiveAppShell(
        title: 'About App',
        navIndex: 0, // Settings is no longer a primary nav destination
        showBottomNavigation: false,
        leading: IconButton(
            icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Center(
                  child: Column(
                    children: [
                      Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .primary
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Icon(
                          Icons.chat_bubble_outline_rounded,
                          color: Theme.of(context).colorScheme.primary,
                          size: 48,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'BRO',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        appVersion.isEmpty
                            ? 'Development build'
                            : 'Version $appVersion${buildNumber.isNotEmpty ? ' (build $buildNumber)' : ''}',
                        style: TextStyle(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                            fontSize: 15),
                      ),
                      if (buildNumber.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Build $buildNumber',
                          style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                              fontSize: 12),
                        ),
                      ],
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () => AppUpdate.checkNow(
                            context: context,
                            currentVersion: appVersion,
                          ),
                          icon: const Icon(Icons.system_update_alt),
                          label: const Text('Check for updates'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 32),
                Text('Release Notes',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                if (_loadingRelease)
                  const Center(child: CircularProgressIndicator())
                else if (_releaseError != null)
                  _ReleaseErrorCard(
                    message: _releaseError!,
                    onRetry: _loadLatestRelease,
                    onOpenReleases: () => _openRelease(null),
                  )
                else if (_releases.isEmpty)
                  _ReleaseEmptyCard(onOpenReleases: () => _openRelease(null))
                else
                  ..._releases.map(
                    (release) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _ReleaseNotesCard(
                        tag: release.tag,
                        name: release.name,
                        publishedAt: release.publishedAt,
                        notes: release.notes,
                        onOpenRelease: () => _openRelease(release.htmlUrl),
                      ),
                    ),
                  ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () => _openRelease(null),
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('View all releases'),
                  ),
                ),
                const SizedBox(height: 32),
                Text('About',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                const Text(
                  'BRO is a beautifully dark messaging app built for people who care about privacy, design, and control. No tracking, no ads, no compromises.',
                  style: TextStyle(height: 1.6),
                ),
                const SizedBox(height: 24),
                Text('Open Source',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                const Text(
                  'BRO is open source software. The source code is available on GitHub.',
                  style: TextStyle(height: 1.6),
                ),
                const SizedBox(height: 12),
                Material(
                  color: Colors.transparent,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.code_outlined),
                    title: const Text('View on GitHub'),
                    subtitle: const Text('github.com/marvel-254/chat-app'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openLink(
                      Uri.parse('https://github.com/marvel-254/chat-app'),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Text('Legal',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                Material(
                  color: Colors.transparent,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.article_outlined),
                    title: const Text('Privacy Policy'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openLink(
                      Uri.parse(
                          'https://bro.omixsystems.store/legal/privacy.html'),
                    ),
                  ),
                ),
                Material(
                  color: Colors.transparent,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.description_outlined),
                    title: const Text('Terms of Service'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openLink(
                      Uri.parse(
                          'https://bro.omixsystems.store/legal/terms.html'),
                    ),
                  ),
                ),
                Material(
                  color: Colors.transparent,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.policy_outlined),
                    title: const Text('Open Source Licenses'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => showLicensePage(context: context),
                  ),
                ),
                const SizedBox(height: 24),
                Text('Support',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                Material(
                  color: Colors.transparent,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.bug_report_outlined),
                    title: const Text('Report a bug'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openLink(
                      Uri.parse('https://help.omixsystems.store'),
                    ),
                  ),
                ),
                Material(
                  color: Colors.transparent,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.lightbulb_outline),
                    title: const Text('Request a feature'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openLink(
                      Uri.parse('https://help.omixsystems.store'),
                    ),
                  ),
                ),
                Material(
                  color: Colors.transparent,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.email_outlined),
                    title: const Text('Contact support'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openLink(
                      Uri.parse('https://help.omixsystems.store'),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                const SizedBox(height: 24),
                Text('Write a Review',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                if (_hasExistingReview) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: Theme.of(context)
                              .colorScheme
                              .primary
                              .withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.pending_outlined,
                            color: Theme.of(context).colorScheme.primary,
                            size: 20),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'You have a pending review. You can update it below.',
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.primary,
                                fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ] else ...[
                  const Text(
                    'Your review will be submitted for admin approval. You can update it while it\'s pending.',
                    style: TextStyle(height: 1.5, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                ],
                _ReviewForm(
                  selectedRating: _selectedRating,
                  onRatingChanged: (r) => setState(() => _selectedRating = r),
                  reviewController: _reviewController,
                  consentPublic: _consentPublic,
                  onConsentChanged: (v) => setState(() => _consentPublic = v),
                  onSubmit: _submitReview,
                  submitting: _submittingReview,
                  error: _reviewError,
                  success: _reviewSuccess,
                ),
              ],
            ),
          ),
        ),
      );
}

class _ReleaseErrorCard extends StatelessWidget {
  const _ReleaseErrorCard({
    required this.message,
    required this.onRetry,
    required this.onOpenReleases,
  });
  final String message;
  final VoidCallback onRetry;
  final VoidCallback onOpenReleases;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.redAccent.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.redAccent.withValues(alpha: 0.3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.error_outline,
                    color: Colors.redAccent, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    message,
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: onRetry,
              child: const Text('Retry'),
            ),
            TextButton.icon(
              onPressed: onOpenReleases,
              icon: const Icon(Icons.open_in_new),
              label: const Text('Open GitHub releases'),
            ),
          ],
        ),
      );
}

class _ReleaseEmptyCard extends StatelessWidget {
  const _ReleaseEmptyCard({required this.onOpenReleases});

  final VoidCallback onOpenReleases;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color:
                  Theme.of(context).colorScheme.outline.withValues(alpha: 0.3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('No published release notes are available yet.'),
            TextButton.icon(
              onPressed: onOpenReleases,
              icon: const Icon(Icons.open_in_new),
              label: const Text('Open GitHub releases'),
            ),
          ],
        ),
      );
}

class _ReleaseNotesCard extends StatelessWidget {
  const _ReleaseNotesCard({
    required this.tag,
    required this.name,
    this.publishedAt,
    required this.notes,
    required this.onOpenRelease,
  });
  final String tag;
  final String name;
  final DateTime? publishedAt;
  final String notes;
  final VoidCallback onOpenRelease;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color:
                Theme.of(context).colorScheme.outline.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Theme.of(context)
                      .colorScheme
                      .primary
                      .withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  tag,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (publishedAt != null)
                Text(
                  'Published ${_formatDate(publishedAt!)}',
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 12),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            name,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (notes.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              notes,
              style: const TextStyle(height: 1.6),
            ),
          ],
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: onOpenRelease,
              icon: const Icon(Icons.open_in_new),
              label: const Text('View release'),
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime date) {
    final local = date.toLocal();
    return '${local.day}/${local.month}/${local.year}';
  }
}

class _ReviewForm extends StatefulWidget {
  const _ReviewForm({
    required this.selectedRating,
    required this.onRatingChanged,
    required this.reviewController,
    required this.consentPublic,
    required this.onConsentChanged,
    required this.onSubmit,
    required this.submitting,
    this.error,
    this.success,
  });
  final int selectedRating;
  final ValueChanged<int> onRatingChanged;
  final TextEditingController reviewController;
  final bool consentPublic;
  final ValueChanged<bool> onConsentChanged;
  final Future<void> Function() onSubmit;
  final bool submitting;
  final String? error;
  final String? success;

  @override
  State<_ReviewForm> createState() => _ReviewFormState();
}

class _ReviewFormState extends State<_ReviewForm> {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color:
                Theme.of(context).colorScheme.outline.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Your Rating',
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Row(
            children: List.generate(5, (index) {
              final star = index + 1;
              return IconButton(
                icon: Icon(
                  star <= widget.selectedRating
                      ? Icons.star
                      : Icons.star_border,
                  color: widget.selectedRating >= star
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                  size: 28,
                ),
                onPressed: () => widget.onRatingChanged(star),
              );
            }),
          ),
          const SizedBox(height: 16),
          Text('Your Review',
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          TextField(
            controller: widget.reviewController,
            maxLines: 4,
            maxLength: 1000,
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              hintText: 'What do you think about BRO?',
              hintStyle: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
              filled: true,
              fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                    color: Theme.of(context).colorScheme.primary, width: 1.5),
              ),
              counterStyle: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: 12),
          CheckboxListTile(
            value: widget.consentPublic,
            onChanged: (value) {
              if (value != null) widget.onConsentChanged(value);
            },
            title: const Text(
              'Allow this review to be used as a public testimonial (anonymized)',
              style: TextStyle(fontSize: 13),
            ),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            dense: true,
          ),
          if (widget.error != null) ...[
            const SizedBox(height: 8),
            Text(
              widget.error!,
              style: const TextStyle(color: Colors.redAccent, fontSize: 13),
            ),
          ],
          if (widget.success != null) ...[
            const SizedBox(height: 8),
            Text(
              widget.success!,
              style: const TextStyle(color: Colors.greenAccent, fontSize: 13),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: widget.submitting ? null : widget.onSubmit,
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.primary,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
            child: widget.submitting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Submit Review'),
          ),
        ],
      ),
    );
  }
}
