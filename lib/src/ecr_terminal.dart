import 'dart:math';
import 'dart:typed_data';

import 'ecr_operation.dart';
import 'model/ecr_amount.dart';
import 'model/ecr_config.dart';
import 'model/ecr_custom_field.dart';
import 'model/ecr_errors.dart';
import 'model/ecr_failure.dart';
import 'model/ecr_inquiry.dart';
import 'model/ecr_payment_app.dart';
import 'model/ecr_print_outcome.dart';
import 'model/ecr_reachability.dart';
import 'model/ecr_receipt.dart';
import 'model/ecr_receipt_closed.dart';
import 'model/ecr_receipt_timeout.dart';
import 'model/ecr_settlement.dart';
import 'model/ecr_sign_on.dart';
import 'model/ecr_result.dart';
import 'model/ecr_transaction_type.dart';
import 'model/ecr_transport.dart';
import 'platform/amwal_ecr_platform.dart';
import 'platform/ecr_request.dart';

/// A POS terminal reachable over the local network.
///
/// One instance addresses one terminal; it holds no connection between calls,
/// so it is cheap to keep and safe to reuse.
///
/// ```dart
/// final EcrTerminal terminal = EcrTerminal(
///   host: '192.168.1.50',
///   serialNumber: 'P653200085189',
/// );
///
/// switch (await terminal.sale(EcrAmount.parse('1.234'))) {
///   case EcrApproved(:final String amount, :final String rrn):
///     print('Took $amount, RRN $rrn');
///   case EcrDeclined(:final String reason):
///     print('Refused: $reason');
///   case EcrFailed(:final EcrFailure failure):
///     print('No answer: ${failure.message}');
/// }
/// ```
///
/// ## The one rule
///
/// A response that never arrives is **not** a decline. If the socket times out
/// or the connection breaks, the terminal may have completed the payment and
/// been unable to say so. Nothing in this package retries a money-moving
/// request, and neither should a caller: check [EcrResult.outcomeIsUnknown],
/// and where it is set, [inquire] on the receipt number instead.
final class EcrTerminal {
  /// [host] is the terminal's address on the local network for IP transports.
  /// For [EcrTransport.webService] and [EcrTransport.usbCable], leave empty —
  /// Web Service addressing comes from [config.merchantId] and
  /// [config.terminalId]; USB finds the cable on the bus. For
  /// [EcrTransport.appToApp] it is the payment app's application id, and
  /// [EcrTerminal.appToApp] is the readable way to say so.
  ///
  /// [serialNumber] is what the operator registered — the terminal shows its
  /// own address on screen under the card scheme logos when the link is Wi-Fi.
  ///
  /// [transport] declares how the terminal is attached, from its TMS profile.
  /// Wi‑Fi, USB cable (Android), Web Service and app to app (Android) can be
  /// driven from here; Bluetooth becomes an [EcrUnsupported] failure at the
  /// first operation.
  EcrTerminal({
    required this.host,
    this.serialNumber = '',
    EcrConfig? config,
    this.transport = EcrTransport.wifi,
    AmwalEcrPlatform? platform,
    Random? random,
  })  : config = resolveConfigForTransport(config ?? EcrConfig(), transport),
        _platform = platform ?? AmwalEcrPlatform.instance,
        _random = random ?? Random() {
    if (transport.isIpTransport && host.trim().isEmpty) {
      throw const EcrArgumentError('A Wi-Fi terminal needs a host address');
    }
    if (transport.isAppToApp && host != EcrPaymentApp.packageName) {
      throw EcrArgumentError(
        'An app-to-app terminal is always ${EcrPaymentApp.packageName}. Use '
        'EcrTerminal.appToApp rather than naming an application to pay into.',
      );
    }
  }

  /// Web Service uses a longer default read timeout (130s) unless the caller
  /// already overrode the Wi-Fi default (120s). Mirrors native
  /// `EcrSessions.plan` / `EcrConfig.webServiceResponseTimeout`.
  static EcrConfig resolveConfigForTransport(
    EcrConfig config,
    EcrTransport transport,
  ) {
    if (transport != EcrTransport.webService) return config;
    if (config.responseTimeout == EcrConfig.defaultResponseTimeout) {
      return config.copyWith(
        responseTimeout: EcrConfig.webServiceResponseTimeout,
      );
    }
    return config;
  }

  /// The Amwal payment app installed on this same device.
  ///
  /// Named rather than reached through [EcrTerminal.new] because `host` means
  /// something else here: not an address, and not a choice. The application
  /// that takes a payment is fixed — a till that could name one could name
  /// another, and there is no network in this for anything to notice.
  ///
  /// There is nothing to configure at all. Whether a payment happens is
  /// decided by the TMS profile on this device and by whether a merchant is
  /// signed in, both of which the payment app answers for itself.
  factory EcrTerminal.appToApp({
    String serialNumber = '',
    EcrConfig? config,
    AmwalEcrPlatform? platform,
    Random? random,
  }) =>
      EcrTerminal(
        host: EcrPaymentApp.packageName,
        serialNumber: serialNumber,
        config: config,
        transport: EcrTransport.appToApp,
        platform: platform,
        random: random,
      );

