import 'dart:convert';

import '../model/ecr_custom_field.dart';

/// The request key the terminal reads custom fields from, on Wi‑Fi, USB cable
/// and Web Service bodies alike.
const String customFieldWireKey = 'customField';

/// [fields] and [printAt] as the wire's `customField` value — a JSON object
/// written as a string,
/// `{"printAt":3,"fields":[{"label":"Table","value":"12"},{"label":"Waiter","value":"Ali"}]}`
/// — or null when there are no fields, so the key is left out (whatever
/// [printAt] says) rather than sent as `""` or an empty list.
///
/// `printAt` comes first and only when set; left out, the terminal shows the
/// fields on the card screen. `fields` is an array, so its order is the order
/// the terminal shows and prints them in; each entry is exactly `label` and
/// `value`. Strings go through the standard JSON encoder, so quotes,
/// backslashes and non-ASCII text are escaped exactly as a JSON parser
/// expects. Compact: no spaces.
///
/// A top-level string on purpose: the secure hash signs top-level scalars, so
/// it signs this one — `printAt` included — with no change to the signing
/// code.
String? encodeCustomFields(
  List<EcrCustomField> fields, {
  EcrPrintAt? printAt,
}) {
  if (fields.isEmpty) return null;
  return jsonEncode(<String, Object>{
    if (printAt != null) 'printAt': printAt.wire,
    'fields': <Map<String, String>>[
      for (final EcrCustomField field in fields)
        <String, String>{'label': field.label, 'value': field.value},
    ],
  });
}
