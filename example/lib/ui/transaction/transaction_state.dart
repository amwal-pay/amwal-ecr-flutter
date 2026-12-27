import 'package:amwal_ecr/amwal_ecr.dart';

/// What the transaction screen is currently showing.
///
/// Mirrors `TransactionState.kt`.
sealed class TransactionState {
  const TransactionState();

  /// Whether an exchange is under way, so the form stays locked.
  bool get isBusy => this is TransactionChecking || this is TransactionInProgress;
}

/// Nothing running; the screen is waiting for the operator.
final class TransactionIdle extends TransactionState {
  const TransactionIdle();
}

/// Probing the terminal, before anything is sent to it.
final class TransactionChecking extends TransactionState {
  const TransactionChecking();
}

/// Sent, waiting on the cardholder and the terminal.
final class TransactionInProgress extends TransactionState {
  const TransactionInProgress();
}

/// The terminal answered, approved or declined.
///
/// The operation is kept alongside the result: what is worth showing differs by
/// type, and the result itself does not say which was asked for.
final class TransactionCompleted extends TransactionState {
  const TransactionCompleted(this.result, this.type);

  final EcrResult result;
  final EcrTransactionType type;
}

/// An inquiry was answered.
///
/// Kept apart from [TransactionCompleted] because it reports on a transaction
/// rather than one just performed — nothing moved.
final class TransactionInquired extends TransactionState {
  const TransactionInquired({
    required this.inquiry,
    required this.request,
    this.receipt,
    this.fetchingReceipt = false,
  });

  final EcrInquiry inquiry;

  /// Kept so the receipt can be asked for from here: it names the same
  /// transaction, and re-keying it to fetch a receipt would be absurd.
  final TransactionRequest request;

  /// The e-receipt, once fetched. Null until the operator asks for one.
  final EcrReceipt? receipt;

  final bool fetchingReceipt;

  TransactionInquired copyWith({
    EcrReceipt? receipt,
    bool? fetchingReceipt,
  }) =>
      TransactionInquired(
        inquiry: inquiry,
        request: request,
        receipt: receipt ?? this.receipt,
        fetchingReceipt: fetchingReceipt ?? this.fetchingReceipt,
      );
}

/// The terminal answered a settlement: the batch closed with its totals, had
/// nothing to close, or was left open.
final class TransactionSettled extends TransactionState {
  const TransactionSettled(this.settlement);

  final EcrSettlement settlement;
}

/// The exchange itself failed: unreachable, timed out, malformed, or an answer
/// that could not be trusted.
final class TransactionFailed extends TransactionState {
  const TransactionFailed(this.message);

  final String message;
}

/// Live countdown for an in-flight ECR operation (sale, void, inquiry, …).
///
/// [remainingSeconds] counts down from [totalSeconds] (the configured response
/// timeout). A null [OperationTimer] means nothing is running.
final class OperationTimer {
  const OperationTimer({
    required this.remainingSeconds,
    required this.totalSeconds,
  });

  final int remainingSeconds;
  final int totalSeconds;

  double get progress => totalSeconds <= 0
      ? 0
      : (remainingSeconds / totalSeconds).clamp(0, 1);

  /// `m:ss` for the remaining wait.
  String get label {
    final int safe = remainingSeconds < 0 ? 0 : remainingSeconds;
    final int minutes = safe ~/ 60;
    final int seconds = safe % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}

/// One operation, as the screen asks for it.
class TransactionRequest {
  const TransactionRequest({
    required this.type,
    required this.terminalSerial,
    required this.amount,
    this.receiptNumber = '',
    this.originalTerminalId = '',
    this.transactionDate = '',
    this.originalReference = '',
    this.merchantReference = '',
    this.customFields = const <EcrCustomField>[],
    this.printAt,
    this.receiptTimeout,
  });

  final EcrTransactionType type;
  final String terminalSerial;

  /// Null for operations that take the original transaction's amount.
  final EcrAmount? amount;

  final String receiptNumber;
  final String originalTerminalId;

  /// `yyyyMMdd`, for operations that look an original up by date.
  final String transactionDate;

  /// Look the original up by the reference the till named it with, rather than
  /// by its receipt number.
  ///
  /// The only route open after an outcome that never arrived: a receipt number
  /// comes back *in* the answer, so a till that lost the answer has none to
  /// quote, while the reference it chose is still its own.
  final String originalReference;

  /// Optional reference for a new sale; blank lets the SDK generate one.
  final String merchantReference;

  /// A sale's labelled fields, labels trimmed. Empty otherwise.
  final List<EcrCustomField> customFields;

  /// Where the terminal shows [customFields], one setting for all of them;
  /// null for its default (card screen), and whenever there are none.
  final EcrPrintAt? printAt;

  /// Seconds the terminal keeps the result screen up; null keeps its default.
  final int? receiptTimeout;

  /// Whether this names its original by reference rather than receipt number.
  bool get looksUpByReference => originalReference.trim().isNotEmpty;

  TransactionRequest copyWith({
    EcrTransactionType? type,
    String? originalReference,
    String? merchantReference,
  }) =>
      TransactionRequest(
        type: type ?? this.type,
        terminalSerial: terminalSerial,
        amount: amount,
        receiptNumber: receiptNumber,
        originalTerminalId: originalTerminalId,
        transactionDate: transactionDate,
        originalReference: originalReference ?? this.originalReference,
        merchantReference: merchantReference ?? this.merchantReference,
        customFields: customFields,
        printAt: printAt,
        receiptTimeout: receiptTimeout,
      );
}
