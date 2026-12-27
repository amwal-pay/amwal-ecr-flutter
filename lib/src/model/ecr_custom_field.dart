/// Where the terminal shows a sale's custom fields — one setting for all of
/// them, sent as `printAt` inside the request's `customField`.
///
/// Pass it to `EcrTerminal.sale` as `printAt`; null leaves it off the wire and
/// the terminal uses its default, [cardScreen].
enum EcrPrintAt {
  /// Shown under the amount on the terminal's card-reading screen, so the
  /// cashier and the customer can check them before paying. Not printed. The
  /// terminal's default.
  cardScreen(1),

  /// Printed on the receipt only, just above the MERCHANT COPY / CUSTOMER
  /// COPY label.
  receipt(2),

  /// Shown on the card-reading screen and printed on the receipt.
  both(3);

  const EcrPrintAt(this.wire);

  /// The JSON integer sent as `printAt`.
  final int wire;

  /// The [EcrPrintAt] whose [wire] is [value], or null for anything else.
  static EcrPrintAt? fromWire(int? value) {
    for (final EcrPrintAt printAt in values) {
      if (printAt.wire == value) return printAt;
    }
    return null;
  }
}

/// One labelled field a sale carries to the terminal — a table number, a
/// waiter, a loyalty id — shown as `Label: Value`. Where all of a sale's fields
/// appear is one setting for the sale, `EcrTerminal.sale`'s `printAt`
/// ([EcrPrintAt]): under the amount on the card-reading screen (the default),
/// on the receipt, or both.
///
/// On the card screen each field has a line of its own, in order; long values
/// wrap and a long list scrolls, with the amount always in view. On the
/// receipt they print just above the MERCHANT COPY / CUSTOMER COPY label; two
/// fields share a line when they fit on it together.
///
/// Passed to `EcrTerminal.sale` as an ordered list and sent to the terminal as
/// the request's `customField`: a string holding a JSON object,
/// `{"printAt":3,"fields":[{"label":"Table","value":"12"},…]}`, with `printAt`
/// only when set and `fields` in the same order. Display and printing only:
/// the amount, the host's answer and the result are untouched.
///
/// **Sale only, and not over app to app** — the terminal ignores it there.
///
/// The rules, checked before anything is sent (an `EcrArgumentError` names the
/// one that failed):
///
/// * at most [maxFields] fields;
/// * a [label] of 1..[maxLabelLength] characters after trimming (labels may
///   repeat);
/// * a [value] of 0..[maxValueLength] characters — empty is allowed;
/// * neither carries `&`, `=` or a control character (newline and tab
///   included). `&` and `=` are the separators the signed message is built
///   from.
///
/// Lengths count UTF-16 code units, as `String.length` does. Long text is
/// wrapped, not cut; the limits are safety caps.
///
/// The label is trimmed before it is sent; the value is sent as given.
final class EcrCustomField {
  /// A labelled field for the sale.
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
