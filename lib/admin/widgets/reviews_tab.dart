import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../admin/services/admin_service.dart';
import '../../theme/app_colors.dart' as app_colors;
import '../../theme/app_text.dart';
import '../../ui/states.dart';

class ReviewsTab extends StatefulWidget {
  const ReviewsTab({super.key, required this.service});
  final AdminService service;

  @override
  State<ReviewsTab> createState() => _ReviewsTabState();
}

class _ReviewsTabState extends State<ReviewsTab> {
  List<AppReview> _reviews = [];
  bool _loading = true;
  String? _error;
  String _filter = 'all'; // all, pending, approved, rejected

  @override
  void initState() {
    super.initState();
    _loadReviews();
  }

  Future<void> _loadReviews() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.service.getAppReviews(_filter);
      if (mounted) {
        setState(() {
          _reviews = result.reviews;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to load reviews: ${e.toString()}';
          _loading = false;
        });
      }
    }
  }

  Future<void> _moderateReview(String reviewId, String action) async {
    try {
      await widget.service.moderateAppReview(reviewId, action);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Review ${action}d successfully')),
      );
      _loadReviews();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to ${action} review: ${e.toString()}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _reviews.isEmpty) {
      return StatusLoading();
    }

    return RefreshIndicator(
      onRefresh: _loadReviews,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHeader(),
            const SizedBox(height: 24),
            _buildFilterTabs(),
            const SizedBox(height: 16),
            if (_error != null) _buildError(),
            if (_reviews.isEmpty && !_loading) _buildEmpty(),
            if (_reviews.isNotEmpty) _buildReviewsList(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() => Row(
        children: [
          const Icon(Icons.rate_review, size: 24, color: app_colors.P.primary),
          const SizedBox(width: 12),
          Text(
            'App Reviews',
            style: AppText.displayLG.copyWith(fontSize: 24, fontWeight: FontWeight.w700),
          ),
          const Spacer(),
          Text(
            '${_reviews.where((r) => r.moderationStatus == 'pending').length} pending',
            style: AppText.caption.copyWith(color: app_colors.P.muted),
          ),
        ],
      );

  Widget _buildFilterTabs() => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _FilterTab(label: 'All', selected: _filter == 'all', onTap: () => _setFilter('all')),
            _FilterTab(label: 'Pending', selected: _filter == 'pending', onTap: () => _setFilter('pending')),
            _FilterTab(label: 'Approved', selected: _filter == 'approved', onTap: () => _setFilter('approved')),
            _FilterTab(label: 'Rejected', selected: _filter == 'rejected', onTap: () => _setFilter('rejected')),
          ],
        ),
      );

  void _setFilter(String filter) {
    if (_filter != filter) {
      setState(() => _filter = filter);
      _loadReviews();
    }
  }

  Widget _buildError() => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.redAccent.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.redAccent.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            const Icon(Icons.error_outline, color: Colors.redAccent),
            const SizedBox(width: 12),
            Expanded(child: Text(_error!, style: const TextStyle(color: Colors.redAccent))),
            TextButton(onPressed: _loadReviews, child: const Text('Retry')),
          ],
        ),
      );

  Widget _buildEmpty() => Panel(
        icon: Icons.inbox_outlined,
        title: 'No reviews',
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Text('No reviews match the current filter.', textAlign: TextAlign.center),
          ),
        ),
      );

  Widget _buildReviewsList() => ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: _reviews.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (context, index) => _ReviewCard(
          review: _reviews[index],
          onApprove: () => _moderateReview(_reviews[index].id, 'approve'),
          onReject: () => _moderateReview(_reviews[index].id, 'reject'),
        ),
      );
}

class _FilterTab extends StatelessWidget {
  const _FilterTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: FilterChip(
          label: Text(label),
          selected: selected,
          onSelected: (_) => onTap(),
          backgroundColor: app_colors.P.surface,
          selectedColor: app_colors.P.primary.withValues(alpha: 0.15),
          labelStyle: TextStyle(
            color: selected ? app_colors.P.primary : app_colors.P.muted,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
          side: BorderSide(
            color: selected ? app_colors.P.primary : app_colors.P.border,
          ),
        ),
      );
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({
    required this.review,
    required this.onApprove,
    required this.onReject,
  });
  final AppReview review;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final statusColor = switch (review.moderationStatus) {
      'approved' => Colors.green,
      'rejected' => Colors.red,
      _ => Colors.orange,
    };
    final statusIcon = switch (review.moderationStatus) {
      'approved' => Icons.check_circle,
      'rejected' => Icons.cancel,
      _ => Icons.hourglass_empty,
    };

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: app_colors.P.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: app_colors.P.border.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: app_colors.P.primary.withValues(alpha: 0.15),
                child: Text(
                  review.userEmail?.isNotEmpty == true ? review.userEmail![0].toUpperCase() : '?',
                  style: const TextStyle(color: app_colors.P.primary, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      review.userEmail ?? 'Unknown user',
                      style: AppText.body.copyWith(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      'Submitted ${_formatDate(review.createdAt)}',
                      style: AppText.caption.copyWith(color: app_colors.P.muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              Icon(statusIcon, color: statusColor, size: 20),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  review.moderationStatus.toUpperCase(),
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: List.generate(5, (index) {
              final star = index + 1;
              return Icon(
                star <= review.rating ? Icons.star : Icons.star_border,
                color: star <= review.rating ? app_colors.P.primary : app_colors.P.muted,
                size: 18,
              );
            }),
          ),
          if (review.text != null && review.text!.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              review.text!,
              style: AppText.body.copyWith(height: 1.5),
            ),
          ],
          if (review.consentPublicTestimonial) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: app_colors.P.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(Icons.public, size: 14, color: app_colors.P.primary),
                  const SizedBox(width: 6),
                  Text(
                    'Consented to public testimonial use',
                    style: AppText.caption.copyWith(color: app_colors.P.primary, fontSize: 11),
                  ),
                ],
              ),
            ),
          ],
          if (review.moderationStatus == 'pending') ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onReject,
                    icon: const Icon(Icons.cancel, size: 18),
                    label: const Text('Reject'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.red,
                      side: const BorderSide(color: Colors.red),
                      minimumSize: const Size.fromHeight(36),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onApprove,
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text('Approve'),
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.green,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(36),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],  // Close Column children
      ),
    );
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final diff = now.difference(date);
    if (diff.inDays > 0) return '${diff.inDays}d ago';
    if (diff.inHours > 0) return '${diff.inHours}h ago';
    if (diff.inMinutes > 0) return '${diff.inMinutes}m ago';
    return 'Just now';
  }
}