class AppReviewSubmission {
  const AppReviewSubmission({
    required this.rating,
    required this.text,
    required this.consentPublicTestimonial,
  });

  final int rating;
  final String text;
  final bool consentPublicTestimonial;

  Map<String, dynamic> toRpcParameters() => {
        'p_rating': rating,
        'p_text': text.trim(),
        'p_consent_public_testimonial': consentPublicTestimonial,
      };
}