  /// The terminal's address on the local network.
  final String host;

  /// Identifies the terminal in the message.
  final String serialNumber;

  /// How this till identifies itself and how long it waits.
  final EcrConfig config;

  /// How the terminal is attached, from its TMS profile.
  final EcrTransport transport;

  final AmwalEcrPlatform _platform;
  final Random _random;

  /// Whether the terminal is listening.
  ///
  /// Worth calling before a sale: it turns a wrong address or a terminal on
  /// another network into an immediate answer, rather than a failure a
  /// cardholder waits through. It proves the port is open, not that the
  /// terminal is idle — a terminal already taking a payment answers too.
  ///
  /// Answers `false` for a transport that has no listener / cable probe at all,
  /// rather than spending [EcrConfig.probeTimeout] finding out.
  ///
  /// Prefer [probeReachability] when the till should show *why* the link
  /// failed — host, port, endpoint and the underlying error.
  Future<bool> isReachable() async => (await probeReachability()).reachable;

  /// Asks whether the terminal is there, before sending anything.
  ///
  /// [EcrReachability.error] carries whatever the link reported — connection
  /// refused, a timeout, a cable that is not plugged in — so callers can show
  /// why the till cannot reach the terminal rather than only that it cannot.
  ///
  /// Answers immediately with [EcrReachability.reachable] `false` for a
  /// transport that has no listener / cable probe, rather than spending
  /// [EcrConfig.probeTimeout] finding out.
  Future<EcrReachability> probeReachability() {
    // Refused here for a transport this platform cannot drive, rather than
    // asked of a host that would only answer that it has never heard of it.
    if (!transport.hasReachabilityProbe || !transport.isSupportedByPlugin) {
      return Future<EcrReachability>.value(
        EcrReachability(
          reachable: false,
          host: host,
          port: 0,
          endpoint: host.isEmpty ? transport.name : host,
        ),
      );
    }
    return _platform
        .probeReachability(_request(operationId: _newOperationId()));
  }

  /// Takes a payment. The cardholder presents their card at the terminal.
  ///
  /// [merchantReference] is the till's own reference for this sale — an order
  /// number, a basket id, whatever the caller's system already uses to name it.
  /// Pass it and the same string identifies the transaction in your books, in
  /// the terminal's records and in any later [inquireByReference]; leave it out
  /// and the native SDK generates one, reported on
  /// [EcrResult.merchantReference].
  ///
  /// Worth passing. It is the only handle a till holds if the answer never
  /// arrives — see the note on this class.
  ///
  /// [customFields] are labelled fields the terminal shows, in this order —
  /// at most [EcrCustomField.maxFields]; see [EcrCustomField] for the rules.
  /// [printAt] is where all of them appear: under the amount on the
  /// card-reading screen ([EcrPrintAt.cardScreen], also what null gets), on
  /// the receipt, or both. It travels inside `customField`, so with no fields
  /// it is not sent at all.
  ///
  /// Sent as the request's `customField` over Wi‑Fi, USB cable and
  /// Web Service; ignored over app to app. Throws [EcrArgumentError] when one
  /// breaks a rule, before anything is sent.
  ///
  /// [receiptTimeout] is how many seconds the terminal keeps the result screen
  /// up before it goes back to idle — whole seconds, [EcrReceiptTimeout.minSeconds]
  /// to [EcrReceiptTimeout.maxSeconds]. Null keeps the terminal's default
  /// ([EcrReceiptTimeout.defaultSeconds]). Throws [EcrArgumentError] when out
  /// of range, before anything is sent.
  Future<EcrResult> sale(
    EcrAmount amount, {
    String merchantReference = '',
    String? operationId,
    List<EcrCustomField> customFields = const <EcrCustomField>[],
    EcrPrintAt? printAt,
    int? receiptTimeout,
  }) =>
      startSale(
        amount,
        merchantReference: merchantReference,
        operationId: operationId,
        customFields: customFields,
        printAt: printAt,
        receiptTimeout: receiptTimeout,
      ).result;

  /// [sale], with a handle so it can be cancelled while it runs.
  EcrOperation<EcrResult> startSale(
    EcrAmount amount, {
    String merchantReference = '',
    String? operationId,
    List<EcrCustomField> customFields = const <EcrCustomField>[],
    EcrPrintAt? printAt,
    int? receiptTimeout,
  }) =>
      startRun(
        EcrTransactionType.sale,
        amount: amount,
        merchantReference: merchantReference,
        operationId: operationId,
        customFields: customFields,
        printAt: printAt,
        receiptTimeout: receiptTimeout,
      );

