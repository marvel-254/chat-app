import 'package:bro_chat/models/app_review_submission.dart';
import 'package:bro_chat/services/updates/app_review_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('submits rating, trimmed text, and explicit consent', () async {
    AppReviewSubmission? submitted;
    final service = AppReviewService(
      submitter: (review) async {
        submitted = review;
      },
    );
    const review = AppReviewSubmission(
      rating: 5,
      text: '  Great app  ',
      consentPublicTestimonial: true,
    );

    await service.submit(review);

    expect(submitted, same(review));
    expect(review.toRpcParameters(), {
      'p_rating': 5,
      'p_text': 'Great app',
      'p_consent_public_testimonial': true,
    });
  });

  test('rejects invalid ratings and empty or oversized reviews', () async {
    final service = AppReviewService(submitter: (_) async {});

    await expectLater(
      service.submit(
        const AppReviewSubmission(
          rating: 0,
          text: 'Review text',
          consentPublicTestimonial: false,
        ),
      ),
      throwsArgumentError,
    );
    await expectLater(
      service.submit(
        const AppReviewSubmission(
          rating: 5,
          text: '  ',
          consentPublicTestimonial: false,
        ),
      ),
      throwsArgumentError,
    );
    await expectLater(
      service.submit(
        AppReviewSubmission(
          rating: 5,
          text: List.filled(1001, 'x').join(),
          consentPublicTestimonial: false,
        ),
      ),
      throwsArgumentError,
    );
  });

  test('propagates backend submission failures without claiming success',
      () async {
    final service = AppReviewService(
      submitter: (_) async => throw StateError('offline'),
    );

    await expectLater(
      service.submit(
        const AppReviewSubmission(
          rating: 4,
          text: 'A review',
          consentPublicTestimonial: true,
        ),
      ),
      throwsA(isA<StateError>()),
    );
  });
}
