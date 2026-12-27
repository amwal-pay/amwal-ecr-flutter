import 'package:amwal_ecr/amwal_ecr.dart';

import '../amount_limits.dart';
import 'transaction_state.dart';

/// What the operator has entered, and what is wrong with it.
///
/// Which fields apply is decided by [EcrTransactionType], so showing a field
/// and requiring it cannot disagree. Validation answers only "is this complete
/// enough to send" — whether the terminal will accept it needs the payment
/// backend, and only the terminal can ask.
///
/// Mirrors `TransactionForm.kt`.
class TransactionFormState {
  TransactionFormState({
    this.type = EcrTransactionType.sale,
    this.amountDigits = '',
    this.receiptNumber = '',
    this.originalTerminalId = '',
    DateTime? originalDate,
    this.useOtherTerminal = false,
    this.lookUpByReference = false,
    this.originalReference = '',
    this.merchantReference = '',
    this.customFields = const <EcrCustomField>[],
    this.printAt,
    this.receiptTimeout = '',
    this.errors = const FormErrors(),
  }) : originalDate = originalDate ?? DateTime.now();

  final EcrTransactionType type;

  /// Raw keyed digits; the amount field renders them as 0.000.
  final String amountDigits;

  final String receiptNumber;
  final String originalTerminalId;

  /// Date of the original transaction, defaulting to today.
  final DateTime originalDate;

  final bool useOtherTerminal;

  /// Look the transaction up by the reference this till named it with, rather
  /// than by the receipt number.
  ///
  /// Offered for an inquiry only, and it is the case that matters most: after a
  /// sale whose answer never arrived there is no receipt number to type,
  /// because that number was in the answer.
  final bool lookUpByReference;
  final String originalReference;

  /// Optional reference for a new sale; blank lets the SDK generate one.
  final String merchantReference;

  /// Rows of the sale's custom-fields editor, as typed — labels untrimmed,
  /// blank rows included. [validated] drops the blank rows and checks the rest.
  final List<EcrCustomField> customFields;

  /// Where the terminal shows the custom fields — one setting for all of
  /// them. Null is "Default (card screen)": no `printAt` is sent.
  final EcrPrintAt? printAt;

  /// Seconds the terminal keeps the result screen up, as typed. Blank keeps
  /// the terminal's default ([EcrReceiptTimeout.defaultSeconds]).
  final String receiptTimeout;

  final FormErrors errors;

  bool get showOtherTerminalSwitch => type.allowsOtherTerminal;
  bool get showOriginalTerminal => type.allowsOtherTerminal && useOtherTerminal;

  /// Only an inquiry may look up by reference — see [lookUpByReference].
  bool get showReferenceSwitch => type == EcrTransactionType.inquiry;

  /// Optional till reference for a new sale.
  bool get showMerchantReference => type == EcrTransactionType.sale;

  /// Custom fields are a sale's only. The screen also hides them for
  /// an app-to-app terminal, which ignores them.
  bool get showCustomFields => type == EcrTransactionType.sale;

  /// Every operation that ends on a result screen. Settlement reads the same
  /// field from its own button.
  bool get showReceiptTimeout =>
      type == EcrTransactionType.sale ||
      type == EcrTransactionType.voidTransaction ||
      type == EcrTransactionType.refund;

  /// Whether another custom-field row may be added.
  bool get canAddCustomField =>
      customFields.length < EcrCustomField.maxFields;

  bool get looksUpByReference => showReferenceSwitch && lookUpByReference;

  /// The receipt number field gives way to the reference field.
  bool get showReceiptNumber => type.requiresOriginalStan && !looksUpByReference;

  /// A reference is unique in its own right, so the date is not needed to
  /// disambiguate it the way it is for a receipt number.
  bool get showOriginalDate =>
      type.requiresOriginalDate && !looksUpByReference;

  /// The date in the format the terminal looks originals up by.
  String get originalDateOnWire =>
      '${originalDate.year.toString().padLeft(4, '0')}'
      '${originalDate.month.toString().padLeft(2, '0')}'
      '${originalDate.day.toString().padLeft(2, '0')}';

  String get originalDateLabel =>
      '${originalDate.day.toString().padLeft(2, '0')} '
      '${_months[originalDate.month - 1]} ${originalDate.year}';