  /// Cancels an earlier transaction in full, by the receipt number printed on
  /// it.
  ///
  /// No amount: a void returns exactly what the original took, and only the
  /// terminal knows that figure. No card is presented either — for a
  /// transaction taken on this same terminal it completes in about a second.
  ///
  /// [originalTerminalId] names the terminal the original was taken on, when
  /// it was not this one. That route asks the backend and reads the card again.
  ///
  /// [merchantReference] names the cancellation, not the transaction being
  /// cancelled — that one is named by [receiptNumber].
  ///
  /// [receiptTimeout] is how many seconds the terminal keeps the result screen
  /// up before it goes back to idle — whole seconds, [EcrReceiptTimeout.minSeconds]
  /// to [EcrReceiptTimeout.maxSeconds]. Null keeps the terminal's default
  /// ([EcrReceiptTimeout.defaultSeconds]). Throws [EcrArgumentError] when out
  /// of range, before anything is sent.
  Future<EcrResult> voidTransaction(
    String receiptNumber, {
    String originalTerminalId = '',
    String merchantReference = '',
    String? operationId,
    int? receiptTimeout,
  }) =>
      startVoid(
        receiptNumber,
        originalTerminalId: originalTerminalId,
        merchantReference: merchantReference,
        operationId: operationId,
        receiptTimeout: receiptTimeout,
      ).result;

  /// [voidTransaction], with a handle so it can be cancelled while it runs.
  EcrOperation<EcrResult> startVoid(
    String receiptNumber, {
    String originalTerminalId = '',
    String merchantReference = '',
    String? operationId,
    int? receiptTimeout,
  }) =>
      startRun(
        EcrTransactionType.voidTransaction,
        receiptNumber: receiptNumber,
        originalTerminalId: originalTerminalId,
        merchantReference: merchantReference,
        operationId: operationId,
        receiptTimeout: receiptTimeout,
      );

  /// Returns money against an earlier transaction, in full or in part. The
  /// cardholder presents their card to receive it.
  ///
  /// [transactionDate] is the day the original was taken, as `yyyyMMdd` — a
  /// receipt number is only unique within a terminal's day.
  ///
  /// [receiptTimeout] is how many seconds the terminal keeps the result screen
  /// up before it goes back to idle — whole seconds, [EcrReceiptTimeout.minSeconds]
  /// to [EcrReceiptTimeout.maxSeconds]. Null keeps the terminal's default
  /// ([EcrReceiptTimeout.defaultSeconds]). Throws [EcrArgumentError] when out
  /// of range, before anything is sent.
  Future<EcrResult> refund(
    EcrAmount amount, {
    required String receiptNumber,
    required String transactionDate,
    String originalTerminalId = '',
    String merchantReference = '',
    String? operationId,
    int? receiptTimeout,
  }) =>
      startRefund(
        amount,
        receiptNumber: receiptNumber,
        transactionDate: transactionDate,
        originalTerminalId: originalTerminalId,
        merchantReference: merchantReference,
        operationId: operationId,
        receiptTimeout: receiptTimeout,
      ).result;

  /// [refund], with a handle so it can be cancelled while it runs.
  EcrOperation<EcrResult> startRefund(
    EcrAmount amount, {
    required String receiptNumber,
    required String transactionDate,
    String originalTerminalId = '',
    String merchantReference = '',
    String? operationId,
    int? receiptTimeout,
  }) =>
      startRun(
        EcrTransactionType.refund,
        amount: amount,
        receiptNumber: receiptNumber,
        transactionDate: transactionDate,
        originalTerminalId: originalTerminalId,
        merchantReference: merchantReference,
        operationId: operationId,
        receiptTimeout: receiptTimeout,
      );

  /// Runs any operation that moves money.
  ///
  /// The typed methods above are the usual way in; this is for a till driving
  /// the type from its own menu. [EcrTransactionType.inquiry] and
  /// [EcrTransactionType.receipt] are not accepted — they report on a
  /// transaction rather than performing one, and answer with their own types
  /// through [inquire] and [receipt].
  ///
  /// Throws [EcrArgumentError] when the operation's own requirements are not
  /// met. Nothing is sent in that case. [customFields] and [printAt] are a
  /// sale's only; any other type refuses them. [receiptTimeout] is as on [sale].
  Future<EcrResult> run(
    EcrTransactionType type, {
    EcrAmount? amount,
    String receiptNumber = '',
    String transactionDate = '',
    String originalTerminalId = '',
    String merchantReference = '',
    String? operationId,
    List<EcrCustomField> customFields = const <EcrCustomField>[],
    EcrPrintAt? printAt,
    int? receiptTimeout,
  }) =>
      startRun(
        type,
        amount: amount,
        receiptNumber: receiptNumber,
        transactionDate: transactionDate,
        originalTerminalId: originalTerminalId,
        merchantReference: merchantReference,
        operationId: operationId,
        customFields: customFields,
        printAt: printAt,
        receiptTimeout: receiptTimeout,
      ).result;

