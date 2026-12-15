import 'ecr_errors.dart';
import 'ecr_transaction_type.dart';

/// How long the terminal keeps a transaction's result screen up before it
/// puts it away and goes back to its idle screen.
///
/// Passed as `receiptTimeout` (whole seconds) to `sale`, `voidTransaction`,
/// `refund`, `run` and `settlement`, over every transport. One value for
/// whichever screen the operation ends on: approved, declined, or the
/// settlement summary. Null keeps the terminal's own default,
/// [defaultSeconds].
///
/// Checked before anything is sent: a value outside [minSeconds]..[maxSeconds]
/// throws `EcrArgumentError`. A terminal that receives one anyway refuses the
/// request with response code `30` and starts nothing. Sent as a JSON number
/// and covered by the request's signature.
abstract final class EcrReceiptTimeout {
  /// Shortest time a result screen may be asked to stay up, in seconds.
  static const int minSeconds = 1;

  /// Longest time a result screen may be asked to stay up, in seconds.
  static const int maxSeconds = 60;

  /// What the terminal uses when the request does not say, in seconds.
  static const int defaultSeconds = 15;

  /// Returns [seconds] when it is null or within [minSeconds]..[maxSeconds];
  /// otherwise throws [EcrArgumentError]. Every path that puts the field on
  /// the wire calls this, so an invalid value never leaves the SDK. The Web
  /// Service backend does not refuse one (it drops it), so this check is the
  /// till's only warning there.
  static int? check(int? seconds) {
    if (seconds == null) return null;
    if (seconds < minSeconds || seconds > maxSeconds) {
      throw EcrArgumentError(
        'receiptTimeout: must be from $minSeconds to $maxSeconds seconds, '
        'was $seconds',
      );
    }
    return seconds;
  }

  /// Whether [type] ends on a result screen, and so may carry the value.
  static bool appliesTo(EcrTransactionType type) => switch (type) {
        EcrTransactionType.sale ||
        EcrTransactionType.voidTransaction ||
        EcrTransactionType.refund ||
        EcrTransactionType.settlement =>
          true,
        _ => false,
      };
}

/// The request key, shared by every builder that writes it.
const String receiptTimeoutWireKey = 'receiptTimeout';
