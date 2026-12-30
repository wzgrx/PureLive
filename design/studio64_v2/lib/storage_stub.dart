typedef ServerReviewsPayload = ({
  int revision,
  Map<String, String> reviews,
  Map<String, String> notes,
});

typedef ServerReviewSaveResult = ({
  bool ok,
  bool conflict,
  int? revision,
  Map<String, String>? serverReviews,
  Map<String, String>? serverNotes,
});

Map<String, dynamic> loadDeskStorage() => <String, dynamic>{};

bool saveDeskStorage(Map<String, dynamic> value) => true;

Future<({int rendered, int total})?> fetchFramesStatus() async => null;

Future<ServerReviewsPayload?> fetchServerReviews() async => null;

Future<ServerReviewSaveResult> saveServerReviews(
  Map<String, String> reviews,
  Map<String, String> notes, {
  required int baseRevision,
}) async => (
  ok: false,
  conflict: false,
  revision: null,
  serverReviews: null,
  serverNotes: null,
);

String? initialFragmentKey() => null;

String? initialQueryParam(String name) => null;