  /// [run], with a handle so it can be cancelled while it runs.
  EcrOperation<EcrResult> startRun(
    EcrTransactionType type, {
    EcrAmount? amount,
    String receiptNumber = '',
    String transactionDate = '',
    String originalTerminalId = '',
    String merchantReference = '',
    String? operationId,
    List<EcrCustomField> customFields = const <EcrCustomField>[],
    EcrPrintAt? printAt,
    int? receiptTimeout,
  }) {
    if (!type.movesMoney) {
      throw EcrArgumentError(
        '${type.displayName} reports on a transaction rather than performing '
        'one. Run it with ${type == EcrTransactionType.inquiry ? 'inquire()' : 'receipt()'}.',
      );
    }
    if (type.requiresAmount && amount == null) {
      throw EcrArgumentError('${type.displayName} needs an amount');
    }
    if (!type.requiresAmount && amount != null) {
      // A void takes the original's amount. Accepting one here would let a
      // till believe it had voided a part of a transaction.
      throw EcrArgumentError(
        '${type.displayName} takes no amount — it returns exactly what the '
        'original took.',
      );
    }
    if (type.requiresOriginalStan && receiptNumber.trim().isEmpty) {
      throw EcrArgumentError(
        "${type.displayName} needs the original's receipt number",
      );
    }
    _checkDate(transactionDate);
    _checkReference(merchantReference);
    if (type != EcrTransactionType.sale && customFields.isNotEmpty) {
      // The terminal ignores them on anything but a sale. Accepting them here
      // would let a till believe a refund's receipt carried them.
      throw EcrArgumentError(
        'customFields: only a sale carries them, not a '
        '${type.displayName.toLowerCase()}',
      );
    }
    if (type != EcrTransactionType.sale && printAt != null) {
      throw EcrArgumentError(
        'printAt: only a sale carries custom fields, not a '
        '${type.displayName.toLowerCase()}',
      );
    }
    final List<EcrCustomField> fields = _checkCustomFields(customFields);
    _checkReceiptTimeout(receiptTimeout);

    final String id = operationId ?? _newOperationId();
    final EcrRequest request = _request(
      operationId: id,
      amount: amount,
      receiptNumber: receiptNumber,
      transactionDate: transactionDate,
      originalTerminalId: originalTerminalId,
      merchantReference: merchantReference,
      customFields: fields,
      printAt: printAt,
      receiptTimeout: receiptTimeout,
    );

    if (!transport.isSupportedByPlugin) {
      return _refused(id, _unsupportedTransport(type.displayName));
    }

    return _operation<EcrResult>(
      id,
      switch (type) {
        EcrTransactionType.sale => _platform.sale(request),
        EcrTransactionType.voidTransaction =>
          _platform.voidTransaction(request),
        EcrTransactionType.refund => _platform.refund(request),
        // Unreachable: movesMoney was checked above. Kept so the switch is
        // exhaustive without a default that would hide a new type.
        EcrTransactionType.inquiry ||
        EcrTransactionType.receipt ||
        EcrTransactionType.signOn ||
        EcrTransactionType.closeReceipt ||
        EcrTransactionType.settlement =>
          throw EcrArgumentError('${type.displayName} does not move money'),
      },
    );
  }

  /// Asks what became of an earlier transaction, without touching it.
  ///
  /// Nothing is authorised and no card is presented, so this is safe to repeat
  /// and the terminal answers it even while taking a payment — which is when a
  /// till most needs it. After a timeout the outcome is unknown, and this is
  /// how to find out rather than retry and risk charging twice.
  Future<EcrInquiry> inquire({
    required String receiptNumber,
    required String transactionDate,
    String originalTerminalId = '',
    String merchantReference = '',
    String? operationId,
  }) =>
      startInquire(
        receiptNumber: receiptNumber,
        transactionDate: transactionDate,
        originalTerminalId: originalTerminalId,
        merchantReference: merchantReference,
        operationId: operationId,
      ).result;

  /// [inquire], with a handle. Cancelling one is harmless: nothing changes.
  EcrOperation<EcrInquiry> startInquire({
    required String receiptNumber,
    required String transactionDate,
    String originalTerminalId = '',
    String merchantReference = '',
    String? operationId,
  }) {
    if (receiptNumber.trim().isEmpty) {
      throw const EcrArgumentError('An inquiry needs a receipt number');
    }
    _checkDate(transactionDate);
    _checkReference(merchantReference);

    final String id = operationId ?? _newOperationId();
    if (!transport.isSupportedByPlugin) {
      return _refusedInquiry(id, 'Inquiry');
    }

    return _operation<EcrInquiry>(
      id,
      _platform.inquire(
        _request(
          operationId: id,
          receiptNumber: receiptNumber,
          transactionDate: transactionDate,
          originalTerminalId: originalTerminalId,
          merchantReference: merchantReference,
        ),
      ),
    );
  }

