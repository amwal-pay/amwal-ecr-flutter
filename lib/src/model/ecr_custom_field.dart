/// One labelled field the terminal prints on a sale's receipt — a table
/// number, a waiter, a loyalty id — as `Label: Value`, just above the
/// MERCHANT COPY / CUSTOMER COPY label. Two fields share a line when they fit
/// on it together; otherwise a field has a line of its own.
///
/// Passed to `EcrTerminal.sale` as an ordered list and sent to the terminal as
/// the request's `customField`, a JSON object in the same order, which is the
/// order the lines are printed in. Printing only: the amount, the host's answer
/// and the result are untouched.
///
/// **Sale only, and not over app to app** — the terminal ignores it there.
///
/// The rules, checked before anything is sent (an `EcrArgumentError` names the
/// one that failed):
///
/// * at most [maxFields] fields;
/// * a [label] of 1..[maxLabelLength] characters after trimming, unique within
///   the sale (case-sensitive);
/// * a [value] of 0..[maxValueLength] characters — empty is allowed;
/// * neither carries `&`, `=` or a control character (newline and tab
///   included). `&` and `=` are the separators the signed message is built
///   from.
///
/// Lengths count UTF-16 code units, as `String.length` does. Long text is
/// wrapped on the receipt, not cut; the limits are safety caps.
///
/// The label is trimmed before it is sent; the value is sent as given.
final class EcrCustomField {
  /// A labelled line for the sale receipt.
  const EcrCustomField({required this.label, required this.value});

  /// What the line is called, e.g. `Table`.
  final String label;

  /// What it says, e.g. `12`. May be empty.
  final String value;

  /// The most fields one sale may carry.
  static const int maxFields = 10;

  /// The longest label, after trimming, in UTF-16 code units.
  static const int maxLabelLength = 50;

  /// The longest value, in UTF-16 code units.
  static const int maxValueLength = 250;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EcrCustomField && label == other.label && value == other.value;

  @override
  int get hashCode => Object.hash(label, value);

  @override
  String toString() => 'EcrCustomField(label: $label, value: $value)';
}
