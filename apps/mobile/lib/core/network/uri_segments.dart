// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// The decoded path segments of [uri], or `null` when they do not decode.
///
/// [Uri.pathSegments] decodes lazily, and throws a [FormatException] for
/// percent escapes that are not UTF-8 (`Gr%FC%DFe.png`, `%FF`) — after
/// [Uri.tryParse] has long accepted the address. An address from a server
/// answer, an HTML body or a scanned code is checked through this instead:
/// one that does not decode is refused like any other unexpected address,
/// rather than throwing out of the check into whoever renders the content.
List<String>? decodedPathSegments(Uri uri) {
  try {
    return uri.pathSegments;
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}

/// The decoded query parameters of [uri], or `null` when they do not decode.
///
/// [Uri.queryParameters] fails the same way [Uri.pathSegments] does.
Map<String, String>? decodedQueryParameters(Uri uri) {
  try {
    return uri.queryParameters;
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}

/// Like [decodedQueryParameters], with every value of a repeated key.
Map<String, List<String>>? decodedQueryParametersAll(Uri uri) {
  try {
    return uri.queryParametersAll;
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}