  /// Asks what became of the transaction this till named [originalReference],
  /// without touching it.
  ///
  /// **This is the answer to an outcome you never received.** A receipt number
  /// arrives *in* the terminal's answer, so after an [EcrTimeout], an
  /// [EcrConnectionLost], an [EcrCancelled] or an [EcrUnauthenticated] there is
  /// no receipt number to quote — but the reference you sent the request with is
  /// still yours, and that is what this looks the transaction up by.
  ///
  /// ```dart
  /// final EcrResult result = await terminal.sale(
  ///   total,
  ///   merchantReference: order.number,
  /// );
  ///
  /// if (result.outcomeIsUnknown) {
  ///   // Never retry here — find out first.
  ///   switch (await terminal.inquireByReference(order.number)) {
  ///     case EcrInquiryFound(:final EcrTransaction transaction):
  ///       reconcile(transaction);
  ///     case EcrInquiryNotFound():
  ///       // Nothing was taken. Only now is it safe to send the sale again.
  ///     case EcrInquiryFailed():
  ///       // Still unknown. Ask again later; do not retry the sale.
  ///   }
  /// }
  /// ```
  ///
  /// The host already asks this for you on a lost money-moving request — see
  /// `EcrConfig.autoInquireOnFailure` and [EcrFailed.recovered]. This method is
  /// for asking again later, and for a till that turned that off.
  ///
  /// Nothing is authorised and no card is presented, so it is safe to repeat and
  /// the terminal answers it even while taking a payment.
  ///
  /// [transactionDate] is optional here: a reference is not scoped to a day the
  /// way a receipt number is.
  Future<EcrInquiry> inquireByReference(
    String originalReference, {
    String transactionDate = '',
    String originalTerminalId = '',
    String merchantReference = '',
    String? operationId,
  }) =>
      startInquireByReference(
        originalReference,
        transactionDate: transactionDate,
        originalTerminalId: originalTerminalId,
        merchantReference: merchantReference,
        operationId: operationId,
      ).result;

  /// [inquireByReference], with a handle. Cancelling one is harmless.
  EcrOperation<EcrInquiry> startInquireByReference(
    String originalReference, {
    String transactionDate = '',
    String originalTerminalId = '',
    String merchantReference = '',
    String? operationId,
  }) {
    if (originalReference.trim().isEmpty) {
      throw const EcrArgumentError(
        "An inquiry by reference needs the original's reference",
      );
    }
    _checkDate(transactionDate);
    _checkReference(originalReference);
    _checkReference(merchantReference);

    final String id = operationId ?? _newOperationId();
    // App to app and Web Service both need this path for unknown outcomes.
    // Reachability probes cover Wi‑Fi / USB / app to app only — Web Service
    // has none, but the Hub still answers TransactionStatus by reference.
    if (!transport.hasReachabilityProbe &&
        transport != EcrTransport.webService) {
      return _refusedInquiry(id, 'Inquiry by reference');
    }

    return _operation<EcrInquiry>(
      id,
      _platform.inquireByReference(
        _request(
          operationId: id,
          transactionDate: transactionDate,
          originalTerminalId: originalTerminalId,
          merchantReference: merchantReference,
          originalMerchantReference: originalReference.trim(),
        ),
      ),
    );
  }

  /// Fetches an earlier transaction's e-receipt.
  ///
  /// Answers with a URL to put in a QR code: the customer scans it and reads
  /// the receipt on their own phone, so a till with no printer can still hand
  /// one over. Non-financial and reprintable — ask as often as you like,
  /// including while the terminal is busy.
  Future<EcrReceipt> receipt({
    required String receiptNumber,
    required String transactionDate,
    String originalTerminalId = '',
    String merchantReference = '',
    String? operationId,
  }) =>
      startReceipt(
        receiptNumber: receiptNumber,
        transactionDate: transactionDate,
        originalTerminalId: originalTerminalId,
        merchantReference: merchantReference,
        operationId: operationId,
      ).result;

  /// [receipt], with a handle. Cancelling one is harmless: nothing changes.
  EcrOperation<EcrReceipt> startReceipt({
    required String receiptNumber,
    required String transactionDate,
    String originalTerminalId = '',
    String merchantReference = '',
    String? operationId,
  }) {
    if (receiptNumber.trim().isEmpty) {
      throw const EcrArgumentError('A receipt needs a receipt number');
    }
    _checkDate(transactionDate);
    _checkReference(merchantReference);

    final String id = operationId ?? _newOperationId();
    if (!transport.supportsReceipt) {
      return _refusedWith<EcrReceipt>(
        id,
        (EcrFailure failure) =>
            EcrReceiptFailed(merchantReference: '', failure: failure),
        _unsupportedTransport('Receipt'),
      );
    }

    return _operation<EcrReceipt>(
      id,
      _platform.receipt(
        _request(
          operationId: id,
          receiptNumber: receiptNumber,
          transactionDate: transactionDate,
          originalTerminalId: originalTerminalId,
          merchantReference: merchantReference,
        ),
      ),
    );
  }

