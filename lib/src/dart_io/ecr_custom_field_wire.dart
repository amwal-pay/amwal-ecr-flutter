import 'dart:convert';

import '../model/ecr_custom_field.dart';

/// The request key the terminal reads custom fields from, on Wi‑Fi, USB cable
/// and Web Service bodies alike.
const String customFieldWireKey = 'customField';

/// [fields] as the wire's `customField` value — a JSON object written as a
/// string, `{"Table":"12","Waiter":"Ali"}` — or null when there are none, so
/// the key is left out rather than sent as `""` or `"{}"`.
///
/// Built pair by pair rather than from a map: the order of the keys is the
/// order the terminal prints them in, and the text is the only thing that
/// carries it. Each label and value goes through the standard JSON string
/// encoder, so quotes, backslashes and non-ASCII text are escaped exactly as a
/// JSON parser expects. Compact: no spaces.
///
/// A top-level string on purpose: the secure hash signs top-level scalars, so
/// it signs this one with no change to the signing code.
String? encodeCustomFields(List<EcrCustomField> fields) {
  if (fields.isEmpty) return null;
  final StringBuffer buffer = StringBuffer('{');
  for (int i = 0; i < fields.length; i++) {
    if (i > 0) buffer.write(',');
    buffer
      ..write(jsonEncode(fields[i].label))
      ..write(':')
      ..write(jsonEncode(fields[i].value));
  }
  buffer.write('}');
  return buffer.toString();
}
