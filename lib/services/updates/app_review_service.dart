import '../models/app_review_submission.dart';
import 'supabase.dart';

typedef AppReviewSubmitter = Future<void> Function(AppReviewSubmission review);

class AppReviewService {
  const AppReviewService({required AppReviewSubmitter submitter})
      : _submitter = submitter;

  factory AppReviewService.supabase() => AppReviewService(
        submitter: (review) async {
          await Supa.client.rpc(
            'submit_app_review',
            params: review.toRpcParameters(),
          );
        },
      );

  final AppReviewSubmitter _submitter;

  Future<void> submit(AppReviewSubmission review) async {
    if (review.rating < 1 || review.rating > 5) {
      throw ArgumentError.value(
          review.rating, 'rating', 'Must be 1 through 5.');
    }
    final text = review.text.trim();
    if (text.isEmpty || text.length > 1000) {
      throw ArgumentError.value(
        review.text,
        'text',
        'Must contain between 1 and 1000 characters.',
      );
    }
    await _submitter(review);
  }
}