  /// Asks what this terminal is and what it will accept.
  ///
  /// A till has no other way to know. TMS can disable an operation or move an
  /// amount limit at any moment, and the terminal picks that up on its next
  /// heartbeat while your till carries on offering a button that will now be
  /// refused. Ask at start of day, and whenever you want to check your picture
  /// of the terminal is still current.
  ///
  /// The answer is a snapshot and goes stale the moment TMS changes anything.
  /// That is safe, and deliberately so: the terminal checks its own profile on
  /// every request it is sent, so an operation that has since been disabled is
  /// refused rather than attempted. A till that never signs on twice still
  /// corrects itself.
  ///
  /// Reads only. No card is presented and no money moves, so it is safe to
  /// repeat as often as you like.
  Future<EcrSignOn> signOn({
    String merchantReference = '',
    String? operationId,
  }) {
    _checkReference(merchantReference);

    final String id = operationId ?? _newOperationId();
    // App to app is excluded here as well as Web Service — see
    // [EcrTransport.supportsSignOn]. A handover the operator watches, to learn
    // something the next refusal would have told the till anyway, is not a
    // trade worth making.
    if (!transport.supportsSignOn) {
      return _refusedWith<EcrSignOn>(
        id,
        (EcrFailure failure) =>
            EcrSignOnFailed(merchantReference: '', failure: failure),
        _unsupportedTransport('Sign-on'),
      ).result;
    }

    return _operation<EcrSignOn>(
      id,
      _platform.signOn(
        _request(operationId: id, merchantReference: merchantReference),
      ),
    ).result;
  }

  /// Asks the terminal to put its receipt away and go back to its idle screen.
  ///
  /// A receipt waits for the operator, and when your till drove the
  /// transaction the operator is at the till, not at the terminal. Nobody is
  /// going to dismiss it, and the terminal refuses the next transaction until
  /// somebody does. Send this when the cashier has finished with the sale,
  /// from a Close receipt button of its own rather than on closing your dialog.
  ///
  /// In ECR mode the terminal also puts its receipt away by itself 15 seconds
  /// after showing it, so this is how a till clears the screen sooner, not
  /// something the next sale depends on.
  ///
  /// Moves no money and names no transaction, so it is safe to repeat — an
  /// already-idle terminal answers [EcrReceiptClosedIdle] just the same.
  /// Nothing is lost by it either: [receipt] fetches the e-receipt again and
  /// [inquire] looks the transaction up.
  ///
  /// A terminal too old to know the request answers [EcrReceiptClosedRefused].
  /// Treat that as "cannot be asked" and carry on; the receipt stays up and
  /// somebody presses back, as it did before this existed.
  ///
  /// Wi‑Fi, USB cable, and Web Service. Web Service posts `/Ecr/closeReceipt`
  /// and needs [originalMerchantReference], the sale, void, or refund. If only
  /// [merchantReference] is passed on Web Service, that string is the original
  /// and this close request gets a new id. App to app is excluded: the receipt
  /// is already closed when the answer comes back.
  Future<EcrReceiptClosed> closeReceipt({
    String merchantReference = '',
    String originalMerchantReference = '',
    String? operationId,
  }) {
    _checkReference(merchantReference);
    _checkReference(originalMerchantReference);

    final String id = operationId ?? _newOperationId();
    if (!transport.supportsCloseReceipt) {
      return _refusedWith<EcrReceiptClosed>(
        id,
        (EcrFailure failure) =>
            EcrReceiptClosedFailed(merchantReference: '', failure: failure),
        _unsupportedTransport('Closing the receipt'),
      ).result;
    }

    return _operation<EcrReceiptClosed>(
      id,
      _platform.closeReceipt(
        _request(
          operationId: id,
          merchantReference: merchantReference,
          originalMerchantReference: originalMerchantReference,
        ),
      ),
    ).result;
  }

  /// Asks the terminal to settle its current batch — the same Manual
  /// settlement its merchant menu offers — and answers with the totals the
  /// batch closed with.
  ///
  /// **Ask the cashier to confirm first.** The terminal does not: it starts as
  /// soon as the request arrives, exactly as it does for a sale.
  ///
  /// The terminal must be free. While a transaction is running it answers
  /// [EcrSettlementNotSettled] with `96`, and from anywhere other than its
  /// idle screen or a receipt with `91`. It shows the settlement summary,
  /// prints the settlement receipt when it prints at all, and puts the summary
  /// away 15 seconds later — or after [receiptTimeout] seconds, 1 to 60, when
  /// given; [closeReceipt] puts it away sooner. An out-of-range
  /// [receiptTimeout] throws [EcrArgumentError] before anything is sent.
  ///
  /// Wi‑Fi, USB cable, app to app, and Web Service. Web Service posts
  /// `/Ecr/settle` (identity only — no amount). A terminal too old to know
  /// the request answers [EcrSettlementNotSettled] with `12`.
  Future<EcrSettlement> settlement({
    String merchantReference = '',
    String? operationId,
    int? receiptTimeout,
  }) {
    _checkReference(merchantReference);
    _checkReceiptTimeout(receiptTimeout);

    final String id = operationId ?? _newOperationId();
    if (!transport.supportsSettlement) {
      return _refusedWith<EcrSettlement>(
        id,
        (EcrFailure failure) =>
            EcrSettlementFailed(merchantReference: '', failure: failure),
        _unsupportedTransport('Settlement'),
      ).result;
    }

    return _operation<EcrSettlement>(
      id,
      _platform.settlement(
        _request(
          operationId: id,
          merchantReference: merchantReference,
          receiptTimeout: receiptTimeout,
        ),
      ),
    ).result;
  }