  static const List<String> _months = <String>[
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  /// [copyWith]'s "leave printAt as it is", so null can still be chosen.
  static const Object _keepPrintAt = Object();

  TransactionFormState copyWith({
    EcrTransactionType? type,
    String? amountDigits,
    String? receiptNumber,
    String? originalTerminalId,
    DateTime? originalDate,
    bool? useOtherTerminal,
    bool? lookUpByReference,
    String? originalReference,
    String? merchantReference,
    List<EcrCustomField>? customFields,
    Object? printAt = _keepPrintAt,
    String? receiptTimeout,
    FormErrors? errors,
  }) =>
      TransactionFormState(
        type: type ?? this.type,
        amountDigits: amountDigits ?? this.amountDigits,
        receiptNumber: receiptNumber ?? this.receiptNumber,
        originalTerminalId: originalTerminalId ?? this.originalTerminalId,
        originalDate: originalDate ?? this.originalDate,
        useOtherTerminal: useOtherTerminal ?? this.useOtherTerminal,
        lookUpByReference: lookUpByReference ?? this.lookUpByReference,
        originalReference: originalReference ?? this.originalReference,
        merchantReference: merchantReference ?? this.merchantReference,
        customFields: customFields ?? this.customFields,
        printAt: identical(printAt, _keepPrintAt)
            ? this.printAt
            : printAt as EcrPrintAt?,
        receiptTimeout: receiptTimeout ?? this.receiptTimeout,
        errors: errors ?? this.errors,
      );

  /// Validates and returns what to send, or the same state carrying the reasons
  /// it cannot be sent.
  ///
  /// [allowCustomFields] is false for an app-to-app terminal: the editor is
  /// hidden there and nothing it held is sent.
  (TransactionFormState, TransactionRequest?) validated(
    String terminalSerial, {
    bool allowCustomFields = true,
  }) {
    final EcrAmount amount = AmountLimits.amountOf(amountDigits);

    final String? amountError = switch (null) {
      _ when !type.requiresAmount => null,
      _ when amount.isZero => 'Required field',
      _ when amount.compareTo(AmountLimits.min) < 0 =>
        'minimum amount allowed is ${AmountLimits.min}',
      _ when amount.compareTo(AmountLimits.max) > 0 =>
        'maximum amount allowed is ${AmountLimits.max}',
      _ => null,
    };

    final String? receiptError =
        showReceiptNumber && receiptNumber.trim().isEmpty
            ? 'Enter the receipt number of the transaction to act on'
            : null;

    final String? referenceError =
        looksUpByReference && originalReference.trim().isEmpty
            ? 'Enter the reference the transaction was sent with'
            : null;

    final String? merchantRefError = showMerchantReference
        ? _merchantReferenceError(merchantReference)
        : null;

    final bool sendsCustomFields = showCustomFields && allowCustomFields;
    final List<EcrCustomField> filledCustomFields = sendsCustomFields
        ? _filled(customFields)
        : const <EcrCustomField>[];
    final String? customFieldsError =
        sendsCustomFields ? _customFieldsError(filledCustomFields) : null;

    final String? receiptTimeoutError =
        showReceiptTimeout ? receiptTimeoutErrorOf(receiptTimeout) : null;

    final String? terminalError =
        showOriginalTerminal && originalTerminalId.trim().isEmpty
            ? 'Enter the terminal the original was taken on'
            : null;

    final FormErrors validationErrors = FormErrors(
      amount: amountError,
      receiptNumber: receiptError,
      originalTerminalId: terminalError,
      originalReference: referenceError,
      merchantReference: merchantRefError,
      customFields: customFieldsError,
      receiptTimeout: receiptTimeoutError,
    );
    if (validationErrors.any) {
      return (copyWith(errors: validationErrors), null);
    }

    return (
      copyWith(errors: const FormErrors()),
      TransactionRequest(
        type: type,
        terminalSerial: terminalSerial,
        amount: type.requiresAmount ? amount : null,
        receiptNumber: looksUpByReference ? '' : receiptNumber,
        originalTerminalId: showOriginalTerminal ? originalTerminalId : '',
        transactionDate: showOriginalDate ? originalDateOnWire : '',
        // By-reference inquiry: originalMerchantReference = what to look up;
        // merchantReference = this inquiry's own id (blank → SDK generates).
        // Never copy the original into merchantReference — that made both
        // wire fields the same and broke Hub correlation.
        originalReference:
            looksUpByReference ? originalReference.trim() : '',
        merchantReference: looksUpByReference
            ? ''
            : (showMerchantReference ? merchantReference.trim() : ''),
        customFields: <EcrCustomField>[
          for (final EcrCustomField field in filledCustomFields)
            EcrCustomField(label: field.label.trim(), value: field.value),
        ],
        // Inside customField on the wire, so only with fields to place.
        printAt: filledCustomFields.isEmpty ? null : printAt,
        receiptTimeout:
            showReceiptTimeout ? receiptTimeoutSeconds(receiptTimeout) : null,
      ),
    );
  }

  /// Why [text] cannot be sent as a result-screen time, or null when it can
  /// (blank included: the terminal keeps its default).
  static String? receiptTimeoutErrorOf(String text) {
    final String trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    final int? seconds =
        RegExp(r'^[0-9]+$').hasMatch(trimmed) ? int.tryParse(trimmed) : null;
    if (seconds == null ||
        seconds < EcrReceiptTimeout.minSeconds ||
        seconds > EcrReceiptTimeout.maxSeconds) {
      return 'Whole seconds, ${EcrReceiptTimeout.minSeconds} to '
          '${EcrReceiptTimeout.maxSeconds}';
    }
    return null;
  }

  /// [text] as seconds, or null when blank or not sendable.
  static int? receiptTimeoutSeconds(String text) =>
      receiptTimeoutErrorOf(text) == null ? int.tryParse(text.trim()) : null;

  /// The rows the operator filled in; a row left entirely blank is skipped.
  static List<EcrCustomField> _filled(List<EcrCustomField> rows) =>
      <EcrCustomField>[
        for (final EcrCustomField row in rows)
          if (row.label.trim().isNotEmpty || row.value.isNotEmpty) row,
      ];

  /// The same rules `EcrTerminal.sale` enforces, said in the operator's terms
  /// and naming the row (1-based, among the filled rows).
  static String? _customFieldsError(List<EcrCustomField> fields) {
    if (fields.length > EcrCustomField.maxFields) {
      return 'At most ${EcrCustomField.maxFields} custom fields';
    }
    final RegExp forbidden = RegExp(r'[&=\x00-\x1F\x7F]');
    for (int i = 0; i < fields.length; i++) {
      final String row = 'Custom field ${i + 1}';
      final String label = fields[i].label.trim();
      final String value = fields[i].value;
      if (label.isEmpty) return '$row: enter a label';
      if (label.length > EcrCustomField.maxLabelLength) {
        return '$row: a label is at most '
            '${EcrCustomField.maxLabelLength} characters';
      }
      if (value.length > EcrCustomField.maxValueLength) {
        return '$row: a value is at most '
            '${EcrCustomField.maxValueLength} characters';
      }
      if (forbidden.hasMatch(label) || forbidden.hasMatch(value)) {
        return "$row: no '&', '=' or line breaks";
      }
    }
    return null;
  }

  static String? _merchantReferenceError(String value) {
    final String trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.length > 32) {
      return 'A merchant reference is at most 32 characters';
    }
    final RegExp allowed = RegExp(r'^[\x21-\x25\x27-\x3C\x3E-\x7E]+$');
    if (!allowed.hasMatch(trimmed)) {
      return "Use printable ASCII without spaces, '&' or '='";
    }
    return null;
  }
}

/// Set when a field cannot be sent as it stands.
class FormErrors {
  const FormErrors({
    this.amount,
    this.receiptNumber,
    this.originalTerminalId,
    this.originalReference,
    this.merchantReference,
    this.customFields,
    this.receiptTimeout,
  });

  final String? amount;
  final String? receiptNumber;
  final String? originalTerminalId;
  final String? originalReference;
  final String? merchantReference;

  /// The first custom-field row that cannot be sent, and why.
  final String? customFields;

  /// Why the result-screen time cannot be sent.
  final String? receiptTimeout;

  bool get any =>
      amount != null ||
      receiptNumber != null ||
      originalTerminalId != null ||
      originalReference != null ||
      merchantReference != null ||
      customFields != null ||
      receiptTimeout != null;
}