  /// Asks the Amwal payment app to print a receipt image.
  ///
  /// **App to app only** ([EcrTransport.appToApp] / `ecrMode` 5). Wi‑Fi, USB
  /// cable and Web Service return a failed outcome without calling the host —
  /// those transports have no PRINT intent path.
  ///
  /// [imagePng] is required: width must be [EcrPrintOutcome.printerWidth]
  /// (384), encoded size at most [EcrPrintOutcome.printerMaxBytes] (15 MB),
  /// height may be any positive value. Always send the image built from the
  /// operation result — do not rely on the payment app reprinting its last
  /// stored transaction.
  ///
  /// [EcrPrintOutcome.status] and [EcrPrintOutcome.message] stay separate;
  /// show them on separate lines in the till UI.
  Future<EcrPrintOutcome> printReceipt({
    required Uint8List imagePng,
    String merchantReference = '',
    String? operationId,
  }) {
    _checkReference(merchantReference);

    if (!transport.isAppToApp) {
      return Future<EcrPrintOutcome>.value(
        EcrPrintOutcome.failed(
          'Print is only available over app to app. Nothing was sent.',
        ),
      );
    }
    if (!transport.isSupportedByPlugin) {
      return Future<EcrPrintOutcome>.value(
        EcrPrintOutcome.failed(
          'Print could not be started. The Amwal payment app is driven by '
          'an Android intent, so this platform cannot start it and nothing '
          'was sent.',
        ),
      );
    }

    final String? imageError = EcrPrintOutcome.validatePrintImage(imagePng);
    if (imageError != null) {
      return Future<EcrPrintOutcome>.value(EcrPrintOutcome.failed(imageError));
    }

    final String id = operationId ?? _newOperationId();
    return _platform.printReceipt(
      EcrRequest(
        operationId: id,
        host: host,
        serialNumber: serialNumber,
        transport: transport,
        config: config,
        merchantReference: merchantReference,
        receiptImage: imagePng,
      ),
    );
  }

  /// Asks the host to abandon the operation with [operationId].
  ///
  /// Usually reached through [EcrOperation.cancel]; this form is for a till
  /// that kept the id rather than the handle.
  Future<bool> cancel(String operationId) => _platform.cancel(operationId);

  EcrRequest _request({
    required String operationId,
    EcrAmount? amount,
    String receiptNumber = '',
    String transactionDate = '',
    String originalTerminalId = '',
    String merchantReference = '',
    String originalMerchantReference = '',
    List<EcrCustomField> customFields = const <EcrCustomField>[],
    EcrPrintAt? printAt,
    int? receiptTimeout,
  }) =>
      EcrRequest(
        operationId: operationId,
        host: host,
        serialNumber: serialNumber,
        transport: transport,
        config: config,
        amount: amount,
        receiptNumber: receiptNumber,
        transactionDate: transactionDate,
        originalTerminalId: originalTerminalId,
        merchantReference: merchantReference,
        originalMerchantReference: originalMerchantReference,
        customFields: customFields,
        printAt: printAt,
        receiptTimeout: receiptTimeout,
      );

  EcrOperation<T> _operation<T extends Object>(String id, Future<T> result) =>
      EcrOperation<T>(
        operationId: id,
        result: result,
        onCancel: _platform.cancel,
      );

  /// An operation that was refused here and never reached the host, so its
  /// cancel has nothing to cancel.
  EcrOperation<EcrResult> _refused(String id, EcrFailure failure) =>
      _refusedWith<EcrResult>(
        id,
        (EcrFailure failure) =>
            EcrFailed(merchantReference: '', failure: failure),
        failure,
      );

  /// A lookup refused here, because the transport has no listener to ask.
  EcrOperation<EcrInquiry> _refusedInquiry(String id, String operation) =>
      _refusedWith<EcrInquiry>(
        id,
        (EcrFailure failure) =>
            EcrInquiryFailed(merchantReference: '', failure: failure),
        _unsupportedTransport(operation),
      );

  EcrOperation<T> _refusedWith<T extends Object>(
    String id,
    T Function(EcrFailure failure) wrap,
    EcrFailure failure,
  ) =>
      EcrOperation<T>(
        operationId: id,
        result: Future<T>.value(wrap(failure)),
        onCancel: (String _) async => false,
      );

  EcrUnsupported _unsupportedTransport(String operation) {
    // App to app fails for a different reason than the other unsupported
    // transports, and saying "the port stays closed" would send an integrator
    // looking for a network problem that does not exist.
    if (transport.isAppToApp) {
      return EcrUnsupported(
        '$operation could not be started. The Amwal payment app is driven by '
        'an Android intent, so this platform cannot start it and nothing was '
        'sent.',
      );
    }
    return EcrUnsupported(
      '$operation is not available over ${transport.name}. '
      'A terminal opens its ECR listener for Wi‑Fi, USB cable (Android), '
      'or Web Service REST; on ${transport.name} the port stays closed and '
      'the terminal is driven by other machinery entirely.',
    );
  }

  /// A date the protocol can carry, or nothing at all.
  ///
  /// Absence is allowed — the native SDKs leave the field out rather than
  /// refusing — but a date in some other shape is always a bug, and one that
  /// surfaces as "transaction not found" hours later if it is let through.
  static void _checkDate(String date) {
    if (date.isEmpty) return;
    if (!_yyyymmdd.hasMatch(date)) {
      throw EcrArgumentError(
        'transactionDate must be yyyyMMdd, e.g. "20260809" — got "$date"',
      );
    }
  }

  static final RegExp _yyyymmdd = RegExp(r'^\d{8}$');

  /// A reference the wire format can carry, or nothing at all.
  ///
  /// Checked here as well as by the native SDK so a till is told before the
  /// channel hop, with the same message on both platforms. The rules are the
  /// protocol's: at most 32 characters of printable ASCII, and never a space,
  /// `&` or `=` — those are the separators a signed message is built from, and a
  /// reference carrying one could make two different messages hash alike.
  static void _checkReference(String reference) {
    final String trimmed = reference.trim();
    if (trimmed.isEmpty) return;

    if (trimmed.length > _referenceMaxLength) {
      throw EcrArgumentError(
        'A merchant reference is at most $_referenceMaxLength characters, '
        'was ${trimmed.length}',
      );
    }
    if (!_printableAscii.hasMatch(trimmed)) {
      throw EcrArgumentError(
        "A merchant reference takes printable ASCII without spaces, '&' or "
        '\'=\': was "$trimmed"',
      );
    }
  }

  /// Refuses a result-screen time the terminal would answer `30` to.
  static void _checkReceiptTimeout(int? seconds) =>
      EcrReceiptTimeout.check(seconds);

  /// Custom fields the wire format can carry, with their labels trimmed.
  ///
  /// The terminal's rules, checked here so a till hears which field broke
  /// which rule before anything is sent — the terminal would only answer `30`.
  /// `&` and `=` are refused for the same reason as in a merchant reference:
  /// the signed string is `key=value&…`. Control characters (newline and tab
  /// included) are refused because a receipt line cannot print them.
  static List<EcrCustomField> _checkCustomFields(
    List<EcrCustomField> fields,
  ) {
    if (fields.isEmpty) return const <EcrCustomField>[];
    if (fields.length > EcrCustomField.maxFields) {
      throw EcrArgumentError(
        'customFields: at most ${EcrCustomField.maxFields} fields, '
        'was ${fields.length}',
      );
    }
    final List<EcrCustomField> checked = <EcrCustomField>[];
    for (int i = 0; i < fields.length; i++) {
      final String label = fields[i].label.trim();
      final String value = fields[i].value;
      if (label.isEmpty) {
        throw EcrArgumentError('customFields[$i].label: must not be empty');
      }
      if (label.length > EcrCustomField.maxLabelLength) {
        throw EcrArgumentError(
          'customFields[$i].label: at most ${EcrCustomField.maxLabelLength} '
          'characters, was ${label.length}',
        );
      }
      if (value.length > EcrCustomField.maxValueLength) {
        throw EcrArgumentError(
          'customFields[$i].value: at most ${EcrCustomField.maxValueLength} '
          'characters, was ${value.length}',
        );
      }
      if (_forbiddenInCustomField.hasMatch(label)) {
        throw EcrArgumentError(
          "customFields[$i].label: must not contain '&', '=' or a control "
          'character',
        );
      }
      if (_forbiddenInCustomField.hasMatch(value)) {
        throw EcrArgumentError(
          "customFields[$i].value: must not contain '&', '=' or a control "
          'character',
        );
      }
      checked.add(EcrCustomField(label: label, value: value));
    }
    return List<EcrCustomField>.unmodifiable(checked);
  }

  /// `&`, `=`, and the control characters U+0000–U+001F and U+007F.
  static final RegExp _forbiddenInCustomField = RegExp(r'[&=\x00-\x1F\x7F]');

  /// The longest reference the terminal will carry.
  static const int _referenceMaxLength = 32;

  /// 0x21..0x7E is printable ASCII with the space left out, less `&` and `=`.
  static final RegExp _printableAscii =
      RegExp(r'^[\x21-\x25\x27-\x3C\x3E-\x7E]+$');

  /// A handle for one call: time-ordered, so a log reads in the order things
  /// happened, plus randomness so two tills cannot collide.
  String _newOperationId() {
    final int now = DateTime.now().microsecondsSinceEpoch;
    final int salt = _random.nextInt(1 << 32);
    return '${now.toRadixString(36)}-${salt.toRadixString(36)}';
  }
}
